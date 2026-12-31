import AppKit
import Foundation
import Observation
import PFKit

@MainActor
@Observable
final class AppModel {
    enum Status { case inactive, active, changed }

    var config: FirewallConfig {
        didSet {
            guard config != oldValue else { return }
            undoManager?.registerUndo(withTarget: self) { model in
                MainActor.assumeIsolated { model.config = oldValue }
            }
            save()
            scheduleSyntaxCheck()
        }
    }

    /// The rules file currently installed in /etc/pf.anchors, if any.
    private(set) var installedText: String?
    /// True while pf holds our rules (since the last boot).
    private(set) var isLoaded = false
    private(set) var startsAtBoot = false
    /// What pfctl's parser says about the generated rules; nil if it accepts them.
    private(set) var syntaxError: String?
    private(set) var isBusy = false
    private(set) var interfaces: [String] = []
    /// Ports that programs on this Mac are listening on right now.
    private(set) var ports: [ListeningPort] = []
    /// True once the ports of system services have been looked up with admin rights.
    private(set) var includesSystemPorts = false
    @ObservationIgnored private var ownPorts: [ListeningPort] = []
    @ObservationIgnored private var systemPorts: [ListeningPort] = []
    var errorMessage: String?
    var inspection: String?

    /// The window's undo manager, so every change to the rules can be undone with ⌘Z.
    @ObservationIgnored var undoManager: UndoManager?
    @ObservationIgnored private var syntaxTask: Task<Void, Never>?

    private let configURL: URL

    init(configURL: URL = AppModel.defaultConfigURL) {
        self.configURL = configURL
        let loaded = Self.load(from: configURL)
        config = loaded.config
        errorMessage = loaded.problem
        refreshSystemState()
        scheduleSyntaxCheck()
        Task { await loadInterfaces() }
    }

    var generated: String { Generator.anchorText(for: config) }

    var status: Status {
        guard isLoaded, let installedText else { return .inactive }
        return installedText == generated ? .active : .changed
    }

    var canApply: Bool { !isBusy && config.isValid && syntaxError == nil }

    // MARK: Editing

    func upsert(_ rule: Rule) {
        if let index = config.rules.firstIndex(where: { $0.id == rule.id }) {
            config.rules[index] = rule
        } else {
            config.rules.append(rule)
        }
    }

    func moveRule(_ id: Rule.ID, toTop: Bool) {
        guard let index = config.rules.firstIndex(where: { $0.id == id }) else { return }
        var rules = config.rules
        let rule = rules.remove(at: index)
        rules.insert(rule, at: toTop ? 0 : rules.count)
        config.rules = rules
    }

    func duplicate(_ ids: Set<Rule.ID>) {
        for rule in config.rules where ids.contains(rule.id) {
            var copy = rule
            copy.id = UUID()
            copy.name = rule.name.isEmpty ? "" : "\(rule.name) copy"
            if let index = config.rules.firstIndex(where: { $0.id == rule.id }) {
                config.rules.insert(copy, at: index + 1)
            }
        }
    }

    /// A new address list with an unused name. It is not stored until `saveTable` is called.
    func newTable() -> AddressTable {
        var number = config.tables.count + 1
        while config.tables.contains(where: { $0.name == "list\(number)" }) { number += 1 }
        return AddressTable(name: "list\(number)")
    }

    /// Stores an address list. If it was renamed, the rules that use it follow.
    func saveTable(_ table: AddressTable) {
        var updated = config
        if let index = updated.tables.firstIndex(where: { $0.id == table.id }) {
            let old = updated.tables[index].name
            updated.tables[index] = table
            for i in updated.rules.indices where old != table.name {
                if updated.rules[i].source == .table(old) { updated.rules[i].source.value = table.name }
                if updated.rules[i].destination == .table(old) { updated.rules[i].destination.value = table.name }
            }
        } else {
            updated.tables.append(table)
        }
        config = updated
    }

    /// Opens or closes a port for everyone with as few rules as possible.
    func setPort(_ port: ListeningPort, open: Bool) {
        var updated = config
        updated.rules.removeAll { $0.isPlainPortRule(port.transport, port: port.port) }
        if updated.exposure(of: port.transport, port: port.port) != (open ? .open : .blocked) {
            let label = port.serviceName ?? "\(port.transport.rawValue.uppercased()) port \(port.port)"
            updated.rules.insert(
                Rule(
                    name: "\(open ? "Allow" : "Block") \(label)",
                    action: open ? .pass : .block,
                    proto: port.transport == .tcp ? .tcp : .udp,
                    ports: "\(port.port)"),
                at: 0)
        }
        config = updated
    }

    /// Finds the ports your own programs listen on. Needs no admin rights.
    func scanPorts() async {
        let output = await Shell.run("/usr/sbin/lsof", PortScanner.lsofArguments).output
        ownPorts = PortScanner.parse(lsof: output)
        let found = PortScanner.merge(ownPorts + systemPorts)
        if found != ports { ports = found }
    }

    /// Also finds the ports of system services, which only root can see.
    func scanSystemPorts() async {
        let command = (["/usr/sbin/lsof"] + PortScanner.lsofArguments).joined(separator: " ") + " 2>/dev/null || true"
        guard let output = await runPrivileged(command, prompt: "PFGUI wants to look for open ports of system services.")
        else { return }
        await scanPorts()
        let own = Set(ownPorts.map(\.id))
        systemPorts = PortScanner.parse(lsof: output).filter { !own.contains($0.id) }
        includesSystemPorts = true
        ports = PortScanner.merge(ownPorts + systemPorts)
    }

    // MARK: System

    func refreshSystemState() {
        let files = FileManager.default
        installedText = try? String(contentsOfFile: SystemScripts.anchorFile, encoding: .utf8)
        isLoaded = files.fileExists(atPath: SystemScripts.tokenFile)
        startsAtBoot = files.fileExists(atPath: SystemScripts.daemonPlist)
    }

    func apply() async {
        guard canApply else { return }
        await runPrivileged(
            SystemScripts.apply(anchorText: generated),
            prompt: "PFGUI wants to load your firewall rules.")
    }

    func deactivate() async {
        await runPrivileged(SystemScripts.deactivate, prompt: "PFGUI wants to remove your firewall rules.")
    }

    func setStartsAtBoot(_ enabled: Bool) async {
        await runPrivileged(
            enabled ? SystemScripts.installStartup : SystemScripts.removeStartup,
            prompt: enabled
                ? "PFGUI wants to load your firewall rules at startup."
                : "PFGUI wants to stop loading your firewall rules at startup.")
    }

    func inspect() async {
        if let output = await runPrivileged(SystemScripts.inspect, prompt: "PFGUI wants to read the firewall state.") {
            inspection = output.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    @discardableResult
    private func runPrivileged(_ script: String, prompt: String) async -> String? {
        guard !isBusy else { return nil }
        isBusy = true
        defer {
            isBusy = false
            refreshSystemState()
        }
        do {
            return try await Privileged.run(script, prompt: prompt)
        } catch is CancellationError {
            return nil
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }

    private func loadInterfaces() async {
        let result = await Shell.run("/sbin/ifconfig", ["-l"])
        interfaces = result.output.split(whereSeparator: \.isWhitespace).map(String.init)
    }

    /// Lets the real pfctl parser check the rules. This needs no admin rights.
    private func scheduleSyntaxCheck() {
        syntaxTask?.cancel()
        let text = generated
        syntaxTask = Task {
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            let file = FileManager.default.temporaryDirectory
                .appendingPathComponent("pfgui-check-\(UUID().uuidString).conf")
            defer { try? FileManager.default.removeItem(at: file) }
            guard (try? text.write(to: file, atomically: true, encoding: .utf8)) != nil else { return }
            let result = await Shell.run("/sbin/pfctl", ["-nf", file.path])
            guard !Task.isCancelled else { return }
            let messages = result.error
                .components(separatedBy: .newlines)
                .filter { $0.hasPrefix(file.path) }
                .map { "Line " + $0.dropFirst(file.path.count + 1) }
            syntaxError = messages.isEmpty ? nil : messages.joined(separator: "\n")
        }
    }

    // MARK: Import and export

    func exportConfig() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Firewall Rules.json"
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try Self.encoded(config).write(to: url, options: .atomic)
        } catch {
            errorMessage = "The rules could not be exported: \(error.localizedDescription)"
        }
    }

    /// Replaces all rules with the ones from a file. Can be undone.
    func importConfig() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            config = try JSONDecoder().decode(FirewallConfig.self, from: Data(contentsOf: url))
        } catch {
            errorMessage = "This file does not contain PFGUI rules."
        }
    }

    private static func encoded(_ config: FirewallConfig) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(config)
    }

    // MARK: Persistence

    static var defaultConfigURL: URL {
        let folder = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("PFGUI", isDirectory: true)
        return folder.appendingPathComponent("config.json")
    }

    /// Reads the saved rules. A file that cannot be read is never overwritten:
    /// it is moved aside first, so nothing the user built gets lost.
    private static func load(from url: URL) -> (config: FirewallConfig, problem: String?) {
        guard let data = try? Data(contentsOf: url) else { return (FirewallConfig(), nil) }
        if let config = try? JSONDecoder().decode(FirewallConfig.self, from: data) { return (config, nil) }
        let backup = url.deletingLastPathComponent().appendingPathComponent("config.unreadable.json")
        try? FileManager.default.removeItem(at: backup)
        try? FileManager.default.moveItem(at: url, to: backup)
        return (FirewallConfig(), "Your saved rules could not be read, so PFGUI starts without rules. The old file was kept as \(backup.path).")
    }

    private func save() {
        do {
            let url = configURL
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Self.encoded(config).write(to: url, options: .atomic)
        } catch {
            errorMessage = "Your rules could not be saved: \(error.localizedDescription)"
        }
    }
}
