import Foundation

/// The Reading List inside a Safari `Bookmarks.plist`. Other bookmark folders are ignored.
public enum ReadingListBookmarks {
    public static func items(in plist: Any) -> [ReadingListItem] {
        guard let root = plist as? [String: Any] else { return [] }
        var seen = Set<String>()
        return collect(root, inside: false).filter { seen.insert($0.url).inserted }
    }

    private static func collect(_ node: [String: Any], inside: Bool) -> [ReadingListItem] {
        let children = node["Children"] as? [Any] ?? []
        let here = inside || isReadingList(node)
        var items: [ReadingListItem] = []
        if here, (node["WebBookmarkType"] as? String) == "WebBookmarkTypeLeaf" {
            if let item = leaf(node) { items.append(item) }
        }
        for child in children {
            guard let child = child as? [String: Any] else { continue }
            items.append(contentsOf: collect(child, inside: here))
        }
        return items
    }

    private static func isReadingList(_ node: [String: Any]) -> Bool {
        let title = (node["Title"] as? String ?? "").lowercased()
        return title == "com.apple.readinglist"
    }

    private static func leaf(_ node: [String: Any]) -> ReadingListItem? {
        guard let address = node["URLString"] as? String else { return nil }
        let title = ((node["URIDictionary"] as? [String: Any])?["title"] as? String) ?? ""
        guard let parts = URLComponents(string: address),
              let scheme = parts.scheme?.lowercased(), scheme == "http" || scheme == "https",
              parts.host?.isEmpty == false else { return nil }
        let visit = Visit(time: .distantPast, title: title, url: address)
        guard !SensitiveTopics.matches(visit.title + " " + visit.cleanURL) else { return nil }
        let shown = title.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return ReadingListItem(title: shown.isEmpty ? visit.host : shown, url: visit.cleanURL)
    }
}
