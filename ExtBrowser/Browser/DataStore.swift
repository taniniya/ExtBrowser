import Foundation

struct Bookmark: Codable { var title: String; var url: String; var date: Date }
struct HistoryItem: Codable { var title: String; var url: String; var date: Date }

final class DataStore {
    static let shared = DataStore()
    private(set) var bookmarks: [Bookmark] = []
    private(set) var history: [HistoryItem] = []
    private var dir: URL { FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0] }
    var downloadsDir: URL {
        let d = dir.appendingPathComponent("Downloads")
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }
    init() { load() }
    private func load() {
        if let data = try? Data(contentsOf: dir.appendingPathComponent("bookmarks.json")),
           let v = try? JSONDecoder().decode([Bookmark].self, from: data) { bookmarks = v }
        if let data = try? Data(contentsOf: dir.appendingPathComponent("history.json")),
           let v = try? JSONDecoder().decode([HistoryItem].self, from: data) { history = v }
        if bookmarks.isEmpty {
            bookmarks = [
                Bookmark(title: "Apple", url: "https://www.apple.com", date: Date()),
                Bookmark(title: "YouTube", url: "https://www.youtube.com", date: Date()),
                Bookmark(title: "Wikipedia", url: "https://ja.wikipedia.org", date: Date()),
                Bookmark(title: "GitHub", url: "https://github.com", date: Date()),
            ]
        }
    }
    private func saveBookmarks() {
        if let data = try? JSONEncoder().encode(bookmarks) { try? data.write(to: dir.appendingPathComponent("bookmarks.json")) }
    }
    private func saveHistory() {
        if let data = try? JSONEncoder().encode(Array(history.prefix(500))) { try? data.write(to: dir.appendingPathComponent("history.json")) }
    }
    func toggleBookmark(title: String, url: String) -> Bool {
        if let i = bookmarks.firstIndex(where: { $0.url == url }) { bookmarks.remove(at: i); saveBookmarks(); return false }
        bookmarks.insert(Bookmark(title: title, url: url, date: Date()), at: 0); saveBookmarks(); return true
    }
    func isBookmarked(_ url: String) -> Bool { bookmarks.contains { $0.url == url } }
    func removeBookmark(at i: Int) { guard bookmarks.indices.contains(i) else { return }; bookmarks.remove(at: i); saveBookmarks() }
    func addHistory(title: String, url: String) {
        if url.hasPrefix("about:") { return }
        history.removeAll { $0.url == url }
        history.insert(HistoryItem(title: title.isEmpty ? url : title, url: url, date: Date()), at: 0)
        saveHistory()
    }
    func removeHistory(at i: Int) { guard history.indices.contains(i) else { return }; history.remove(at: i); saveHistory() }
    func clearHistory() { history = []; saveHistory() }
    func downloads() -> [URL] {
        (try? FileManager.default.contentsOfDirectory(at: downloadsDir, includingPropertiesForKeys: [.contentModificationDateKey]))?
            .sorted { ((try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast) > ((try? $1.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast) } ?? []
    }
}

enum SearchEngine: String, CaseIterable {
    case google = "Google", duckduckgo = "DuckDuckGo", bing = "Bing", brave = "Brave"
    func searchURL(_ q: String) -> URL {
        let e = q.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? q
        switch self {
        case .google: return URL(string: "https://www.google.com/search?q=" + e)!
        case .duckduckgo: return URL(string: "https://duckduckgo.com/?q=" + e)!
        case .bing: return URL(string: "https://www.bing.com/search?q=" + e)!
        case .brave: return URL(string: "https://search.brave.com/search?q=" + e)!
        }
    }
    static var current: SearchEngine {
        get { SearchEngine(rawValue: UserDefaults.standard.string(forKey: "searchEngine") ?? "") ?? .duckduckgo }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "searchEngine") }
    }
}
