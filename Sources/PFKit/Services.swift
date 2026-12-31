import Foundation

/// A well-known kind of traffic, so nobody has to remember port numbers.
public struct Service: Identifiable, Hashable, Sendable {
    public let name: String
    public let proto: NetProtocol
    public let ports: String

    public var id: String { name }

    public static let all: [Service] = [
        Service(name: "All traffic", proto: .any, ports: ""),
        Service(name: "Web (HTTP, HTTPS)", proto: .tcp, ports: "80, 443"),
        Service(name: "SSH (Remote Login)", proto: .tcp, ports: "22"),
        Service(name: "Screen Sharing", proto: .tcp, ports: "5900"),
        Service(name: "File Sharing (SMB)", proto: .tcp, ports: "445"),
        Service(name: "AirPlay", proto: .tcp, ports: "5000, 7000"),
        Service(name: "Printing", proto: .tcp, ports: "631"),
        Service(name: "Mail", proto: .tcp, ports: "25, 465, 587, 993"),
        Service(name: "DNS", proto: .tcpAndUdp, ports: "53"),
        Service(name: "Remote Desktop (RDP)", proto: .tcpAndUdp, ports: "3389"),
        Service(name: "WireGuard VPN", proto: .udp, ports: "51820"),
        Service(name: "Ping", proto: .icmp, ports: ""),
    ]
}

public extension Rule {
    /// The well-known service this rule is about, if its protocol and ports match one exactly.
    var service: Service? {
        let tokens = proto.hasPorts ? Validation.portTokens(ports) : []
        return Service.all.first { service in
            service.proto == proto && Validation.portTokens(service.ports) == tokens
        }
    }

    mutating func apply(_ service: Service) {
        proto = service.proto
        ports = service.ports
    }
}

public extension FirewallConfig {
    /// The earlier rule that already decides every connection this rule could match,
    /// which means this rule never has any effect.
    func ruleShadowing(_ rule: Rule) -> Rule? {
        guard rule.enabled, rule.problems(tables: tables).isEmpty else { return nil }
        for earlier in rules {
            if earlier.id == rule.id { return nil }
            if earlier.enabled, earlier.problems(tables: tables).isEmpty, earlier.covers(rule) { return earlier }
        }
        return nil
    }
}

extension Rule {
    /// True if every connection `other` matches is also matched by this rule.
    func covers(_ other: Rule) -> Bool {
        guard direction == .both || direction == other.direction else { return false }
        guard proto == .any || proto == other.proto
                || (proto == .tcpAndUdp && (other.proto == .tcp || other.proto == .udp)) else { return false }
        guard source.kind == .any || source == other.source else { return false }
        guard destination.kind == .any || destination == other.destination else { return false }
        guard interface.isEmpty || interface == other.interface else { return false }

        let mine = proto.hasPorts ? Validation.portRanges(ports) ?? [] : []
        if mine.isEmpty { return true }
        let theirs = other.proto.hasPorts ? Validation.portRanges(other.ports) ?? [] : []
        if theirs.isEmpty { return false }
        return theirs.allSatisfy { range in
            mine.contains { $0.lowerBound <= range.lowerBound && range.upperBound <= $0.upperBound }
        }
    }
}
