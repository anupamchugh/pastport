import Foundation

/// One open browser tab, already scrubbed. The parser never launches a browser.
public struct LiveTab: Equatable, Sendable {
    public let window: Int?
    public let index: Int?
    public let title: String
    public let url: String
}

public enum LiveTabParser {
    /// Lines are either a bare URL or `window<tab>index<tab>title<tab>url`.
    /// Query strings and fragments are removed. Sensitive pages are dropped.
    public static func parse(_ text: String) -> [LiveTab] {
        text.split(whereSeparator: \.isNewline).compactMap { raw in
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { return nil }
            let fields = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            guard let urlIndex = fields.lastIndex(where: { $0.contains("://") }) else { return nil }
            let urlField = fields[urlIndex]
            var window: Int?
            var index: Int?
            let title: String
            if urlIndex >= 2, let parsedWindow = Int(fields[0]), let parsedIndex = Int(fields[1]) {
                window = parsedWindow
                index = parsedIndex
                title = fields[2..<urlIndex].joined(separator: "\t")
            } else {
                title = fields[..<urlIndex].joined(separator: " ")
            }
            let visit = Visit(time: .distantPast, title: title, url: urlField)
            guard !SensitiveTopics.matches(visit.title + " " + visit.cleanURL) else { return nil }
            let page = McpSanitizer.page(visit)
            return LiveTab(window: window, index: index, title: page.title, url: visit.cleanURL)
        }
    }
}
