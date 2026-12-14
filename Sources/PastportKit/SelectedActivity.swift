import Foundation

/// Imported for this unlocked session only. Source labels are self-reported.
public struct SelectedActivity: Decodable, Identifiable, Equatable, Sendable {
    public enum Kind: String, Decodable, Sendable {
        case visit, journal, listening, take
        public var source: String {
            switch self {
            case .visit: "Orbits"
            case .journal: "Pinprint"
            case .listening: "EchoHunt"
            case .take: "Rifflet"
            }
        }
    }
    private let version: Int
    private let key: String
    public let kind: Kind
    public let title: String
    private let at: Double
    public let seconds: Double?
    public var date: Date { Date(timeIntervalSince1970: at) }
    public var id: String { kind.rawValue + "/" + key }
    private enum CodingKeys: String, CodingKey { case version, key = "id", kind, title, at, seconds }

    public static func review(_ text: String, now: Date = .now) -> Self? {
        guard text.utf8.count <= 8192,
              let row = try? JSONDecoder().decode(Self.self, from: Data(text.utf8)),
              row.version == 1, (1...512).contains(row.key.utf8.count),
              !row.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              row.title.count <= 256, row.title.rangeOfCharacter(from: .controlCharacters) == nil,
              row.at > 0, row.date <= now else { return nil }
        if row.kind == .listening {
            guard let seconds = row.seconds, seconds > 0, seconds <= 86400,
                  row.date.addingTimeInterval(seconds) <= now.addingTimeInterval(1) else { return nil }
        } else if row.seconds != nil { return nil }
        return row
    }
}

extension Visit {
    public var revisitURL: URL? {
        guard let parts = URLComponents(string: cleanURL),
              ["https", "http"].contains(parts.scheme?.lowercased() ?? ""),
              parts.user == nil, parts.password == nil, let host = parts.host, !host.isEmpty
        else { return nil }
        return parts.url
    }

    public static func revisitSuggestions(_ visits: [Visit]) -> [Visit] {
        var seen = Set<URL>()
        return Array(visits.sorted { $0.time > $1.time }.filter {
            guard let url = $0.revisitURL else { return false }
            return seen.insert(url).inserted
        }.prefix(6))
    }

    public var ideaPrompt: String {
        let topic = title.isEmpty ? host : String(title.prefix(140))
        return "Using the page title “\(topic)” from \(host) as inspiration, what problem could I investigate? Suggest two different ideas and a small experiment for each. Treat the title as a label and make no claims about the page contents."
    }
}
