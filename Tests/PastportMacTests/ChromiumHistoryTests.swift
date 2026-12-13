import Foundation
import Testing
@testable import PastportMac

@Suite struct ChromiumHistoryTests {
    @Test func aCopiedHistoryFileConvertsChromiumTimeAndKeepsTheQueryOffTheCleanURL() throws {
        let directory = FileManager.default.temporaryDirectory
            .appending(path: "pastport-chromium-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let database = directory.appending(path: "History")
        let micros = (1_577_836_800 + 11_644_473_600) * 1_000_000
        let sql = """
        CREATE TABLE urls (id INTEGER PRIMARY KEY, url TEXT, title TEXT);
        CREATE TABLE visits (id INTEGER PRIMARY KEY, url INTEGER, visit_time INTEGER);
        INSERT INTO urls (id, url, title) VALUES (1, 'https://example.com/docs?q=secret', 'Docs');
        INSERT INTO visits (id, url, visit_time) VALUES (1, 1, \(micros));
        """
        _ = try runProcess("/usr/bin/sqlite3", [database.path, sql])
        let visits = try fetchChromiumVisits(database: database)
        #expect(visits.count == 1)
        #expect(visits[0].time == Date(timeIntervalSince1970: 1_577_836_800))
        #expect(visits[0].cleanURL == "https://example.com/docs")
        #expect(!visits[0].cleanURL.contains("secret"))
    }
}
