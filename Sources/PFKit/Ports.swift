import Foundation

public enum Transport: String, Codable, Sendable, CaseIterable {
    case tcp, udp
}

/// A port some program on this Mac is waiting for connections on.
public struct ListeningPort: Identifiable, Hashable, Sendable {
    public var transport: Transport
    public var port: Int
    public var process: String
    /// True if it only listens on the loopback interface and so cannot be reached from the network.
    public var localOnly: Bool

    public var id: String { "\(transport.rawValue)/\(port)/\(process)" }

    public init(transport: Transport, port: Int, process: String, localOnly: Bool) {
        self.transport = transport
        self.port = port
        self.process = process
        self.localOnly = localOnly
    }

    /// The usual name of the service on this port, if it is a well-known one.
    public var serviceName: String? { Self.services[port] }

    private static let services: [Int: String] = [
        22: "SSH", 53: "DNS", 80: "Web (HTTP)", 88: "Kerberos", 123: "Time (NTP)", 137: "NetBIOS",
        138: "NetBIOS", 139: "NetBIOS", 443: "Web (HTTPS)", 445: "File Sharing (SMB)", 500: "VPN (IKE)",
        548: "File Sharing (AFP)", 631: "Printing", 3283: "Remote Desktop", 3306: "MySQL",
        3689: "Media Sharing", 4500: "VPN (IPsec)", 5000: "AirPlay", 5353: "Bonjour", 5432: "PostgreSQL",
        5900: "Screen Sharing", 6379: "Redis", 7000: "AirPlay", 8080: "Web (alternative)",
    ]
}

public enum PortScanner {
    /// Arguments for `/usr/sbin/lsof` that produce the output `parse(lsof:)` expects.
    public static let lsofArguments = ["+c", "0", "-nP", "-iTCP", "-sTCP:LISTEN", "-iUDP", "-F", "cPn"]

    /// Parses lsof field output: TCP sockets in LISTEN state and bound, unconnected UDP
    /// sockets, without the temporary high UDP ports programs open for outgoing traffic.
    ///
    /// lsof only sees the processes of the user it runs as; as root it sees all of them.
    public static func parse(lsof output: String) -> [ListeningPort] {
        var found: [ListeningPort] = []
        var process = "Unknown"
        var transport: Transport?
        for line in output.split(whereSeparator: \.isNewline) {
            let value = String(line.dropFirst())
            switch line.first {
            case "c":
                process = value.replacingOccurrences(of: "\\x20", with: " ")
            case "P":
                transport = Transport(rawValue: value.lowercased())
            case "n":
                guard let transport, !value.contains("->"),
                      let colon = value.lastIndex(of: ":"),
                      let port = Int(value[value.index(after: colon)...]), port > 0 else { continue }
                if transport == .udp, port >= 49152 { continue }
                let host = value[..<colon].trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
                let isLoopback = host.hasPrefix("127.") || host == "::1" || host.hasSuffix("%lo0")
                found.append(ListeningPort(transport: transport, port: port, process: process, localOnly: isLoopback))
            default:
                break
            }
        }
        return merge(found)
    }

    /// Combines entries for the same port and program. A port counts as local only
    /// if every socket behind it is bound to the loopback interface.
    public static func merge(_ ports: [ListeningPort]) -> [ListeningPort] {
        var merged: [String: ListeningPort] = [:]
        for var port in ports {
            if let existing = merged[port.id] { port.localOnly = existing.localOnly && port.localOnly }
            merged[port.id] = port
        }
        return merged.values.sorted { ($0.port, $0.process, $0.transport.rawValue) < ($1.port, $1.process, $1.transport.rawValue) }
    }
}

/// What the rules do with incoming connections to a port.
public enum Exposure: Sendable {
    /// Anyone can connect.
    case open
    /// Depends on who connects, or through which interface.
    case limited
    /// Nobody can connect.
    case blocked
}

public extension FirewallConfig {
    /// Works out how the rules treat incoming connections to a port, the same way pf would.
    func exposure(of transport: Transport, port: Int) -> Exposure {
        if keepEssentials, transport == .udp, port == 68 || port == 546 { return .open }

        var conditional: Set<RuleAction> = []
        var decision: RuleAction = blockIncomingByDefault ? .block : .pass
        for rule in rules where rule.matchesIncoming(transport, port: port, tables: tables) {
            if rule.source.kind != .any || rule.destination.kind != .any || !rule.interface.isEmpty {
                conditional.insert(rule.action)
            } else {
                decision = rule.action
                break
            }
        }
        if conditional.contains(decision == .pass ? .block : .pass) { return .limited }
        return decision == .pass ? .open : .blocked
    }
}

public extension Rule {
    /// True if this rule applies to exactly this one port for everyone, in the incoming direction.
    func isPlainPortRule(_ transport: Transport, port: Int) -> Bool {
        direction == .incoming && proto == (transport == .tcp ? .tcp : .udp)
            && source.kind == .any && destination.kind == .any && interface.isEmpty
            && Validation.portTokens(ports) == ["\(port)"]
    }

    internal func matchesIncoming(_ transport: Transport, port: Int, tables: [AddressTable]) -> Bool {
        guard enabled, direction != .outgoing, problems(tables: tables).isEmpty else { return false }
        switch proto {
        case .any: return true
        case .icmp: return false
        case .tcp: if transport != .tcp { return false }
        case .udp: if transport != .udp { return false }
        case .tcpAndUdp: break
        }
        let ranges = Validation.portRanges(ports) ?? []
        return ranges.isEmpty || ranges.contains { $0.contains(port) }
    }
}
