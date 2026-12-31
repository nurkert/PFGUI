import PFKit
import SwiftUI

/// Shows which ports programs on this Mac listen on, and what the rules do with them.
struct PortsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let network = model.ports.filter { !$0.localOnly }
        let local = model.ports.filter(\.localOnly)
        let exposures = network.map { model.config.exposure(of: $0.transport, port: $0.port) }

        ScrollView {
            GlassEffectContainer(spacing: 12) {
                HStack(spacing: 12) {
                    Tile(count: exposures.filter { $0 == .open }.count, label: "Open", symbol: "lock.open.fill", color: .orange)
                    Tile(count: exposures.filter { $0 == .limited }.count, label: "Limited", symbol: "person.badge.key.fill", color: .yellow)
                    Tile(count: exposures.filter { $0 == .blocked }.count, label: "Blocked", symbol: "lock.fill", color: .green)
                    Tile(count: local.count, label: "This Mac only", symbol: "desktopcomputer", color: .gray)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)

            Form {
            if model.status != .active {
                Section {
                    Label {
                        Text(model.status == .inactive
                            ? "Your rules are off, so nothing is blocked right now. This is what happens once you activate them."
                            : "This shows your edited rules. Apply the changes to put them into effect.")
                    } icon: {
                        Image(systemName: "info.circle.fill").foregroundStyle(.blue)
                    }
                }
            }

            Section {
                if network.isEmpty {
                    Text("None of your programs is waiting for connections from the network.")
                        .foregroundStyle(.secondary)
                }
                ForEach(network) { port in
                    PortRow(port: port, exposure: model.config.exposure(of: port.transport, port: port.port))
                }
            } header: {
                Text("Reachable from the network")
            } footer: {
                Text("Programs waiting for incoming connections. Temporary UDP ports are left out.")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            if !model.includesSystemPorts {
                Section {
                    LabeledContent {
                        Button("Show…") {
                            Task { await model.scanSystemPorts() }
                        }
                        .disabled(model.isBusy)
                    } label: {
                        Text("System services are not shown yet")
                        Text("Services run by macOS itself, such as Remote Login, are only visible with your password.")
                    }
                }
            }

            if !local.isEmpty {
                Section {
                    ForEach(local) { port in
                        PortRow(port: port, exposure: nil)
                    }
                } header: {
                    Text("This Mac only")
                } footer: {
                    Text("These can only be reached from this Mac itself, whatever the firewall says.")
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .scrollDisabled(true)
            .fixedSize(horizontal: false, vertical: true)
        }
        .glow(exposures.contains(.open) ? .orange : .green)
        .task {
            while !Task.isCancelled {
                await model.scanPorts()
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }
}

private struct Tile: View {
    var count: Int
    var label: String
    var symbol: String
    var color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(color)
                .frame(height: 22)
            Text("\(count)")
                .font(.system(size: 30, weight: .semibold, design: .rounded))
                .contentTransition(.numericText())
            Text(label)
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .glassEffect(.regular, in: .rect(cornerRadius: 18))
        .animation(.smooth, value: count)
    }
}

private struct PortRow: View {
    @Environment(AppModel.self) private var model
    var port: ListeningPort
    /// Nil for ports that are only reachable from this Mac.
    var exposure: Exposure?

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 28, height: 28)
                .background(color.gradient, in: .rect(cornerRadius: 7))

            VStack(alignment: .leading, spacing: 2) {
                Text(port.serviceName.map { "\($0) · \(String(port.port))" } ?? "Port \(String(port.port))")
                Text("\(port.process) · \(port.transport.rawValue.uppercased())")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            if let exposure {
                Text(exposure.label).foregroundStyle(.secondary)
                Button(exposure == .blocked ? "Allow" : "Block") {
                    model.setPort(port, open: exposure == .blocked)
                }
                .frame(minWidth: 60)
            }
        }
        .padding(.vertical, 2)
    }

    private var symbol: String {
        switch exposure {
        case .open: "lock.open.fill"
        case .limited: "person.badge.key.fill"
        case .blocked: "lock.fill"
        case nil: "desktopcomputer"
        }
    }

    private var color: Color {
        switch exposure {
        case .open: .orange
        case .limited: .yellow
        case .blocked: .green
        case nil: .gray
        }
    }
}

private extension Exposure {
    var label: String {
        switch self {
        case .open: "Open to everyone"
        case .limited: "Only for some"
        case .blocked: "Blocked"
        }
    }
}
