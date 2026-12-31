import PFKit
import SwiftUI

enum AppSection: String, CaseIterable, Identifiable {
    case overview = "Overview"
    case ports = "Open Ports"
    case rules = "Rules"
    case tables = "Address Lists"
    case preview = "pf Rules"

    var id: Self { self }

    var symbol: String {
        switch self {
        case .overview: "shield.lefthalf.filled"
        case .ports: "network"
        case .rules: "list.bullet"
        case .tables: "tray.full"
        case .preview: "chevron.left.forwardslash.chevron.right"
        }
    }
}

struct ContentView: View {
    @Environment(AppModel.self) private var model
    @State private var section: AppSection? = .overview
    @Environment(\.undoManager) private var undoManager

    var body: some View {
        @Bindable var model = model
        NavigationSplitView {
            List(AppSection.allCases, selection: $section) { section in
                Label(section.rawValue, systemImage: section.symbol)
                    .badge(badge(for: section))
            }
            .navigationSplitViewColumnWidth(min: 170, ideal: 190, max: 240)
        } detail: {
            Group {
                switch section ?? .overview {
                case .overview: OverviewView()
                case .ports: PortsView()
                case .rules: RulesView()
                case .tables: TablesView()
                case .preview: PreviewView()
                }
            }
            .navigationTitle((section ?? .overview).rawValue)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    ApplyButton()
                }
            }
        }
        .alert("That didn’t work", isPresented: .init(
            get: { model.errorMessage != nil },
            set: { if !$0 { model.errorMessage = nil } }
        )) {
            Button("OK") {}
        } message: {
            Text(model.errorMessage ?? "")
        }
        .onChange(of: undoManager, initial: true) { model.undoManager = undoManager }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.refreshSystemState()
        }
    }

    private func badge(for section: AppSection) -> Int {
        switch section {
        case .rules: model.config.rules.count
        case .tables: model.config.tables.count
        default: 0
        }
    }
}

/// Loads the current rules into pf. Lives in the toolbar so it is reachable from every section.
struct ApplyButton: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Button {
            Task { await model.apply() }
        } label: {
            if model.isBusy {
                ProgressView().controlSize(.small)
            } else {
                switch model.status {
                case .inactive: Text("Activate")
                case .changed: Text("Apply Changes")
                case .active: Text("Up to Date")
                }
            }
        }
        .buttonStyle(.glassProminent)
        .disabled(!model.canApply || model.status == .active)
        .help(help)
    }

    private var help: String {
        if !model.config.isValid { return "Fix the rules marked with a warning first." }
        if model.syntaxError != nil { return "pf does not accept the rules. See “pf Rules”." }
        if model.status == .active { return "Your rules are loaded and up to date." }
        return "Load your rules into the firewall."
    }
}

extension View {
    /// A soft glow in the given color behind the top of a page, for glass to pick up.
    func glow(_ color: Color) -> some View {
        background(alignment: .top) {
            LinearGradient(colors: [color.opacity(0.45), color.opacity(0)], startPoint: .top, endPoint: .bottom)
                .frame(height: 460)
                .backgroundExtensionEffect()
                .ignoresSafeArea()
                .animation(.smooth, value: color)
        }
    }
}

extension AppModel.Status {
    var title: String {
        switch self {
        case .inactive: "Your rules are off"
        case .active: "Your rules are active"
        case .changed: "Changes not applied yet"
        }
    }

    var color: Color {
        switch self {
        case .inactive: .gray
        case .active: .green
        case .changed: .orange
        }
    }

    var symbol: String {
        switch self {
        case .inactive: "shield.slash"
        case .active: "checkmark.shield.fill"
        case .changed: "exclamationmark.shield.fill"
        }
    }
}
