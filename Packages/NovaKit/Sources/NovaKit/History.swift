import Foundation

/// One request: what he heard, what he said back, and how long it took.
public struct HistoryEntry: Codable, Equatable, Identifiable, Sendable {
    public var id = UUID()
    public var date: Date
    public var heard: String
    public var reply: String?
    /// "success", "failure", "speaking"…: the face he ended on.
    public var outcome: String
    /// End of your speech → final text. Nil for typed or ⌥Space-less test commands.
    public var hearing: Double?
    /// Final text → result on screen.
    public var doing: Double

    public init(date: Date = .now, heard: String, reply: String?, outcome: String, hearing: Double?, doing: Double) {
        self.date = date
        self.heard = heard
        self.reply = reply
        self.outcome = outcome
        self.hearing = hearing
        self.doing = doing
    }

    /// End of your speech → result on screen.
    public var total: Double { (hearing ?? 0) + doing }
}

/// The last few hundred requests, newest first, kept in one JSON file on this Mac.
public struct History: Codable, Equatable, Sendable {
    public static let limit = 500
    public private(set) var entries: [HistoryEntry] = []

    public init(entries: [HistoryEntry] = []) {
        self.entries = Array(entries.prefix(Self.limit))
    }

    public mutating func add(_ entry: HistoryEntry) {
        entries.insert(entry, at: 0)
        if entries.count > Self.limit { entries.removeLast(entries.count - Self.limit) }
    }

    public mutating func clear() { entries = [] }

    public static func load(from url: URL) -> History {
        guard let data = try? Data(contentsOf: url) else { return History() }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode(History.self, from: data)) ?? History()
    }

    public func save(to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(self).write(to: url, options: .atomic)
    }

    /// Typical and slow-end response times over the newest `last` requests.
    public func latency(last: Int = 100) -> Latency? {
        Latency(Array(entries.prefix(last)).map(\.total))
    }
}

public struct Latency: Equatable, Sendable {
    public var median: Double
    /// 9 in 10 requests were at least this quick.
    public var p90: Double
    public var count: Int

    public init?(_ seconds: [Double]) {
        guard !seconds.isEmpty else { return nil }
        let sorted = seconds.sorted()
        func at(_ q: Double) -> Double { sorted[min(sorted.count - 1, Int((Double(sorted.count - 1) * q).rounded()))] }
        median = at(0.5)
        p90 = at(0.9)
        count = sorted.count
    }
}
