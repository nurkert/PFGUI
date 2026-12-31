import Foundation

public enum RuleAction: String, Codable, CaseIterable, Sendable {
    case pass, block
}

public enum Direction: String, Codable, CaseIterable, Sendable {
    case incoming, outgoing, both
}

public enum NetProtocol: String, Codable, CaseIterable, Sendable {
    case any, tcp, udp, tcpAndUdp, icmp

    public var hasPorts: Bool { self == .tcp || self == .udp || self == .tcpAndUdp }
}

/// One side (source or destination) of a rule.
public struct Endpoint: Codable, Hashable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        case any, address, table
    }

    public var kind: Kind
    /// IP address / CIDR network for `.address`, table name for `.table`.
    public var value: String

    public init(kind: Kind = .any, value: String = "") {
        self.kind = kind
        self.value = value
    }

    public static let any = Endpoint()
    public static func address(_ value: String) -> Endpoint { Endpoint(kind: .address, value: value) }
    public static func table(_ name: String) -> Endpoint { Endpoint(kind: .table, value: name) }
}

public struct Rule: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var enabled: Bool
    public var name: String
    public var action: RuleAction
    public var direction: Direction
    public var proto: NetProtocol
    public var source: Endpoint
    public var destination: Endpoint
    /// Destination ports, e.g. `22`, `80, 443` or `8000:8100`. Empty means any port.
    public var ports: String
    /// Network interface such as `en0`. Empty means all interfaces.
    public var interface: String

    public init(
        id: UUID = UUID(),
        enabled: Bool = true,
        name: String = "",
        action: RuleAction = .pass,
        direction: Direction = .incoming,
        proto: NetProtocol = .tcp,
        source: Endpoint = .any,
        destination: Endpoint = .any,
        ports: String = "",
        interface: String = ""
    ) {
        self.id = id
        self.enabled = enabled
        self.name = name
        self.action = action
        self.direction = direction
        self.proto = proto
        self.source = source
        self.destination = destination
        self.ports = ports
        self.interface = interface
    }
}

/// A named list of addresses that rules can refer to (a pf table).
public struct AddressTable: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var addresses: [String]

    public init(id: UUID = UUID(), name: String, addresses: [String] = []) {
        self.id = id
        self.name = name
        self.addresses = addresses
    }
}

public struct FirewallConfig: Codable, Equatable, Sendable {
    public var rules: [Rule] = []
    public var tables: [AddressTable] = []
    public var blockIncomingByDefault = false
    public var blockOutgoingByDefault = false
    /// Always allow loopback, ICMPv6 and DHCP so basic networking keeps working.
    public var keepEssentials = true
    /// Drop blocked packets silently instead of answering with a rejection.
    public var stealth = true

    public init() {}
}
