import Foundation

/// A history question as data. Building one does nothing. `bookings(in:)` is the interpreter.
/// There is no SQL in this type.
public indirect enum HistoryQuery: Sendable, Equatable {
    public static let schema = "pastport.history_query.v1"

    case pathContains(String)
    case titleContains(String)
    case domain(String)
    case dateWindow(start: Date, end: Date)
    case sequence(first: HistoryQuery, then: HistoryQuery, within: TimeInterval)
    case all([HistoryQuery])
    case any([HistoryQuery])
    case not(HistoryQuery)

    /// Confirmation, itinerary, checkout, and ticket, using the same signals as `Bookings`.
    public static var bookings: HistoryQuery { bookings(kinds: Set(kindOrder)) }

    public static func bookings(kinds: Set<Booking.Kind>) -> HistoryQuery {
        .any(kindOrder.filter(kinds.contains).flatMap { signals(for: $0) })
    }

    public func then(_ next: HistoryQuery, within: TimeInterval) -> HistoryQuery {
        .sequence(first: self, then: next, within: within)
    }

    /// Same rows `Bookings.scan` returns for the visits this query admits.
    public func bookings(in visits: [Visit]) -> [Booking] {
        switch self {
        case .sequence(let first, let then, let within):
            return Bookings.scan(from: paired(first: first, then: then, within: within, visits: visits))
        case .all(let parts):
            let narrowed = visits.filter { visit in
                parts.allSatisfy { part in
                    if case .sequence = part { return true }
                    return part.admits(visit)
                }
            }
            let sequences: [(HistoryQuery, HistoryQuery, TimeInterval)] = parts.compactMap { part in
                if case .sequence(let first, let then, let within) = part { return (first, then, within) }
                return nil
            }
            guard !sequences.isEmpty else { return Bookings.scan(from: narrowed) }
            let chosen = sequences.flatMap { paired(first: $0.0, then: $0.1, within: $0.2, visits: narrowed) }
            return Bookings.scan(from: chosen)
        default:
            return Bookings.scan(from: visits.filter(admits))
        }
    }

    public func chips() -> [HistoryQueryChip] {
        guard let kinds = activeKinds() else {
            return [HistoryQueryChip(id: "query", title: "This query", on: true)]
        }
        return Self.kindOrder.map { kind in
            HistoryQueryChip(id: kind.rawValue, title: kind.rawValue.capitalized, on: kinds.contains(kind))
        }
    }

    /// Turns one kind chip on or off and returns the query the compiler should run next.
    public func togglingChip(_ id: String) -> HistoryQuery {
        guard var kinds = activeKinds(), let kind = Booking.Kind(rawValue: id) else { return self }
        if kinds.contains(kind) { kinds.remove(kind) } else { kinds.insert(kind) }
        return Self.bookings(kinds: kinds)
    }

    public func jsonData() throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(self)
    }

    public static func decode(_ data: Data) throws -> HistoryQuery {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(HistoryQuery.self, from: data)
    }

    func admits(_ visit: Visit) -> Bool {
        switch self {
        case .pathContains(let fragment):
            return visit.url.lowercased().contains(fragment.lowercased())
        case .titleContains(let phrase):
            return Bookings.containsWord(anyOf: [phrase], in: visit.title)
        case .domain(let suffix):
            let host = visit.host
            let wanted = suffix.lowercased()
            return host == wanted || host.hasSuffix("." + wanted)
        case .dateWindow(let start, let end):
            return visit.time >= start && visit.time <= end
        case .all(let parts):
            return parts.allSatisfy { $0.admits(visit) }
        case .any(let parts):
            return parts.contains { $0.admits(visit) }
        case .not(let part):
            return !part.admits(visit)
        case .sequence:
            return false
        }
    }

    private static let kindOrder: [Booking.Kind] = [.confirmation, .itinerary, .checkout, .ticket]

    private static func signals(for kind: Booking.Kind) -> [HistoryQuery] {
        let paths = Bookings.pathSignals.filter { $0.1 == kind }.map { HistoryQuery.pathContains($0.0) }
        let titles = Bookings.titleSignals.filter { $0.1 == kind }.map { HistoryQuery.titleContains($0.0) }
        let params = kind == .confirmation ? Bookings.paramSignals.map { HistoryQuery.pathContains($0) } : []
        return paths + titles + params
    }

    private func activeKinds() -> Set<Booking.Kind>? {
        guard case .any(let parts) = self else { return nil }
        var leftover = parts
        var on = Set<Booking.Kind>()
        for kind in Self.kindOrder {
            let signals = Self.signals(for: kind)
            let present = signals.filter { leftover.contains($0) }
            if present.isEmpty { continue }
            if present.count != signals.count { return nil }
            on.insert(kind)
            leftover.removeAll { signals.contains($0) }
        }
        return leftover.isEmpty ? on : nil
    }

    private func paired(first: HistoryQuery, then: HistoryQuery, within: TimeInterval, visits: [Visit]) -> [Visit] {
        let ordered = visits.sorted { $0.time < $1.time }
        var chosen: [Visit] = []
        for index in ordered.indices where first.admits(ordered[index]) {
            let start = ordered[index].time
            guard let match = ordered[ordered.index(after: index)...].first(where: {
                $0.time.timeIntervalSince(start) <= within && then.admits($0)
            }) else { continue }
            chosen.append(ordered[index])
            chosen.append(match)
        }
        return chosen
    }
}

public struct HistoryQueryChip: Identifiable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let on: Bool
}

public enum HistoryQueryError: Error, Equatable {
    case schema
    case type(String)
}

extension HistoryQuery: Codable {
    private enum Key: String, CodingKey { case schema, type, value, children, first, then, within, start, end }
    private enum Node: String, Codable {
        case pathContains = "path_contains"
        case titleContains = "title_contains"
        case domain
        case dateWindow = "date_window"
        case sequence, all, any, not
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: Key.self)
        try container.encode(Self.schema, forKey: .schema)
        switch self {
        case .pathContains(let value):
            try container.encode(Node.pathContains, forKey: .type)
            try container.encode(value, forKey: .value)
        case .titleContains(let value):
            try container.encode(Node.titleContains, forKey: .type)
            try container.encode(value, forKey: .value)
        case .domain(let value):
            try container.encode(Node.domain, forKey: .type)
            try container.encode(value, forKey: .value)
        case .dateWindow(let start, let end):
            try container.encode(Node.dateWindow, forKey: .type)
            try container.encode(start, forKey: .start)
            try container.encode(end, forKey: .end)
        case .sequence(let first, let then, let within):
            try container.encode(Node.sequence, forKey: .type)
            try container.encode(first, forKey: .first)
            try container.encode(then, forKey: .then)
            try container.encode(within, forKey: .within)
        case .all(let children):
            try container.encode(Node.all, forKey: .type)
            try container.encode(children, forKey: .children)
        case .any(let children):
            try container.encode(Node.any, forKey: .type)
            try container.encode(children, forKey: .children)
        case .not(let child):
            try container.encode(Node.not, forKey: .type)
            try container.encode([child], forKey: .children)
        }
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: Key.self)
        guard try container.decode(String.self, forKey: .schema) == Self.schema else { throw HistoryQueryError.schema }
        switch try container.decode(Node.self, forKey: .type) {
        case .pathContains:
            self = .pathContains(try container.decode(String.self, forKey: .value))
        case .titleContains:
            self = .titleContains(try container.decode(String.self, forKey: .value))
        case .domain:
            self = .domain(try container.decode(String.self, forKey: .value))
        case .dateWindow:
            self = .dateWindow(start: try container.decode(Date.self, forKey: .start),
                               end: try container.decode(Date.self, forKey: .end))
        case .sequence:
            self = .sequence(first: try container.decode(HistoryQuery.self, forKey: .first),
                             then: try container.decode(HistoryQuery.self, forKey: .then),
                             within: try container.decode(TimeInterval.self, forKey: .within))
        case .all:
            self = .all(try container.decode([HistoryQuery].self, forKey: .children))
        case .any:
            self = .any(try container.decode([HistoryQuery].self, forKey: .children))
        case .not:
            let children = try container.decode([HistoryQuery].self, forKey: .children)
            guard let only = children.first, children.count == 1 else { throw HistoryQueryError.type("not") }
            self = .not(only)
        }
    }
}

@resultBuilder
public enum TrailRuleBuilder {
    public static func buildBlock(_ parts: HistoryQuery...) -> HistoryQuery {
        switch parts.count {
        case 0: return .any([])
        case 1: return parts[0]
        default: return .all(parts)
        }
    }
}

public struct TrailRule: Sendable, Equatable {
    public let name: String
    public let query: HistoryQuery

    public init(_ name: String, @TrailRuleBuilder _ content: () -> HistoryQuery) {
        self.name = name
        self.query = content()
    }
}
