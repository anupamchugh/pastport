import Foundation

/// Visits rolled up by site. The site is the host, or the registrable-looking suffix when the
/// host has a multi-part public suffix such as `co.uk`. No company names are listed.
public struct HostCluster: Equatable, Sendable {
    public let site: String
    public let visits: Int
    public let hosts: [String]
}

public enum HostClusters {
    private static let multiPartSuffixes: Set<String> = [
        "co.uk", "org.uk", "ac.uk", "gov.uk",
        "com.au", "net.au", "org.au",
        "co.in", "ac.in", "com.br", "co.jp", "com.sg", "co.nz", "com.mx",
    ]

    public static func site(for host: String) -> String {
        let host = host.lowercased()
        let labels = host.split(separator: ".").map(String.init)
        if host.contains(":") || labels.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isNumber) }) {
            return host
        }
        guard labels.count >= 2 else { return host }
        let lastTwo = labels.suffix(2).joined(separator: ".")
        if labels.count >= 3, multiPartSuffixes.contains(lastTwo) {
            return labels.suffix(3).joined(separator: ".")
        }
        return lastTwo
    }

    public static func group(_ visits: [Visit]) -> [HostCluster] {
        var counts: [String: Int] = [:]
        var hosts: [String: Set<String>] = [:]
        for visit in visits where !SensitiveTopics.matches(visit.title + " " + visit.cleanURL) {
            let site = site(for: visit.host)
            counts[site, default: 0] += 1
            hosts[site, default: []].insert(visit.host)
        }
        return counts.keys.sorted {
            let left = counts[$0, default: 0]
            let right = counts[$1, default: 0]
            return left != right ? left > right : $0 < $1
        }.map { site in
            HostCluster(site: site, visits: counts[site, default: 0], hosts: (hosts[site] ?? []).sorted())
        }
    }
}
