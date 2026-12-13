import Foundation

/// One Health sleep interval, already translated out of HealthKit. Awake and in-bed do not add hours.
public enum SleepStage: String, Sendable, Equatable, Codable {
    case awake, core, deep, rem, unspecified, inBed
}

public struct SleepSpan: Sendable, Equatable {
    public let start: Date
    public let end: Date
    public let stage: SleepStage

    public init(start: Date, end: Date, stage: SleepStage) {
        self.start = start
        self.end = end
        self.stage = stage
    }
}

/// One morning and the night that ended that morning. Hours are tenths. Hosts are sites, never full URLs.
public struct DailyNightMetric: Sendable, Equatable, Codable, Identifiable {
    public var id: Date { day }
    public let day: Date
    public let asleepHours: Double
    public let deepAndREMHours: Double
    public let lateVisitCount: Int
    public let lastLateVisit: Date?
    public let topLateHosts: [String]

    public init(day: Date, asleepHours: Double, deepAndREMHours: Double, lateVisitCount: Int, lastLateVisit: Date?, topLateHosts: [String]) {
        self.day = day
        self.asleepHours = asleepHours
        self.deepAndREMHours = deepAndREMHours
        self.lateVisitCount = lateVisitCount
        self.lastLateVisit = lastLateVisit
        self.topLateHosts = topLateHosts
    }

    /// A sentence whose every number is one of these fields.
    public var sentence: String {
        let when = day.formatted(Date.FormatStyle().month(.abbreviated).day().year())
        let sites = topLateHosts.isEmpty ? "none" : topLateHosts.joined(separator: ", ")
        return "\(when): \(asleepHours) h asleep, \(deepAndREMHours) h deep or REM, \(lateVisitCount) pages from 11 p.m. to 4 a.m. (\(sites))."
    }
}

/// A cleaned http(s) link for a page the person already opened. Query and fragment are already gone.
public struct PageLink: Sendable, Equatable {
    public let title: String
    public let url: String

    public init?(visit: Visit) {
        guard let parsed = URL(string: visit.cleanURL),
              let scheme = parsed.scheme?.lowercased(),
              scheme == "https" || scheme == "http" else { return nil }
        title = visit.title
        url = visit.cleanURL
    }

    public var line: String { title.isEmpty ? url : "\(title) — \(url)" }
}

/// Joins sleep intervals with visit times. Building this reads nothing.
public enum NightJoin {
    public static let asleepStages: Set<SleepStage> = [.core, .deep, .rem, .unspecified]
    public static let restorativeStages: Set<SleepStage> = [.deep, .rem]

    /// Newest morning first. `daysBack` is clamped to 1...30.
    /// Late pages are visits in [11 p.m., 4 a.m.) before that morning.
    /// Sleep hours are the overlap of asleep stages with [6 p.m. the evening before, noon].
    /// A title or host that matches `SensitiveTopics` is left out of the count and the host list.
    public static func nights(
        visits: [Visit],
        sleep: [SleepSpan],
        daysBack: Int,
        now: Date,
        calendar: Calendar
    ) -> [DailyNightMetric] {
        let count = min(max(daysBack, 1), 30)
        let today = calendar.startOfDay(for: now)
        return (0..<count).compactMap { offset in
            guard let day = calendar.date(byAdding: .day, value: -offset, to: today),
                  let lateStart = calendar.date(byAdding: .hour, value: -1, to: day),
                  let lateEnd = calendar.date(byAdding: .hour, value: 4, to: day),
                  let sleepStart = calendar.date(byAdding: .hour, value: -6, to: day),
                  let sleepEnd = calendar.date(byAdding: .hour, value: 12, to: day) else { return nil }
            let late = visits.filter { visit in
                visit.time >= lateStart && visit.time < lateEnd && !isSensitive(visit)
            }
            var counts: [String: Int] = [:]
            for visit in late { counts[visit.host, default: 0] += 1 }
            let hosts = counts.sorted { lhs, rhs in
                lhs.value == rhs.value ? lhs.key < rhs.key : lhs.value > rhs.value
            }.prefix(3).map(\.key)
            let asleep = hours(overlapping: sleep, from: sleepStart, to: sleepEnd, stages: asleepStages)
            let restorative = hours(overlapping: sleep, from: sleepStart, to: sleepEnd, stages: restorativeStages)
            return DailyNightMetric(
                day: day,
                asleepHours: asleep,
                deepAndREMHours: restorative,
                lateVisitCount: late.count,
                lastLateVisit: late.map(\.time).max(),
                topLateHosts: Array(hosts)
            )
        }
    }

    private static func isSensitive(_ visit: Visit) -> Bool {
        SensitiveTopics.matches(visit.title) || SensitiveTopics.matches(visit.host)
    }

    private static func hours(overlapping spans: [SleepSpan], from start: Date, to end: Date, stages: Set<SleepStage>) -> Double {
        let seconds = spans.reduce(0.0) { partial, span in
            guard stages.contains(span.stage), span.end > span.start else { return partial }
            let lower = max(span.start, start)
            let upper = min(span.end, end)
            return partial + max(0, upper.timeIntervalSince(lower))
        }
        return (seconds / 3600 * 10).rounded() / 10
    }
}
