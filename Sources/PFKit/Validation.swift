import Foundation

public enum AddressFamily: Sendable { case v4, v6 }

public enum Validation {
    /// Returns the family of an IP address or CIDR network, or nil if it is not valid.
    public static func addressFamily(of text: String) -> AddressFamily? {
        let parts = text.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 1 || parts.count == 2, let host = parts.first else { return nil }
        let prefix: Int?
        if parts.count == 2 {
            guard let value = Int(parts[1]), value >= 0, parts[1].allSatisfy(\.isNumber) else { return nil }
            prefix = value
        } else {
            prefix = nil
        }
        var v4 = in_addr()
        var v6 = in6_addr()
        if inet_pton(AF_INET, String(host), &v4) == 1 {
            return (prefix ?? 0) <= 32 ? .v4 : nil
        }
        if inet_pton(AF_INET6, String(host), &v6) == 1 {
            return (prefix ?? 0) <= 128 ? .v6 : nil
        }
        return nil
    }

    /// Parses `22`, `80, 443`, `8000:8100` into pf port tokens. Nil if anything is invalid.
    public static func portTokens(_ text: String) -> [String]? {
        let tokens = text
            .split(whereSeparator: { $0 == "," || $0 == " " })
            .map(String.init)
        var result: [String] = []
        for token in tokens {
            let bounds = token.replacingOccurrences(of: "-", with: ":")
                .split(separator: ":", omittingEmptySubsequences: false)
            guard bounds.count == 1 || bounds.count == 2 else { return nil }
            var numbers: [Int] = []
            for bound in bounds {
                guard bound.allSatisfy(\.isNumber), let port = Int(bound), (1...65535).contains(port) else {
                    return nil
                }
                numbers.append(port)
            }
            if numbers.count == 2, numbers[0] >= numbers[1] { return nil }
            result.append(numbers.map(String.init).joined(separator: ":"))
        }
        return result
    }

    /// The same ports as number ranges. Nil if anything is invalid.
    public static func portRanges(_ text: String) -> [ClosedRange<Int>]? {
        portTokens(text)?.map { token in
            let bounds = token.split(separator: ":").compactMap { Int($0) }
            return bounds[0]...(bounds.count == 2 ? bounds[1] : bounds[0])
        }
    }

    public static func isValidTableName(_ name: String) -> Bool {
        guard (1...31).contains(name.count), let first = name.unicodeScalars.first else { return false }
        let letters = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ")
        let allowed = letters.union(CharacterSet(charactersIn: "0123456789_"))
        return letters.contains(first) && name.unicodeScalars.allSatisfy(allowed.contains)
    }

    public static func isValidInterface(_ name: String) -> Bool {
        let allowed = CharacterSet.alphanumerics
        return name.count <= 15 && name.unicodeScalars.allSatisfy { allowed.contains($0) && $0.isASCII }
    }
}

public extension Rule {
    /// Human readable problems that keep this rule from being turned into valid pf syntax.
    func problems(tables: [AddressTable]) -> [String] {
        var problems: [String] = []
        for (label, endpoint) in [("Source", source), ("Destination", destination)] {
            switch endpoint.kind {
            case .any:
                break
            case .address:
                if Validation.addressFamily(of: endpoint.value) == nil {
                    problems.append("\(label) is not a valid IP address or network (e.g. 192.168.1.0/24).")
                }
            case .table:
                if !tables.contains(where: { $0.name == endpoint.value }) {
                    problems.append("\(label) refers to an address list that does not exist.")
                }
            }
        }
        if source.kind == .address, destination.kind == .address,
           let a = Validation.addressFamily(of: source.value),
           let b = Validation.addressFamily(of: destination.value), a != b {
            problems.append("Source and destination must both be IPv4 or both be IPv6.")
        }
        if proto.hasPorts, Validation.portTokens(ports) == nil {
            problems.append("Ports must be numbers from 1 to 65535, e.g. 22 or 80, 443 or 8000:8100.")
        }
        if !Validation.isValidInterface(interface) {
            problems.append("Interface name is not valid.")
        }
        return problems
    }
}

public extension AddressTable {
    func problems(in tables: [AddressTable]) -> [String] {
        var problems: [String] = []
        if !Validation.isValidTableName(name) {
            problems.append("Name must start with a letter and use only letters, digits and underscores (max. 31).")
        }
        if tables.filter({ $0.name == name }).count > 1 {
            problems.append("Another address list already uses this name.")
        }
        let invalid = addresses.filter { Validation.addressFamily(of: $0) == nil }
        if !invalid.isEmpty {
            problems.append("Not a valid address: \(invalid.prefix(3).joined(separator: ", "))")
        }
        return problems
    }
}

public extension FirewallConfig {
    /// True if every enabled rule and every address list can be written as pf syntax.
    var isValid: Bool {
        tables.allSatisfy { $0.problems(in: tables).isEmpty }
            && rules.filter(\.enabled).allSatisfy { $0.problems(tables: tables).isEmpty }
    }
}
