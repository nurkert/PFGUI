import Foundation

public struct Preset: Identifiable, Sendable {
    public let id: String
    public let symbol: String
    public let rule: Rule

    public var name: String { rule.name }

    init(_ symbol: String, _ rule: Rule) {
        self.id = rule.name
        self.symbol = symbol
        self.rule = rule
    }

    /// A fresh copy of the rule with its own identity.
    public func makeRule() -> Rule {
        var copy = rule
        copy.id = UUID()
        return copy
    }

    public static let all: [Preset] = [
        Preset("terminal", Rule(name: "Allow SSH", ports: "22")),
        Preset("globe", Rule(name: "Allow web server", ports: "80, 443")),
        Preset("rectangle.on.rectangle", Rule(name: "Allow screen sharing", ports: "5900")),
        Preset("folder", Rule(name: "Allow file sharing (SMB)", ports: "445")),
        Preset("dot.radiowaves.left.and.right", Rule(name: "Allow ping", proto: .icmp)),
        Preset("house", Rule(name: "Allow local network", proto: .any, source: .address("192.168.0.0/16"))),
        Preset("safari", Rule(name: "Allow outgoing web", direction: .outgoing, ports: "80, 443")),
        Preset("signpost.right", Rule(name: "Allow outgoing DNS", direction: .outgoing, proto: .tcpAndUdp, ports: "53")),
        Preset("hand.raised", Rule(name: "Block an address", action: .block, direction: .both, proto: .any, source: .address("203.0.113.1"))),
    ]
}
