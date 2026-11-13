import Foundation
import Testing
@testable import NovaKit

@Suite("History")
struct HistoryTests {
    private func entry(_ heard: String, _ seconds: Double) -> HistoryEntry {
        HistoryEntry(heard: heard, reply: nil, outcome: "success", hearing: nil, doing: seconds)
    }

    @Test("Newest first, and it stops growing at the limit")
    func newestFirst() {
        var history = History()
        for i in 0..<(History.limit + 3) { history.add(entry("\(i)", 1)) }
        #expect(history.entries.count == History.limit)
        #expect(history.entries.first?.heard == "\(History.limit + 2)")
    }

    @Test("Saves and loads back the same; a missing file is empty")
    func roundTrip() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "nova-history-\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(History.load(from: url).entries.isEmpty)
        var history = History()
        history.add(HistoryEntry(date: Date(timeIntervalSince1970: 1_000_000), heard: "play blinding lights", reply: "Playing.", outcome: "success", hearing: 0.4, doing: 1.1))
        try history.save(to: url)
        #expect(History.load(from: url) == history)
    }

    @Test("Total is hearing plus doing")
    func total() {
        #expect(HistoryEntry(heard: "x", reply: nil, outcome: "success", hearing: 0.5, doing: 1.0).total == 1.5)
    }

    @Test("Median and slow end over the newest requests")
    func latency() {
        var history = History()
        #expect(history.latency() == nil)
        for s in [1.0, 2, 3, 4, 5, 6, 7, 8, 9, 10] { history.add(entry("x", s)) }
        let latency = try! #require(history.latency())
        #expect(latency.count == 10)
        #expect(latency.median == 6) // index round(4.5) = 5 → 6
        #expect(latency.p90 == 9)
        #expect(history.latency(last: 2)?.median == 10)
    }
}
