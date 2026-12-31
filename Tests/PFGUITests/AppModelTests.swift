import Foundation
import PFKit
import Testing
@testable import PFGUI

/// Every test gets its own folder, so the real rules of whoever runs the tests are never touched.
@MainActor
@Suite struct AppModelTests {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("pfgui-tests-\(UUID())")
    var url: URL { folder.appendingPathComponent("config.json") }

    func makeModel() -> AppModel { AppModel(configURL: url) }

    @Test func startsEmptyAndWritesNothingUntilChanged() {
        let model = makeModel()
        #expect(model.config == FirewallConfig())
        #expect(!FileManager.default.fileExists(atPath: url.path))
        #expect(model.errorMessage == nil)
    }

    @Test func changesAreSavedAndLoadedAgain() {
        let model = makeModel()
        model.upsert(Rule(name: "SSH", ports: "22"))
        model.config.blockIncomingByDefault = true
        model.saveTable(AddressTable(name: "office", addresses: ["10.0.0.0/8"]))

        let reloaded = makeModel()
        #expect(reloaded.config == model.config)
        #expect(reloaded.config.rules.first?.name == "SSH")
    }

    @Test func unreadableFileIsKeptNotOverwritten() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("this is not json".utf8).write(to: url)

        let model = makeModel()
        #expect(model.config == FirewallConfig())
        #expect(model.errorMessage != nil)
        let backup = folder.appendingPathComponent("config.unreadable.json")
        #expect(try String(contentsOf: backup, encoding: .utf8) == "this is not json")

        model.upsert(Rule(ports: "22"))
        #expect(try String(contentsOf: backup, encoding: .utf8) == "this is not json")
    }

    @Test func upsertReplacesByIdentity() {
        let model = makeModel()
        var rule = Rule(name: "A", ports: "22")
        model.upsert(rule)
        rule.name = "B"
        model.upsert(rule)
        #expect(model.config.rules.map(\.name) == ["B"])
    }

    @Test func duplicateAndMove() {
        let model = makeModel()
        let a = Rule(name: "A"), b = Rule(name: "B"), c = Rule(name: "C")
        model.config.rules = [a, b, c]
        model.duplicate([b.id])
        #expect(model.config.rules.map(\.name) == ["A", "B", "B copy", "C"])
        #expect(Set(model.config.rules.map(\.id)).count == 4)
        model.moveRule(c.id, toTop: true)
        #expect(model.config.rules.map(\.name) == ["C", "A", "B", "B copy"])
        model.moveRule(c.id, toTop: false)
        #expect(model.config.rules.last?.name == "C")
    }

    @Test func renamingAListKeepsRulesPointingAtIt() {
        let model = makeModel()
        var table = model.newTable()
        model.saveTable(table)
        model.upsert(Rule(source: .table(table.name), ports: "22"))
        model.upsert(Rule(destination: .address("10.0.0.1")))

        table.name = "office"
        model.saveTable(table)
        #expect(model.config.tables.map(\.name) == ["office"])
        #expect(model.config.rules[0].source == .table("office"))
        #expect(model.config.rules[1].destination == .address("10.0.0.1"))
        #expect(model.config.isValid)
        #expect(model.newTable().name != "office")
    }

    @Test func portButtonsAddAndRemoveOnlyWhatIsNeeded() {
        let model = makeModel()
        let ssh = ListeningPort(transport: .tcp, port: 22, process: "sshd", localOnly: false)

        model.setPort(ssh, open: true)
        #expect(model.config.rules.isEmpty, "already open, no rule needed")

        model.setPort(ssh, open: false)
        #expect(model.config.rules.count == 1)
        #expect(model.config.exposure(of: .tcp, port: 22) == .blocked)
        #expect(model.config.rules[0].name == "Block SSH")

        model.setPort(ssh, open: true)
        #expect(model.config.rules.isEmpty, "the block rule is removed instead of adding an allow rule")

        model.config.blockIncomingByDefault = true
        model.setPort(ssh, open: true)
        #expect(model.config.exposure(of: .tcp, port: 22) == .open)
        #expect(model.config.exposure(of: .tcp, port: 23) == .blocked)
        model.setPort(ssh, open: false)
        #expect(model.config.rules.isEmpty)
    }

    @Test func everyChangeCanBeUndoneAndRedone() {
        let model = makeModel()
        let undo = UndoManager()
        undo.groupsByEvent = false
        model.undoManager = undo

        func change(_ body: () -> Void) {
            undo.beginUndoGrouping()
            body()
            undo.endUndoGrouping()
        }

        change { model.upsert(Rule(name: "A")) }
        change { model.config.blockIncomingByDefault = true }
        let final = model.config

        undo.undo()
        #expect(!model.config.blockIncomingByDefault && model.config.rules.count == 1)
        undo.undo()
        #expect(model.config == FirewallConfig())
        undo.redo()
        undo.redo()
        #expect(model.config == final)
        #expect(makeModel().config == final, "undo and redo are saved too")
    }

    @Test func statusNeedsLoadedRulesThatMatch() {
        let model = makeModel()
        #expect(model.status == .inactive || model.status == .changed || model.status == .active)
        #expect(model.canApply)
        model.upsert(Rule(source: .address("not an address")))
        #expect(!model.canApply, "invalid rules can never be applied")
    }
}

@Suite struct PrivilegedTests {
    /// What the shell receives through AppleScript must be exactly the script we wrote.
    @Test(arguments: [
        "printf '%s' \"double\" 'single'",
        "printf '%s' 'back\\\\slash'",
        "printf '%s' '$HOME `id` $(id)'",
        "A=1\nB=2\nprintf '%s' \"$A$B\"",
        "printf '%s' 'ümläut 🔥'",
        "/usr/bin/awk '/x/ { print $NF }' /dev/null; printf done",
    ])
    func appleScriptPassesScriptsThroughUnchanged(script: String) async {
        let direct = await Shell.run("/bin/sh", ["-c", script])
        let source = Privileged.appleScript(for: script, prompt: "unused \"prompt\"", asAdmin: false)
        let viaAppleScript = await Shell.run("/usr/bin/osascript", ["-e", source])
        #expect(viaAppleScript.status == 0, "\(viaAppleScript.error)")
        #expect(viaAppleScript.output.trimmingCharacters(in: .newlines) == direct.output)
    }

    /// The real scripts must survive the same trip and still be valid shell.
    @Test func realScriptsSurviveQuoting() async {
        for script in [SystemScripts.apply(anchorText: "pass all # \"quoted\" \\ \n"), SystemScripts.deactivate, SystemScripts.inspect, SystemScripts.installStartup] {
            let check = "/bin/cat <<'PFGUI_EOF' | /bin/sh -n && printf ok\n\(script)\nPFGUI_EOF"
            let source = Privileged.appleScript(for: check, prompt: "", asAdmin: false)
            let result = await Shell.run("/usr/bin/osascript", ["-e", source])
            #expect(result.output.trimmingCharacters(in: .newlines) == "ok", "\(result.error)")
        }
    }
}
