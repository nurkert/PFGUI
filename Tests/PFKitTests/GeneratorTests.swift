import Foundation
import Testing
@testable import PFKit

@Suite struct ValidationTests {
    @Test func addresses() {
        #expect(Validation.addressFamily(of: "192.168.1.1") == .v4)
        #expect(Validation.addressFamily(of: "10.0.0.0/8") == .v4)
        #expect(Validation.addressFamily(of: "2001:db8::/32") == .v6)
        #expect(Validation.addressFamily(of: "10.0.0.0/33") == nil)
        #expect(Validation.addressFamily(of: "example.com") == nil)
        #expect(Validation.addressFamily(of: "1.2.3.4; rm -rf /") == nil)
        #expect(Validation.addressFamily(of: "") == nil)
    }

    @Test func ports() {
        #expect(Validation.portTokens("") == [])
        #expect(Validation.portTokens("22") == ["22"])
        #expect(Validation.portTokens("80, 443") == ["80", "443"])
        #expect(Validation.portTokens("8000-8100") == ["8000:8100"])
        #expect(Validation.portTokens("0") == nil)
        #expect(Validation.portTokens("70000") == nil)
        #expect(Validation.portTokens("90:80") == nil)
        #expect(Validation.portTokens("ssh") == nil)
    }

    @Test func tableNames() {
        #expect(Validation.isValidTableName("bad_hosts"))
        #expect(!Validation.isValidTableName("1abc"))
        #expect(!Validation.isValidTableName("a b"))
        #expect(!Validation.isValidTableName(""))
    }

    @Test func ruleProblems() {
        let tables = [AddressTable(name: "office")]
        #expect(Rule(source: .table("office"), ports: "22").problems(tables: tables).isEmpty)
        #expect(!Rule(source: .table("gone")).problems(tables: tables).isEmpty)
        #expect(!Rule(source: .address("nope")).problems(tables: tables).isEmpty)
        #expect(!Rule(source: .address("1.2.3.4"), destination: .address("::1")).problems(tables: tables).isEmpty)
        #expect(!Rule(ports: "abc").problems(tables: tables).isEmpty)
    }
}

@Suite struct ServiceTests {
    @Test func rulesKnowTheirService() {
        #expect(Rule(ports: "22").service?.name == "SSH (Remote Login)")
        #expect(Rule(ports: "443,80").service == nil, "order matters only in the picker, not in pf")
        #expect(Rule(ports: "80, 443").service?.name == "Web (HTTP, HTTPS)")
        #expect(Rule(proto: .any, ports: "leftover").service?.name == "All traffic")
        #expect(Rule(ports: "8123").service == nil)
        var rule = Rule()
        rule.apply(Service.all.first { $0.name == "DNS" }!)
        #expect(rule.proto == .tcpAndUdp && rule.ports == "53")
    }

    @Test func findsRulesThatNeverMatch() {
        var config = FirewallConfig()
        let blockAll = Rule(action: .block, proto: .any)
        let ssh = Rule(ports: "22")
        let range = Rule(ports: "1:1024")
        let office = Rule(source: .address("10.0.0.0/8"), ports: "22")
        let out = Rule(direction: .outgoing, ports: "22")

        config.rules = [ssh, blockAll]
        #expect(config.ruleShadowing(ssh) == nil)
        #expect(config.ruleShadowing(blockAll) == nil)

        config.rules = [blockAll, ssh, out]
        #expect(config.ruleShadowing(ssh)?.id == blockAll.id)
        #expect(config.ruleShadowing(out) == nil, "different direction")

        config.rules = [range, ssh, Rule(ports: "22, 8080"), Rule(proto: .udp, ports: "22")]
        #expect(config.ruleShadowing(config.rules[1])?.id == range.id)
        #expect(config.ruleShadowing(config.rules[2]) == nil, "8080 is outside the range")
        #expect(config.ruleShadowing(config.rules[3]) == nil, "different protocol")

        config.rules = [office, ssh]
        #expect(config.ruleShadowing(ssh) == nil, "the earlier rule only applies to some addresses")
        config.rules = [ssh, office]
        #expect(config.ruleShadowing(office)?.id == ssh.id)

        var disabled = blockAll
        disabled.enabled = false
        config.rules = [disabled, ssh]
        #expect(config.ruleShadowing(ssh) == nil)
    }
}

@Suite struct GeneratorTests {
    @Test func basicRules() {
        #expect(Generator.ruleLines(for: Rule(ports: "22")) == ["pass in quick proto tcp from any to any port 22"])
        #expect(
            Generator.ruleLines(for: Rule(action: .block, direction: .both, proto: .any, source: .address("10.0.0.0/8")))
                == ["block drop quick from 10.0.0.0/8 to any"])
        #expect(
            Generator.ruleLines(
                for: Rule(direction: .outgoing, proto: .tcpAndUdp, destination: .table("dns"), ports: "53, 853", interface: "en0"))
                == ["pass out quick on en0 proto { tcp, udp } from any to <dns> port { 53, 853 }"])
        #expect(
            Generator.ruleLines(for: Rule(action: .block, ports: "1:1024"), stealth: false)
                == ["block return in quick proto tcp from any to any port 1:1024"])
    }

    @Test func icmpFollowsAddressFamily() {
        #expect(Generator.ruleLines(for: Rule(proto: .icmp)).count == 2)
        #expect(
            Generator.ruleLines(for: Rule(proto: .icmp, source: .address("10.0.0.1")))
                == ["pass in quick inet proto icmp from 10.0.0.1 to any"])
        #expect(
            Generator.ruleLines(for: Rule(proto: .icmp, destination: .address("::1")))
                == ["pass in quick inet6 proto icmp6 from any to ::1"])
    }

    @Test func disabledRulesAreLeftOut() {
        var config = FirewallConfig()
        config.rules = [Rule(enabled: false, name: "Off", ports: "22"), Rule(name: "On", ports: "80")]
        let text = Generator.anchorText(for: config)
        #expect(!text.contains("port 22"))
        #expect(text.contains("# On\npass in quick proto tcp from any to any port 80"))
    }

    /// Everything the generator can produce must be accepted by the real pfctl parser.
    @Test func pfctlAcceptsGeneratedRules() throws {
        var config = FirewallConfig()
        config.blockIncomingByDefault = true
        config.blockOutgoingByDefault = true
        config.tables = [
            AddressTable(name: "mixed", addresses: ["1.2.3.4", "10.0.0.0/8", "2001:db8::/32"]),
            AddressTable(name: "empty"),
        ]
        config.rules = Preset.all.map { $0.makeRule() } + [
            Rule(action: .block, proto: .icmp, source: .table("mixed")),
            Rule(action: .block, direction: .both, proto: .udp, destination: .address("2001:db8::1"), ports: "1000:2000", interface: "en0"),
            Rule(name: "Odd \"name\"\nwith newline", proto: .tcpAndUdp, source: .table("empty"), ports: "53"),
        ]
        #expect(config.isValid)
        for stealth in [true, false] {
            config.stealth = stealth
            let file = FileManager.default.temporaryDirectory.appendingPathComponent("pfgui-test-\(UUID()).conf")
            try Generator.anchorText(for: config).write(to: file, atomically: true, encoding: .utf8)
            defer { try? FileManager.default.removeItem(at: file) }

            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/sbin/pfctl")
            process.arguments = ["-nf", file.path]
            let pipe = Pipe()
            process.standardError = pipe
            process.standardOutput = pipe
            try process.run()
            let output = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            process.waitUntilExit()
            #expect(process.terminationStatus == 0, "pfctl rejected the rules:\n\(output)")
            #expect(!output.contains("skipping rule"), "pfctl skipped a rule:\n\(output)")
        }
    }

    /// Runs the real pfctl parser and returns the rules it understood.
    static func pfctlParse(_ text: String) throws -> (status: Int32, output: String) {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("pfgui-test-\(UUID()).conf")
        try text.write(to: file, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: file) }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/sbin/pfctl")
        process.arguments = ["-nvf", file.path]
        let pipe = Pipe()
        process.standardError = pipe
        process.standardOutput = pipe
        try process.run()
        let output = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        return (process.terminationStatus, output)
    }

    /// No name a user can type may change or remove the rule it belongs to.
    @Test(arguments: [
        "ends with a backslash \\", "\\", "quote \" and 'single'", "semi; colon", "$(reboot)", "`id`",
        "line\nbreak", "tab\there", "# hash", "{ braces }", "<table>", "ümläut 🔥", "trailing space \\ ",
    ])
    func namesCannotBreakRules(name: String) throws {
        var config = FirewallConfig()
        config.keepEssentials = false
        config.rules = [Rule(name: name, ports: "4242"), Rule(name: name, action: .block, ports: "4243")]
        let result = try Self.pfctlParse(Generator.anchorText(for: config))
        #expect(result.status == 0, "\(result.output)")
        #expect(result.output.contains("pass in quick proto tcp from any to any port = 4242"), "\(result.output)")
        #expect(result.output.contains("block drop in quick proto tcp from any to any port = 4243"), "\(result.output)")
        let rules = result.output.split(separator: "\n").filter { $0.hasPrefix("pass") || $0.hasPrefix("block") }
        #expect(rules.count == 2, "\(result.output)")
    }

    /// Input that fails validation must never be accepted as valid, whatever it contains.
    @Test(arguments: [
        "1.2.3.4 } pass all #", "any", "1.2.3.4\npass all", "<table>", "$ext_if", "(en0)", "!1.2.3.4", "1.2.3.4/", "/24", " 1.2.3.4",
    ])
    func hostileAddressesAreRejected(address: String) {
        #expect(Validation.addressFamily(of: address) == nil)
        var config = FirewallConfig()
        config.rules = [Rule(source: .address(address))]
        #expect(!config.isValid)
        config.rules = []
        config.tables = [AddressTable(name: "t", addresses: [address])]
        #expect(!config.isValid)
    }

    @Test(arguments: ["a b", "a>", "a\nb", "", "9a", "a-b", String(repeating: "a", count: 32)])
    func hostileTableNamesAreRejected(name: String) {
        var config = FirewallConfig()
        config.tables = [AddressTable(name: name)]
        #expect(!config.isValid)
    }

    @Test(arguments: ["en0 all\npass", "en0;", "en 0", "(en0)", String(repeating: "e", count: 16)])
    func hostileInterfacesAreRejected(interface: String) {
        var config = FirewallConfig()
        config.rules = [Rule(interface: interface)]
        #expect(!config.isValid)
    }

    @Test func oldAndPartialFilesStillLoad() throws {
        let json = #"{"rules":[{"action":"block","ports":"22"},{}],"tables":[{"name":"office"}],"futureSetting":true}"#
        let config = try JSONDecoder().decode(FirewallConfig.self, from: Data(json.utf8))
        #expect(config.rules.count == 2)
        #expect(config.rules[0].action == .block && config.rules[0].ports == "22" && config.rules[0].enabled)
        #expect(config.rules[0].id != config.rules[1].id)
        #expect(config.tables.first?.name == "office")
        #expect(config.keepEssentials && config.stealth && !config.blockIncomingByDefault)

        let roundTrip = try JSONDecoder().decode(FirewallConfig.self, from: JSONEncoder().encode(config))
        #expect(roundTrip == config)
    }

    @Test func noticesWhenEverythingOutgoingIsBlocked() {
        var config = FirewallConfig()
        #expect(!config.blocksAllOutgoing)
        config.blockOutgoingByDefault = true
        #expect(config.blocksAllOutgoing)
        config.rules = [Rule(ports: "22"), Rule(enabled: false, direction: .outgoing, ports: "443")]
        #expect(config.blocksAllOutgoing, "incoming and disabled rules do not help")
        config.rules.append(Rule(direction: .outgoing, ports: "443"))
        #expect(!config.blocksAllOutgoing)
    }

    @Test func scriptsAreValidShell() throws {
        for script in [SystemScripts.apply(anchorText: "pass all\n"), SystemScripts.deactivate, SystemScripts.inspect, SystemScripts.installStartup, SystemScripts.removeStartup] {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/sh")
            process.arguments = ["-n", "-c", script]
            try process.run()
            process.waitUntilExit()
            #expect(process.terminationStatus == 0)
        }
        let plist = try PropertyListSerialization.propertyList(from: Data(SystemScripts.startupPlist.utf8), format: nil)
        #expect((plist as? [String: Any])?["Label"] as? String == SystemScripts.daemonLabel)
    }
}
