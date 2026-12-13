import Foundation
import Testing
@testable import PastportKit

struct NightJoinTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    @Test func latePagesAndSleepHoursStayOnTheNumbersGiven() {
        let morning = date(2026, 12, 14, 0)
        let now = date(2026, 12, 14, 15)
        let visits = [
            Visit(time: date(2026, 12, 13, 23, 30), title: "Guide", url: "https://a.example/x?id=SECRET"),
            Visit(time: date(2026, 12, 14, 0, 30), title: "Guide again", url: "https://a.example/y"),
            Visit(time: date(2026, 12, 14, 1, 0), title: "News", url: "https://b.example/n"),
            Visit(time: date(2026, 12, 14, 4, 0), title: "Morning", url: "https://c.example/m"),
            Visit(time: date(2026, 12, 14, 10, 0), title: "Day", url: "https://c.example/d"),
        ]
        let sleep = [
            SleepSpan(start: date(2026, 12, 13, 22), end: date(2026, 12, 14, 0), stage: .deep),
            SleepSpan(start: date(2026, 12, 14, 0), end: date(2026, 12, 14, 1), stage: .rem),
            SleepSpan(start: date(2026, 12, 14, 1), end: date(2026, 12, 14, 7), stage: .core),
            SleepSpan(start: date(2026, 12, 13, 22), end: date(2026, 12, 14, 7), stage: .awake),
        ]
        let nights = NightJoin.nights(visits: visits, sleep: sleep, daysBack: 1, now: now, calendar: calendar)
        #expect(nights.count == 1)
        let night = nights[0]
        #expect(night.day == morning)
        #expect(night.asleepHours == 9)
        #expect(night.deepAndREMHours == 3)
        #expect(night.lateVisitCount == 3)
        #expect(night.topLateHosts == ["a.example", "b.example"])
        #expect(!night.sentence.contains("SECRET"))
        #expect(night.sentence.contains("9"))
        #expect(night.sentence.contains("3"))
    }

    @Test func aSensitiveTitleIsLeftOutOfTheCount() {
        let now = date(2026, 12, 14, 15)
        let visits = [
            Visit(time: date(2026, 12, 14, 0, 10), title: "clinic notes", url: "https://notes.example/a"),
            Visit(time: date(2026, 12, 14, 0, 20), title: "Guide", url: "https://a.example/"),
        ]
        let nights = NightJoin.nights(visits: visits, sleep: [], daysBack: 1, now: now, calendar: calendar)
        #expect(nights[0].lateVisitCount == 1)
        #expect(nights[0].topLateHosts == ["a.example"])
        #expect(nights[0].asleepHours == 0)
    }

    @Test func theWindowClampsAndOlderMorningsStayZero() {
        let now = date(2026, 12, 14, 15)
        let nights = NightJoin.nights(visits: [], sleep: [], daysBack: 100, now: now, calendar: calendar)
        #expect(nights.count == 30)
        #expect(nights[0].day == date(2026, 12, 14, 0))
        #expect(nights[1].day == date(2026, 12, 13, 0))
    }

    @Test func pageLinkDropsTheQuery() {
        let link = PageLink(visit: Visit(time: date(2026, 12, 14, 1), title: "Guide", url: "https://a.example/x?id=SECRET#part"))
        #expect(link?.url == "https://a.example/x")
        #expect(link?.line == "Guide — https://a.example/x")
    }
}
