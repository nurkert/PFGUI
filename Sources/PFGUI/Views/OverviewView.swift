import PFKit
import SwiftUI

struct OverviewView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        ScrollView {
            StatusHero()
            Form {
            Section {
                Toggle("Block incoming connections", isOn: $model.config.blockIncomingByDefault)
                Toggle("Block outgoing connections", isOn: $model.config.blockOutgoingByDefault)
            } header: {
                Text("When no rule matches")
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    if model.config.blocksAllOutgoing {
                        Label("No rule allows outgoing connections, so this Mac will be offline. Add rules such as “Allow outgoing web” and “Allow outgoing DNS” first.", systemImage: "exclamationmark.triangle.fill")
                            .symbolRenderingMode(.multicolor)
                            .foregroundStyle(.primary)
                    }
                    Text("Replies to connections you allowed are always let through.")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            Section("Behavior") {
                Toggle(isOn: $model.config.keepEssentials) {
                    Text("Keep basic networking working")
                    Text("Always allows loopback, IPv6 neighbor discovery and DHCP.")
                }
                Toggle(isOn: $model.config.stealth) {
                    Text("Stealth mode")
                    Text("Blocked connections get no answer instead of a rejection.")
                }
                Toggle(isOn: Binding(
                    get: { model.startsAtBoot },
                    set: { enabled in Task { await model.setStartsAtBoot(enabled) } }
                )) {
                    Text("Load rules at startup")
                    Text("Without this, your rules are off after a restart until you activate them again.")
                }
                .disabled(model.isBusy)
            }

            Section {
                if let inspection = model.inspection {
                    Text(inspection)
                        .font(.callout.monospaced())
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                Button("Ask pf What Is Loaded…") {
                    Task { await model.inspect() }
                }
                .disabled(model.isBusy)
            } header: {
                Text("Check")
            }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .scrollDisabled(true)
            .fixedSize(horizontal: false, vertical: true)
        }
        .glow(model.status.color)
    }
}

/// The big status display: a glass badge over a glow in the status color.
private struct StatusHero: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let status = model.status
        GlassEffectContainer(spacing: 16) {
            VStack(spacing: 16) {
                Image(systemName: status.symbol)
                    .font(.system(size: 46, weight: .medium))
                    .foregroundStyle(.white)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 104, height: 104)
                    .glassEffect(.regular.tint(status.color.opacity(0.7)), in: .circle)

                VStack(spacing: 4) {
                    Text(status.title).font(.title.weight(.semibold))
                    Text(detail).foregroundStyle(.secondary)
                }

                HStack(spacing: 12) {
                    if status != .active {
                        Button(status == .inactive ? "Activate" : "Apply Changes") {
                            Task { await model.apply() }
                        }
                        .buttonStyle(.glassProminent)
                        .disabled(!model.canApply)
                    }
                    if status != .inactive {
                        Button("Turn Off") {
                            Task { await model.deactivate() }
                        }
                        .buttonStyle(.glass)
                        .disabled(model.isBusy)
                    }
                }
                .controlSize(.large)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 12)
        .padding(.bottom, 20)
        .animation(.smooth, value: status)
    }

    private var detail: String {
        let count = model.config.rules.filter(\.enabled).count
        let rules = count == 1 ? "1 rule" : "\(count) rules"
        switch model.status {
        case .inactive: return "\(rules) ready to be loaded."
        case .active: return "\(rules) loaded into the macOS packet filter."
        case .changed: return "The firewall still uses your previous rules."
        }
    }
}
