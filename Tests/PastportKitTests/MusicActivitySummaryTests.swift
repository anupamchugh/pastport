import Foundation
import Testing
@testable import PastportKit

@Suite("Recent music activity summary")
struct MusicActivitySummaryTests {
    @Test("counts returned timestamps by day and excludes dates outside the seven-day window")
    func groupsRecentDates() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(abbreviation: "UTC") ?? .current
        let now = date(2026, 12, 14, 15, calendar: calendar)
        let dates = [
            date(2026, 12, 8, 23, calendar: calendar),
            date(2026, 12, 10, 9, calendar: calendar),
            date(2026, 12, 10, 18, calendar: calendar),
            date(2026, 12, 7, 12, calendar: calendar),
            date(2026, 12, 14, 18, calendar: calendar),
            date(2026, 12, 15, 9, calendar: calendar),
        ]

        let days = MusicActivitySummary.days(from: dates, now: now, calendar: calendar)

        #expect(days.count == 7)
        #expect(days.map(\.itemCount) == [1, 0, 2, 0, 0, 0, 0])
        #expect(days.first?.day == date(2026, 12, 8, 0, calendar: calendar))
        #expect(days.last?.day == date(2026, 12, 14, 0, calendar: calendar))
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, calendar: Calendar) -> Date {
        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = day
        components.hour = hour
        return calendar.date(from: components) ?? .distantPast
    }
}
