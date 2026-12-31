import PFKit
import SwiftUI

struct RuleEditor: View {
    @State var rule: Rule
    var isNew: Bool
    var tables: [AddressTable]
    var interfaces: [String]
    var onSave: (Rule) -> Void

    /// True while protocol and ports are set by hand instead of picking a service.
    @State private var isCustom = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let problems = rule.problems(tables: tables)
        Form {
            Section {
                TextField("Name", text: $rule.name, prompt: Text("Optional"))
                Picker("Action", selection: $rule.action) {
                    Text("Allow").tag(RuleAction.pass)
                    Text("Block").tag(RuleAction.block)
                }
                .pickerStyle(.segmented)
                Picker("Direction", selection: $rule.direction) {
                    ForEach(Direction.allCases, id: \.self) { Text($0.label).tag($0) }
                }
            }

            Section {
                Picker("Service", selection: service) {
                    ForEach(Service.all) { Text($0.name).tag(Optional($0)) }
                    Divider()
                    Text("Custom…").tag(Service?.none)
                }
                if isCustom {
                    Picker("Protocol", selection: $rule.proto) {
                        ForEach(NetProtocol.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                    if rule.proto.hasPorts {
                        TextField("Ports", text: $rule.ports, prompt: Text("Any — e.g. 22 or 80, 443 or 8000:8100"))
                    }
                }
                Picker("Interface", selection: $rule.interface) {
                    Text("All").tag("")
                    Divider()
                    ForEach(interfaceChoices, id: \.self) { Text($0).tag($0) }
                }
            }

            Section {
                EndpointRows(title: "From", endpoint: $rule.source, tables: tables)
                EndpointRows(title: "To", endpoint: $rule.destination, tables: tables)
            }

            Section {
                if problems.isEmpty {
                    Label(rule.sentence, systemImage: rule.action == .pass ? "checkmark.circle.fill" : "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(problems, id: \.self) { problem in
                        Label(problem, systemImage: "exclamationmark.triangle.fill")
                            .symbolRenderingMode(.multicolor)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 500)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear { isCustom = rule.service == nil }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(isNew ? "Add" : "Done") {
                    onSave(rule)
                    dismiss()
                }
                .disabled(!problems.isEmpty)
            }
        }
    }

    /// The picked service; nil stands for "Custom".
    private var service: Binding<Service?> {
        Binding {
            isCustom ? nil : rule.service
        } set: { picked in
            withAnimation {
                if let picked {
                    rule.apply(picked)
                    isCustom = false
                } else {
                    isCustom = true
                }
            }
        }
    }

    private var interfaceChoices: [String] {
        rule.interface.isEmpty || interfaces.contains(rule.interface) ? interfaces : [rule.interface] + interfaces
    }
}

private struct EndpointRows: View {
    var title: String
    @Binding var endpoint: Endpoint
    var tables: [AddressTable]

    var body: some View {
        Picker(title, selection: kind) {
            Text("Anyone").tag(Endpoint.Kind.any)
            Text("Address or network").tag(Endpoint.Kind.address)
            if !tables.isEmpty || endpoint.kind == .table {
                Text("Address list").tag(Endpoint.Kind.table)
            }
        }
        switch endpoint.kind {
        case .any:
            EmptyView()
        case .address:
            TextField("\(title) address", text: $endpoint.value, prompt: Text("192.168.1.0/24"))
        case .table:
            Picker("\(title) list", selection: $endpoint.value) {
                if !tables.contains(where: { $0.name == endpoint.value }) {
                    Text("Missing").tag(endpoint.value)
                }
                ForEach(tables) { Text($0.name).tag($0.name) }
            }
        }
    }

    /// Switching the kind resets the value, so an address never ends up as a list name.
    private var kind: Binding<Endpoint.Kind> {
        Binding {
            endpoint.kind
        } set: { kind in
            guard kind != endpoint.kind else { return }
            endpoint = Endpoint(kind: kind, value: kind == .table ? tables.first?.name ?? "" : "")
        }
    }
}
