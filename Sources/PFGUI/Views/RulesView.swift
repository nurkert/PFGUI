import PFKit
import SwiftUI

struct RulesView: View {
    @Environment(AppModel.self) private var model
    @State private var selection: Set<Rule.ID> = []
    @State private var editing: Rule?
    @State private var search = ""

    var body: some View {
        @Bindable var model = model
        Group {
            if model.config.rules.isEmpty {
                ContentUnavailableView {
                    Label("No Rules Yet", systemImage: "list.bullet")
                } description: {
                    Text("Add a rule to allow or block specific connections.")
                } actions: {
                    AddRuleMenu(editing: $editing)
                }
            } else {
                List(selection: $selection) {
                    Section {
                        ForEach($model.config.rules) { $rule in
                            if matchesSearch(rule) {
                                RuleRow(
                                    rule: $rule,
                                    hasProblems: !rule.problems(tables: model.config.tables).isEmpty,
                                    shadowedBy: model.config.ruleShadowing(rule)
                                )
                                .tag(rule.id)
                            }
                        }
                        .onMove { model.config.rules.move(fromOffsets: $0, toOffset: $1) }
                        .moveDisabled(!search.isEmpty)
                    } footer: {
                        Text("Rules are checked from top to bottom. The first one that matches decides. Drag to reorder.")
                    }
                }
                .contextMenu(forSelectionType: Rule.ID.self) { ids in
                    if ids.count == 1, let rule = model.config.rules.first(where: { ids.contains($0.id) }) {
                        Button("Edit…") { edit(ids) }
                        Button(rule.action == .pass ? "Change to Block" : "Change to Allow") {
                            var changed = rule
                            changed.action = rule.action == .pass ? .block : .pass
                            model.upsert(changed)
                        }
                        Divider()
                        Button("Move to Top") { model.moveRule(rule.id, toTop: true) }
                        Button("Move to Bottom") { model.moveRule(rule.id, toTop: false) }
                        Divider()
                    }
                    if !ids.isEmpty {
                        Button("Duplicate") { model.duplicate(ids) }
                        Divider()
                        Button("Delete", role: .destructive) { delete(ids) }
                    }
                } primaryAction: { ids in
                    edit(ids)
                }
                .onDeleteCommand { delete(selection) }
                .searchable(text: $search, prompt: "Search Rules")
                .overlay {
                    if !search.isEmpty, !model.config.rules.contains(where: matchesSearch) {
                        ContentUnavailableView.search(text: search)
                    }
                }
            }
        }
        .toolbar {
            ToolbarItem {
                AddRuleMenu(editing: $editing)
            }
        }
        .sheet(item: $editing) { rule in
            RuleEditor(
                rule: rule,
                isNew: !model.config.rules.contains { $0.id == rule.id },
                tables: model.config.tables,
                interfaces: model.interfaces
            ) { saved in
                model.upsert(saved)
                selection = [saved.id]
            }
        }
    }

    private func matchesSearch(_ rule: Rule) -> Bool {
        search.isEmpty || "\(rule.name) \(rule.sentence) \(rule.service?.name ?? "")".localizedCaseInsensitiveContains(search)
    }

    private func edit(_ ids: Set<Rule.ID>) {
        editing = model.config.rules.first { ids.contains($0.id) }
    }

    private func delete(_ ids: Set<Rule.ID>) {
        model.config.rules.removeAll { ids.contains($0.id) }
        selection.subtract(ids)
    }
}

private struct AddRuleMenu: View {
    @Binding var editing: Rule?

    var body: some View {
        Menu {
            Button("New Rule…", systemImage: "plus") { editing = Rule() }
            Section("Templates") {
                ForEach(Preset.all) { preset in
                    Button(preset.name, systemImage: preset.symbol) { editing = preset.makeRule() }
                }
            }
        } label: {
            Label("Add Rule", systemImage: "plus")
        }
        .fixedSize()
    }
}

private struct RuleRow: View {
    @Binding var rule: Rule
    var hasProblems: Bool
    /// An earlier rule that already decides everything this one matches.
    var shadowedBy: Rule?

    var body: some View {
        HStack(spacing: 10) {
            Toggle("Enabled", isOn: $rule.enabled)
                .labelsHidden()
                .toggleStyle(.checkbox)

            Image(systemName: rule.direction.symbol)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 28, height: 28)
                .background((rule.action == .pass ? Color.green : Color.red).gradient, in: .rect(cornerRadius: 7))
                .opacity(rule.enabled ? 1 : 0.5)
                .help(rule.sentence)

            VStack(alignment: .leading, spacing: 2) {
                Text(rule.displayName)
                Text(rule.summary)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .opacity(rule.enabled ? 1 : 0.5)

            Spacer()

            if hasProblems {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.yellow)
                    .help("This rule is incomplete. Double-click to fix it.")
            } else if let shadowedBy {
                Label("Never used", systemImage: "eye.slash")
                    .font(.callout)
                    .foregroundStyle(.orange)
                    .help("“\(shadowedBy.displayName)” further up already decides these connections. Move this rule above it, or remove it.")
            }
        }
        .padding(.vertical, 3)
    }
}

extension Rule {
    /// The name, or a description of the rule if it has none.
    var displayName: String {
        if !name.isEmpty { return name }
        let verb = action == .pass ? "Allow" : "Block"
        return service.map { "\(verb) \($0.name)" } ?? verb
    }

    /// One line that reads like a sentence, e.g. "Incoming · TCP 22 · from 10.0.0.0/8".
    var summary: String {
        var parts = [direction.label]
        var traffic = proto.label
        if let service, proto != .any, proto != .icmp {
            traffic = service.name
        } else if proto.hasPorts {
            let ports = (Validation.portTokens(ports) ?? []).joined(separator: ", ")
            traffic += ports.isEmpty ? ", any port" : " \(ports)"
        }
        parts.append(traffic)
        if source.kind != .any { parts.append("from \(source.value)") }
        if destination.kind != .any { parts.append("to \(destination.value)") }
        if !interface.isEmpty { parts.append("on \(interface)") }
        return parts.joined(separator: " · ")
    }
}

extension Rule {
    /// Describes in plain words what the rule does.
    var sentence: String {
        var words = [action == .pass ? "Allows" : "Blocks"]
        switch direction {
        case .incoming: words.append("incoming")
        case .outgoing: words.append("outgoing")
        case .both: words.append("incoming and outgoing")
        }
        switch proto {
        case .any: words.append("connections")
        case .tcp: words.append("TCP connections")
        case .udp: words.append("UDP connections")
        case .tcpAndUdp: words.append("TCP and UDP connections")
        case .icmp: words.append("pings (ICMP)")
        }
        if proto.hasPorts, let ports = Validation.portTokens(ports), !ports.isEmpty {
            let list = ports.map { $0.replacingOccurrences(of: ":", with: "–") }.joined(separator: ", ")
            words.append(ports.count == 1 && !ports[0].contains(":") ? "on port \(list)" : "on ports \(list)")
        }
        if source.kind != .any { words.append("from \(source.phrase)") }
        if destination.kind != .any { words.append("to \(destination.phrase)") }
        if !interface.isEmpty { words.append("via \(interface)") }
        return words.joined(separator: " ") + "."
    }
}

private extension Endpoint {
    var phrase: String {
        switch kind {
        case .any: "anyone"
        case .address: value
        case .table: "the list “\(value)”"
        }
    }
}

extension Direction {
    var symbol: String {
        switch self {
        case .incoming: "arrow.down"
        case .outgoing: "arrow.up"
        case .both: "arrow.up.arrow.down"
        }
    }

    var label: String {
        switch self {
        case .incoming: "Incoming"
        case .outgoing: "Outgoing"
        case .both: "Both directions"
        }
    }
}

extension NetProtocol {
    var label: String {
        switch self {
        case .any: "Any protocol"
        case .tcp: "TCP"
        case .udp: "UDP"
        case .tcpAndUdp: "TCP + UDP"
        case .icmp: "ICMP (ping)"
        }
    }
}
