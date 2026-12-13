import Foundation
import Testing
@testable import PastportKit

struct WeekGridTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }

    @Test func everyHourOfTheWeekIsPresentAndOnlyTheOpenedHourCounts() {
        let time = calendar.date(from: DateComponents(year: 2026, month: 12, day: 13, hour: 15))!
        let other = calendar.date(from: DateComponents(year: 2026, month: 12, day: 13, hour: 15, minute: 40))!
        let slots = WeekGrid.slots(from: [
            Visit(time: time, title: "Guide", url: "https://a.example/x?id=SECRET"),
            Visit(time: other, title: "Guide", url: "https://a.example/y"),
        ], calendar: calendar)
        let weekday = calendar.component(.weekday, from: time)
        #expect(slots.count == 168)
        #expect(slots.first { $0.weekday == weekday && $0.hour == 15 }?.visits == 2)
        #expect(slots.filter { $0.visits == 0 }.count == 167)
        #expect(slots.allSatisfy { !$0.weekdayName.isEmpty })
    }
}
