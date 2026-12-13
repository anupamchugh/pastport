import Foundation

/// A history row safe to print: day, site, a short path, and a scrubbed title.
/// Query strings, fragments, and sensitive pages are absent.
public enum PageListing {
    public struct Page: Codable, Equatable, Sendable {
        public let day: String
        public let site: String
        public let path: String
        public let title: String
    }

    public static func list(_ visits: [Visit]) -> [Page] {
        visits.compactMap { visit in
            guard !SensitiveTopics.matches(visit.title + " " + visit.cleanURL) else { return nil }
            let page = McpSanitizer.page(visit)
            return Page(day: McpSanitizer.day(visit.time), site: page.site, path: page.path, title: page.title)
        }
    }

    public static func json(_ visits: [Visit]) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(list(visits)) else { return "[]" }
        return String(decoding: data, as: UTF8.self)
    }
}
