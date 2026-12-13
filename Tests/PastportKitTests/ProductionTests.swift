import Foundation
import Testing
@testable import PastportKit

@Suite struct ProductionTests {
    @Test func headlessSwitchIsExplicit() {
        #expect(HeadlessLock.requested(arguments: ["pastport", "--no-lock"], environment: [:]))
        #expect(HeadlessLock.requested(arguments: ["pastport"], environment: ["PASTPORT_NO_LOCK": "1"]))
        #expect(!HeadlessLock.requested(arguments: ["pastport"], environment: ["PASTPORT_NO_LOCK": "0"]))
        #expect(!HeadlessLock.requested(arguments: ["pastport", "--grace", "0"], environment: [:]))
    }

    @Test func chromiumMicrosecondsLandOnTheUnixInstant() {
        let unix = Date(timeIntervalSince1970: 1_577_836_800)
        let micros = (Int64(1_577_836_800) + Int64(BrowserClock.chromiumEpochOffset)) * 1_000_000
        #expect(BrowserClock.date(chromiumMicroseconds: micros) == unix)
    }

    @Test func sitesRollUpBySuffixShapeAndDropSensitivePages() {
        let visits = [
            Visit(time: .distantPast, title: "News", url: "https://news.ycombinator.com/"),
            Visit(time: .distantPast, title: "Item", url: "https://news.ycombinator.com/item?id=1"),
            Visit(time: .distantPast, title: "World", url: "https://www.bbc.co.uk/news/world"),
            Visit(time: .distantPast, title: "Clinic referral", url: "https://health.example/clinic"),
            Visit(time: .distantPast, title: "Local", url: "https://127.0.0.1/status"),
        ]
        let groups = HostClusters.group(visits)
        #expect(groups.map(\.site) == ["ycombinator.com", "127.0.0.1", "bbc.co.uk"])
        #expect(groups.first?.visits == 2)
        #expect(!groups.contains { $0.site == "health.example" })
    }

    @Test func exportDropsQueryStringsAndSensitivePages() {
        let json = PageListing.json([
            Visit(time: Date(timeIntervalSince1970: 1_577_836_800), title: "Docs", url: "https://example.com/docs?token=SECRET"),
            Visit(time: Date(timeIntervalSince1970: 1_577_836_800), title: "Clinic referral", url: "https://health.example/clinic"),
        ])
        #expect(json.contains("example.com"))
        #expect(json.contains("/docs"))
        #expect(!json.contains("SECRET"))
        #expect(!json.contains("clinic"))
        #expect(!json.contains("health.example"))
    }

    @Test func tabLinesKeepTheWindowAndDropTheQuery() {
        let text = """
        4\t2\tDocs\thttps://example.com/docs?token=SECRET
        https://news.ycombinator.com/item?id=9
        1\t1\tClinic\thttps://health.example/clinic
        """
        let tabs = LiveTabParser.parse(text)
        #expect(tabs.count == 2)
        #expect(tabs[0].window == 4)
        #expect(tabs[0].index == 2)
        #expect(tabs[0].url == "https://example.com/docs")
        #expect(tabs[1].url == "https://news.ycombinator.com/item")
        #expect(!tabs.contains { $0.url.contains("SECRET") || $0.url.contains("clinic") })
    }

    @Test func doctorNamesTheLockWithoutOpeningHistory() {
        let open = PastportDoctor.checks(.init(
            sqlite3Executable: true, historyDatabaseCount: 1, historyReadable: true, headless: false
        ))
        let headless = PastportDoctor.checks(.init(
            sqlite3Executable: false, historyDatabaseCount: 0, historyReadable: false, headless: true
        ))
        #expect(open.allSatisfy { $0.passed })
        #expect(open.contains { $0.name == "lock" && $0.detail.contains("Touch ID stays on") })
        #expect(!headless.allSatisfy { $0.passed })
        #expect(headless.contains { $0.name == "lock" && $0.detail.contains("PASTPORT_NO_LOCK") })
        let rendered = PastportDoctor.text(open)
        #expect(!rendered.localizedCaseInsensitiveContains("select"))
        #expect(!rendered.contains("http"))
    }
}
