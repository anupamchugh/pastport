import Foundation
import Testing
@testable import PastportKit

@Suite struct HistoryQueryTests {
    private static let anchor = Date(timeIntervalSince1970: 1_751_371_200)

    private func visit(_ hoursAgo: Int, _ title: String, _ url: String) -> Visit {
        Visit(time: Self.anchor.addingTimeInterval(-Double(hoursAgo) * 3600), title: title, url: url)
    }

    @Test func bookingsQueryFindsTheSameRowsAsTheDetector() {
        let visits = [
            visit(5, "Booking confirmed", "https://stay.test/booking/confirmation?id=1"),
            visit(4, "Booking confirmed", "https://stay.test/booking/confirmation?id=1"),
            visit(3, "Booking confirmed", "https://stay.test/booking/confirmation?id=1"),
            visit(2, "Boarding pass", "https://air.test/eticket"),
            visit(1, "Hacker News", "https://news.ycombinator.com"),
        ]
        let compiled = HistoryQuery.bookings.bookings(in: visits)
        let detected = Bookings.scan(from: visits)
        #expect(compiled.map(\.key) == detected.map(\.key))
        #expect(Set(compiled.map(\.kind)) == [.confirmation, .ticket])
    }

    @Test func flightThenBoardingPassWithin48HoursIsARule() {
        let rule = TrailRule("Flight then boarding pass") {
            HistoryQuery.pathContains("/itinerary")
                .then(.pathContains("/boarding-pass"), within: 48 * 3600)
        }
        let close = [
            Visit(time: Self.anchor, title: "Your trip", url: "https://air.test/itinerary"),
            Visit(time: Self.anchor.addingTimeInterval(47 * 3600), title: "Boarding pass", url: "https://air.test/boarding-pass"),
        ]
        let far = [
            Visit(time: Self.anchor, title: "Your trip", url: "https://air.test/itinerary"),
            Visit(time: Self.anchor.addingTimeInterval(49 * 3600), title: "Boarding pass", url: "https://air.test/boarding-pass"),
        ]
        #expect(Set(rule.query.bookings(in: close).map(\.kind)) == [.itinerary, .ticket])
        #expect(rule.query.bookings(in: far).isEmpty)
    }

    @Test func togglingAKindChipRerunsTheSameCompiler() {
        let visits = [
            visit(5, "Booking confirmed", "https://stay.test/booking/confirmation"),
            visit(2, "Boarding pass", "https://air.test/eticket"),
        ]
        let open = HistoryQuery.bookings
        let withoutTicket = open.togglingChip("ticket")
        #expect(open.chips().first { $0.id == "ticket" }?.on == true)
        #expect(withoutTicket.chips().first { $0.id == "ticket" }?.on == false)
        #expect(open.bookings(in: visits).count == 2)
        #expect(withoutTicket.bookings(in: visits).map(\.kind) == [.confirmation])
    }

    @Test func jsonRoundTripsAndCarriesNoSQL() throws {
        let start = Self.anchor
        let query = HistoryQuery.all([
            .domain("air.test"),
            .dateWindow(start: start, end: start.addingTimeInterval(3600)),
            .not(.pathContains("/logout")),
        ])
        let data = try query.jsonData()
        let text = String(decoding: data, as: UTF8.self)
        #expect(!text.localizedCaseInsensitiveContains("select"))
        #expect(!text.contains("sqlite"))
        #expect(try HistoryQuery.decode(data) == query)
    }
}
