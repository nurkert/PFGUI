// Checks PFGUI's root scripts against the real firewall of this Mac.
//
// It loads a test rule, proves that pf really enforces it by connecting to a local
// test port, then removes everything again. Must run as root: `make selftest`.
import Foundation
import PFKit

let files = FileManager.default
let port = 47611
var failures = 0

@discardableResult
func sh(_ script: String) -> (status: Int32, output: String) {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/bin/sh")
    process.arguments = ["-c", script]
    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = pipe
    try! process.run()
    let output = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    process.waitUntilExit()
    return (process.terminationStatus, output)
}

@MainActor func check(_ name: String, _ passed: Bool, _ detail: @autoclosure () -> String = "") {
    print(passed ? "PASS  \(name)" : "FAIL  \(name)\n      \(detail().replacingOccurrences(of: "\n", with: "\n      "))")
    if !passed { failures += 1 }
}

@MainActor func exists(_ path: String) -> Bool { files.fileExists(atPath: path) }
func pfEnabled() -> Bool { sh("/sbin/pfctl -s info 2>/dev/null | /usr/bin/head -n 1").output.contains("Enabled") }
func loadedRules() -> String { sh("/sbin/pfctl -a '\(SystemScripts.anchor)' -sr 2>/dev/null").output }
func reachable() -> Bool { sh("/usr/bin/nc -z -G 2 127.0.0.1 \(port) >/dev/null 2>&1").status == 0 }
func md5(_ path: String) -> String { sh("/sbin/md5 -q '\(path)'").output }

func config(_ action: RuleAction) -> String {
    var config = FirewallConfig()
    config.keepEssentials = false  // the test port is on loopback, which the essentials always allow
    config.stealth = false         // reject instead of drop, so a blocked connection fails at once
    config.rules = [Rule(name: "PFGUI self-test", action: action, ports: "\(port)")]
    return Generator.anchorText(for: config)
}

guard getuid() == 0 else {
    print("This test changes the firewall and must run as root. Use: make selftest")
    exit(2)
}
guard !exists(SystemScripts.anchorFile), !exists(SystemScripts.tokenFile), !exists(SystemScripts.daemonPlist) else {
    print("PFGUI rules are in use on this Mac. Turn them off (and “Load rules at startup”) in the app, then run the test again.")
    exit(2)
}

let enabledBefore = pfEnabled()
let pfConfBefore = md5("/etc/pf.conf")
print("pf was \(enabledBefore ? "enabled" : "disabled") before the test.\n")

let listener = Process()
listener.executableURL = URL(fileURLWithPath: "/usr/bin/nc")
listener.arguments = ["-lk", "127.0.0.1", "\(port)"]
listener.standardOutput = FileHandle.nullDevice
listener.standardError = FileHandle.nullDevice
try! listener.run()
Thread.sleep(forTimeInterval: 0.5)

@MainActor func cleanUp() {
    sh(SystemScripts.deactivate)
    sh(SystemScripts.removeStartup)
    listener.terminate()
}

check("test port is reachable before anything is loaded", reachable())

// 1. Activate with a blocking rule
var result = sh(SystemScripts.apply(anchorText: config(.block)))
check("apply script succeeds", result.status == 0, result.output)
check("rules file is installed", (try? String(contentsOfFile: SystemScripts.anchorFile, encoding: .utf8)) == config(.block))
check("rules file belongs to root and is not writable by others",
      sh("/usr/bin/stat -f '%Su %Sp' '\(SystemScripts.anchorFile)'").output.hasPrefix("root -rw-r--r--"))
check("pf is enabled", pfEnabled())
check("enable token is stored", (try? String(contentsOfFile: SystemScripts.tokenFile, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
check("pf reports the rule in our anchor", loadedRules().contains("port = \(port)"), loadedRules())
check("pf really blocks the test port", !reachable())

// 2. Apply a change
let tokenBefore = try? String(contentsOfFile: SystemScripts.tokenFile, encoding: .utf8)
result = sh(SystemScripts.apply(anchorText: config(.pass)))
check("applying a change succeeds", result.status == 0, result.output)
check("changed rule replaces the old one", loadedRules().contains("pass") && !loadedRules().contains("block"), loadedRules())
check("test port is reachable again", reachable())
check("no second enable token is taken", (try? String(contentsOfFile: SystemScripts.tokenFile, encoding: .utf8)) == tokenBefore)

// 3. Broken rules are refused and change nothing
result = sh(SystemScripts.apply(anchorText: "this is not a firewall rule\n"))
check("broken rules are refused", result.status != 0)
check("refused rules leave the installed file alone", (try? String(contentsOfFile: SystemScripts.anchorFile, encoding: .utf8)) == config(.pass))
check("refused rules leave pf alone", loadedRules().contains("port = \(port)"))
check("no temporary file is left behind", sh("ls /tmp/pfgui.* 2>/dev/null").output.isEmpty)

// 4. Load at startup
sh(SystemScripts.apply(anchorText: config(.block)))
result = sh(SystemScripts.installStartup)
check("startup item installs", result.status == 0, result.output)
check("startup item is a valid property list owned by root",
      sh("/usr/bin/plutil -lint '\(SystemScripts.daemonPlist)'").status == 0
          && sh("/usr/bin/stat -f '%Su %Sp' '\(SystemScripts.daemonPlist)'").output.hasPrefix("root -rw-r--r--"))

// Put pf into the state it has after a restart: nothing loaded, no token.
sh("/sbin/pfctl -a '\(SystemScripts.anchor)' -F all 2>/dev/null")
sh("/sbin/pfctl -X \"$(/bin/cat '\(SystemScripts.tokenFile)')\" 2>/dev/null; /bin/rm -f '\(SystemScripts.tokenFile)'")
check("after a simulated restart nothing is loaded", loadedRules().isEmpty && reachable())

let plist = try! PropertyListSerialization.propertyList(
    from: Data(contentsOf: URL(fileURLWithPath: SystemScripts.daemonPlist)), format: nil) as! [String: Any]
let arguments = plist["ProgramArguments"] as! [String]
let boot = Process()
boot.executableURL = URL(fileURLWithPath: arguments[0])
boot.arguments = Array(arguments.dropFirst())
boot.standardOutput = FileHandle.nullDevice
boot.standardError = FileHandle.nullDevice
try! boot.run()
boot.waitUntilExit()
check("startup item runs without error", boot.terminationStatus == 0)
check("startup item loads the rules again", loadedRules().contains("port = \(port)") && pfEnabled() && !reachable(), loadedRules())

result = sh(SystemScripts.removeStartup)
check("startup item is removed", result.status == 0 && !exists(SystemScripts.daemonPlist))

// 5. What the app shows
let inspection = sh(SystemScripts.inspect).output
check("inspection shows status and rules", inspection.contains("Status: Enabled") && inspection.contains("port = \(port)"), inspection)
let command = (["/usr/sbin/lsof"] + PortScanner.lsofArguments).joined(separator: " ") + " 2>/dev/null || true"
let ports = PortScanner.parse(lsof: sh(command).output)
check("port scan as root finds the test port", ports.contains { $0.port == port && $0.transport == .tcp && $0.localOnly }, "\(ports.map(\.port))")

// 6. Turn off
result = sh(SystemScripts.deactivate)
check("turn off succeeds", result.status == 0, result.output)
check("turn off empties the anchor", loadedRules().isEmpty, loadedRules())
check("turn off removes rules file and token", !exists(SystemScripts.anchorFile) && !exists(SystemScripts.tokenFile))
check("test port is reachable after turning off", reachable())
check("pf is \(enabledBefore ? "still enabled" : "disabled again"), as before the test", pfEnabled() == enabledBefore)
check("/etc/pf.conf was never changed", md5("/etc/pf.conf") == pfConfBefore)
result = sh(SystemScripts.deactivate)
check("turning off twice is harmless", result.status == 0, result.output)

cleanUp()
print(failures == 0 ? "\nAll checks passed." : "\n\(failures) check(s) FAILED.")
exit(failures == 0 ? 0 : 1)
