import Foundation

/// A daily count of MusicKit response items with a last-played date.
/// This is not listening duration or a complete play count.
public struct DailyMusicActivity: Sendable, Equatable, Identifiable {
    public var id: Date { day }
    public let day: Date
    public let itemCount: Int

    public init(day: Date, itemCount: Int) {
        self.day = day
        self.itemCount = itemCount
    }
}

public enum MusicActivitySummary {
    /// Groups returned last-played dates into a bounded, oldest-to-newest daily window.
    public static func days(
        from dates: [Date],
        daysBack: Int = 7,
        now: Date = .now,
        calendar: Calendar = .current
    ) -> [DailyMusicActivity] {
        let count = min(max(daysBack, 1), 30)
        let today = calendar.startOfDay(for: now)
        guard
            let firstDay = calendar.date(byAdding: .day, value: -(count - 1), to: today),
            let tomorrow = calendar.date(byAdding: .day, value: 1, to: today)
        else { return [] }

        var counts: [Date: Int] = [:]
        for date in dates where date >= firstDay && date <= now && date < tomorrow {
            counts[calendar.startOfDay(for: date), default: 0] += 1
        }

        return (0..<count).compactMap { offset in
            guard let day = calendar.date(byAdding: .day, value: offset, to: firstDay) else { return nil }
            return DailyMusicActivity(day: day, itemCount: counts[day, default: 0])
        }
    }
}
