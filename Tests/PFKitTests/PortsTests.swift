import Testing
@testable import PFKit

@Suite struct PortsTests {
    static let lsof = """
    p1
    claunchd
    f7
    PTCP
    n*:22
    f8
    PTCP
    n[::]:22
    p900
    cpostgres
    f5
    PTCP
    n[::1]:5432
    f6
    PTCP
    n10.0.0.9:5432
    p55659
    cllama-server
    f3
    PTCP
    n127.0.0.1:8080
    p648
    cmDNS\\x20Responder
    f9
    PUDP
    n*:5353
    f10
    PUDP
    n*:56511
    f11
    PUDP
    n*:*
    f12
    PUDP
    n192.168.0.2:5000->192.168.0.9:53
    """

    @Test func parsesLsof() {
        let ports = PortScanner.parse(lsof: Self.lsof)
        #expect(ports.map(\.port) == [22, 5353, 5432, 8080])
        #expect(ports[0].process == "launchd")
        #expect(ports[0].serviceName == "SSH")
        #expect(ports[1].transport == .udp)
        #expect(ports[1].process == "mDNS Responder")
        #expect(!ports[2].localOnly, "bound to loopback and a network address")
        #expect(ports[3].localOnly)
    }

    @Test func exposureFollowsRules() {
        var config = FirewallConfig()
        #expect(config.exposure(of: .tcp, port: 22) == .open)

        config.blockIncomingByDefault = true
        #expect(config.exposure(of: .tcp, port: 22) == .blocked)
        #expect(config.exposure(of: .udp, port: 68) == .open, "DHCP is an essential")

        config.rules = [Rule(ports: "22, 8000:8100")]
        #expect(config.exposure(of: .tcp, port: 22) == .open)
        #expect(config.exposure(of: .tcp, port: 8050) == .open)
        #expect(config.exposure(of: .udp, port: 22) == .blocked)
        #expect(config.exposure(of: .tcp, port: 23) == .blocked)

        config.rules = [Rule(source: .address("10.0.0.0/8"), ports: "22")]
        #expect(config.exposure(of: .tcp, port: 22) == .limited)

        config.rules = [Rule(action: .block, proto: .any), Rule(ports: "22")]
        #expect(config.exposure(of: .tcp, port: 22) == .blocked, "first match wins")

        config.rules = [Rule(enabled: false, ports: "22"), Rule(direction: .outgoing, ports: "22")]
        #expect(config.exposure(of: .tcp, port: 22) == .blocked)
    }
}
