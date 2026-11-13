import AppKit
import SQLite3

/// "I want to watch X": finds the title, works out where you left off from Stremio's own
/// watch history, and opens that movie or episode page in Stremio. You pick the stream.
public enum Stremio {
    public static let bundleID = "com.stremio.pal"
    public static var isInstalled: Bool { NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) != nil }
    /// Past this share of an episode it counts as watched, so he opens the next one.
    public static let finishedAt = 0.9

    /// One title from Stremio's library (its `library_recent` localStorage entry).
    public struct Item: Equatable, Sendable {
        public var id: String, name: String, type: String
        /// The episode last played (`tt…:season:episode`), nil if never played.
        public var videoID: String?
        public var progress: Double
        public var lastWatched: String
    }

    public struct Title: Equatable, Sendable {
        public var id: String, name: String, type: String
        public var year: Int? = nil
    }

    /// What you said, minus the "which one" hints: a year ("vision quest 1985") or old/new.
    public struct Ask: Equatable, Sendable {
        public var title: String, year: Int?, old: Bool
    }

    public static func ask(_ said: String) -> Ask {
        var year: Int?, old = false
        let kept = said.split(separator: " ").filter { word in
            let w = word.lowercased()
            if w.count == 4, let y = Int(w), (1900...2100).contains(y) { year = y; return false }
            if ["old", "older", "original", "purana", "purani", "purane"].contains(w) { old = true; return false }
            return !["new", "newer", "latest", "naya", "nayi", "naye"].contains(w)
        }
        // "matrix, bro": trailing chatter isn't part of the title.
        var title = kept.map { $0.trimmingCharacters(in: .punctuationCharacters) }
        let chatter: Set = ["bro", "bruh", "bhai", "yaar", "yar", "please", "pls", "plz", "dude", "na", "abhi", "tonight", "nova", "re"]
        while let last = title.last, chatter.contains(last.lowercased()) || last.isEmpty { title.removeLast() }
        return Ask(title: title.joined(separator: " "), year: year, old: old)
    }

    /// Where to open: the page, and what to say.
    public struct Target: Equatable, Sendable {
        public var link: String, say: String
    }

    // MARK: Library

    /// Parses `library_recent` (WebKit stores localStorage values as UTF-16LE JSON).
    public static func parseLibrary(_ data: Data) -> [Item] {
        let json = String(data: data, encoding: .utf16LittleEndian).flatMap { $0.data(using: .utf8) } ?? data
        guard let root = try? JSONSerialization.jsonObject(with: json) as? [String: Any],
              let items = root["items"] as? [String: [String: Any]] else { return [] }
        return items.values.compactMap(item)
    }

    /// One library entry, the same shape locally and from the account API.
    static func item(_ v: [String: Any]) -> Item? {
        guard let id = v["_id"] as? String, let name = v["name"] as? String, let type = v["type"] as? String,
              let state = v["state"] as? [String: Any] else { return nil }
        let duration = (state["duration"] as? Double) ?? 0
        let offset = (state["timeOffset"] as? Double) ?? 0
        return Item(id: id, name: name, type: type, videoID: state["video_id"] as? String,
                    progress: duration > 0 ? offset / duration : 0,
                    lastWatched: (state["lastWatched"] as? String) ?? "")
    }

    /// Your library from your Stremio account, so it's current whichever app or device you
    /// watched on. The newer Stremio app keeps its data where other apps can't read it, and the
    /// older app's local copy stopped updating. Uses the sign-in key Stremio saved on this Mac
    /// and sends it only to Stremio's own server; nil (use the local copy) if that fails.
    public static func accountLibrary() async -> [Item]? {
        guard let key = authKey() else { return nil }
        var request = URLRequest(url: URL(string: "https://api.strem.io/api/datastoreGet")!, timeoutInterval: 6)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: ["authKey": key, "collection": "libraryItem", "ids": [], "all": true])
        guard let (data, _) = try? await URLSession.shared.data(for: request) else { return nil }
        return parseAccountLibrary(data)
    }

    public static func parseAccountLibrary(_ data: Data) -> [Item]? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let result = root["result"] as? [[String: Any]] else { return nil }
        return result.compactMap(item)
    }

    /// The sign-in key from Stremio's saved profile on this Mac (never logged or shown).
    static func authKey() -> String? {
        for path in localStorageFiles() {
            guard let data = read(key: "profile", from: path),
                  let json = String(data: data, encoding: .utf16LittleEndian)?.data(using: .utf8),
                  let profile = try? JSONSerialization.jsonObject(with: json) as? [String: Any],
                  let key = (profile["auth"] as? [String: Any])?["key"] as? String, !key.isEmpty else { continue }
            return key
        }
        return nil
    }

    /// Every Stremio localStorage database on this Mac, merged; the newest entry per title wins.
    public static func library() -> [Item] {
        var newest: [String: Item] = [:]
        for path in localStorageFiles() {
            guard let data = read(key: "library_recent", from: path) else { continue }
            for item in parseLibrary(data) where item.lastWatched > (newest[item.id]?.lastWatched ?? "") {
                newest[item.id] = item
            }
        }
        return Array(newest.values)
    }

    static func localStorageFiles() -> [String] {
        let root = FileManager.default.homeDirectoryForCurrentUser
            .appending(path: "Library/WebKit/com.westbridge.stremio5-mac/WebsiteData/Default")
        return ((try? FileManager.default.subpathsOfDirectory(atPath: root.path())) ?? [])
            .filter { $0.hasSuffix("LocalStorage/localstorage.sqlite3") }
            .map { root.appending(path: $0).path() }
    }

    /// One localStorage value, opened read-only.
    static func read(key: String, from path: String) -> Data? {
        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        guard sqlite3_open_v2(path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else { return nil }
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        guard sqlite3_prepare_v2(db, "SELECT value FROM ItemTable WHERE key = ?", -1, &statement, nil) == SQLITE_OK else { return nil }
        sqlite3_bind_text(statement, 1, key, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
        guard sqlite3_step(statement) == SQLITE_ROW, let bytes = sqlite3_column_blob(statement, 0) else { return nil }
        return Data(bytes: bytes, count: Int(sqlite3_column_bytes(statement, 0)))
    }

    /// The library title that best fits what you said (most of your words must match).
    public static func match(_ said: String, in library: [Item]) -> Item? {
        Fuzzy.best(said, library, name: \.name)
    }

    // MARK: Cinemeta (Stremio's free catalog)

    /// The best catalog match. Speech often mangles a title ("Jojo Bizar Adventures Steel
    /// Golden"), so if the whole phrase finds nothing good, each word is searched on its own
    /// and the candidates are scored word by word.
    /// Equally good fits go to the newest, or the oldest if you said "old"; a year you said wins.
    public static func search(_ said: String) async throws -> Title? {
        let ask = ask(said)
        if let hit = pick(ask, from: await fetch(ask.title)) { return hit }
        let found = await withTaskGroup(of: [Title].self) { group in
            for word in Set(Fuzzy.words(ask.title)) where word.count >= 4 { group.addTask { await fetch(word) } }
            return await group.reduce(into: [Title]()) { $0 += $1 }
        }
        return pick(ask, from: found)
    }

    public static func pick(_ ask: Ask, from found: [Title]) -> Title? {
        let sameYear = found.filter { $0.year != nil && $0.year == ask.year }
        return Fuzzy.best(ask.title, sameYear.isEmpty ? found : sameYear, name: \.name) { a, b in
            ask.old ? (a.year ?? .max) < (b.year ?? .max) : (a.year ?? 0) > (b.year ?? 0)
        }
    }

    /// Series then movies from Cinemeta, top few of each.
    static func fetch(_ query: String) async -> [Title] {
        var found: [Title] = []
        for type in ["series", "movie"] {
            let q = query.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? query
            guard let url = URL(string: "https://v3-cinemeta.strem.io/catalog/\(type)/top/search=\(q).json"),
                  let (data, _) = try? await URLSession.shared.data(from: url) else { continue }
            let metas = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["metas"] as? [[String: Any]] ?? []
            found += metas.prefix(4).compactMap { m in
                guard let id = m["id"] as? String, id.hasPrefix("tt"), let name = m["name"] as? String else { return nil }
                return Title(id: id, name: name, type: type, year: (m["releaseInfo"] as? String).flatMap { Int($0.prefix(4)) })
            }
        }
        return found
    }

    /// Episode ids in watching order, specials (season 0) left out.
    public static func episodes(of seriesID: String) async throws -> [String] {
        let url = URL(string: "https://v3-cinemeta.strem.io/meta/series/\(seriesID).json")!
        let (data, _) = try await URLSession.shared.data(from: url)
        return episodes(inMeta: data, now: .now)
    }

    /// Episodes that are out by `now`: a weekly show lists next week's episodes already, and
    /// finishing this week's mustn't open one that isn't out yet.
    public static func episodes(inMeta data: Data, now: Date) -> [String] {
        let meta = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["meta"] as? [String: Any]
        let videos = meta?["videos"] as? [[String: Any]] ?? []
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return videos
            .compactMap { v -> (Int, Int, String)? in
                guard let id = v["id"] as? String, let s = v["season"] as? Int, let e = v["episode"] as? Int, s > 0 else { return nil }
                if let released = (v["released"] as? String).flatMap(iso.date), released > now { return nil }
                return (s, e, id)
            }
            .sorted { ($0.0, $0.1) < ($1.0, $1.1) }
            .map(\.2)
    }

    // MARK: Where to start

    /// The episode to open: the one you were on, the next if you'd finished it, else the first.
    public static func resume(_ item: Item?, episodes: [String]) -> String? {
        guard let item, let current = item.videoID, let index = episodes.firstIndex(of: current) else { return episodes.first }
        guard item.progress >= finishedAt else { return current }
        return episodes.indices.contains(index + 1) ? episodes[index + 1] : current
    }

    public static func link(type: String, id: String, video: String?) -> String {
        "stremio:///detail/\(type)/\(id)/\(video ?? id)"
    }

    /// `tt123:2:6` → "S2 E6".
    public static func episodeName(_ video: String) -> String? {
        let parts = video.split(separator: ":")
        guard parts.count == 3 else { return nil }
        return "S\(parts[1]) E\(parts[2])"
    }

    /// Library first (so a series picks up where you left off), then the catalog.
    public static func target(for said: String) async throws -> Target? {
        let said = said.replacingOccurrences(of: #"\s+(on|in|pe|par) stremio$"#, with: "", options: .regularExpression)
        let saved = match(ask(said).title, in: await accountLibrary() ?? library())
        var title = saved.map { Title(id: $0.id, name: $0.name, type: $0.type) }
        if title == nil { title = try await search(said) }
        guard let title else { return nil }
        guard title.type == "series" else {
            return Target(link: link(type: title.type, id: title.id, video: nil), say: "Opening \(title.name) in Stremio.")
        }
        let video = resume(saved, episodes: try await episodes(of: title.id))
        let episode = video.flatMap(episodeName).map { ", \($0)" } ?? ""
        return Target(link: link(type: "series", id: title.id, video: video), say: "Opening \(title.name)\(episode).")
    }
}
