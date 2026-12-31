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

// Decoding fills in defaults for anything missing, so files written by an older
// version of the app, or edited by hand, still load.

public extension Rule {
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        id = try values.decodeIfPresent(UUID.self, forKey: .id) ?? id
        enabled = try values.decodeIfPresent(Bool.self, forKey: .enabled) ?? enabled
        name = try values.decodeIfPresent(String.self, forKey: .name) ?? name
        action = try values.decodeIfPresent(RuleAction.self, forKey: .action) ?? action
        direction = try values.decodeIfPresent(Direction.self, forKey: .direction) ?? direction
        proto = try values.decodeIfPresent(NetProtocol.self, forKey: .proto) ?? proto
        source = try values.decodeIfPresent(Endpoint.self, forKey: .source) ?? source
        destination = try values.decodeIfPresent(Endpoint.self, forKey: .destination) ?? destination
        ports = try values.decodeIfPresent(String.self, forKey: .ports) ?? ports
        interface = try values.decodeIfPresent(String.self, forKey: .interface) ?? interface
    }
}

public extension AddressTable {
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try values.decodeIfPresent(UUID.self, forKey: .id) ?? UUID(),
            name: try values.decode(String.self, forKey: .name),
            addresses: try values.decodeIfPresent([String].self, forKey: .addresses) ?? [])
    }
}

public extension FirewallConfig {
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        rules = try values.decodeIfPresent([Rule].self, forKey: .rules) ?? rules
        tables = try values.decodeIfPresent([AddressTable].self, forKey: .tables) ?? tables
        blockIncomingByDefault = try values.decodeIfPresent(Bool.self, forKey: .blockIncomingByDefault) ?? blockIncomingByDefault
        blockOutgoingByDefault = try values.decodeIfPresent(Bool.self, forKey: .blockOutgoingByDefault) ?? blockOutgoingByDefault
        keepEssentials = try values.decodeIfPresent(Bool.self, forKey: .keepEssentials) ?? keepEssentials
        stealth = try values.decodeIfPresent(Bool.self, forKey: .stealth) ?? stealth
    }

    /// True if outgoing connections are blocked and no rule lets any of them through,
    /// which leaves this Mac without network access.
    var blocksAllOutgoing: Bool {
        blockOutgoingByDefault && !rules.contains {
            $0.enabled && $0.action == .pass && $0.direction != .incoming && $0.problems(tables: tables).isEmpty
        }
    }
}
