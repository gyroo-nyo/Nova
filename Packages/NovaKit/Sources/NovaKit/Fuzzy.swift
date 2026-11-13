import Foundation

/// Forgiving title matching for things you say out loud: speech mangles names ("Bizar",
/// "VisionQuest"), so words are compared one by one, allowing cut-offs and small typos.
public enum Fuzzy {

    /// The highest-scoring candidate, if at least 60% of the heard words fit it (extra words in
    /// the title only break ties: "workout" still finds "WORKOUT PLAYLIST 2026"). Ties keep list order.
    public static func best<T>(_ said: String, _ candidates: [T], name: (T) -> String, prefer: (T, T) -> Bool = { _, _ in false }) -> T? {
        let need = max(1, Double(words(said).count) * 0.6)
        var top: (T, Double)?
        for c in candidates {
            let s = score(said, title: name(c))
            guard hits(said, title: name(c)) >= need else { continue }
            if let t = top, s < t.1 || (s == t.1 && !prefer(c, t.0)) { continue }
            top = (c, s)
        }
        return top?.0
    }

    /// Every candidate that fits, best first (ties keep list order).
    public static func ranked<T>(_ said: String, _ candidates: [T], name: (T) -> String) -> [T] {
        let need = max(1, Double(words(said).count) * 0.6)
        return candidates.enumerated()
            .filter { hits(said, title: name($0.element)) >= need }
            .map { ($0.element, score(said, title: name($0.element)), $0.offset) }
            .sorted { ($0.1, -$0.2) > ($1.1, -$1.2) }
            .map(\.0)
    }

    /// Each heard word that fits a title word scores 1; each title word nobody said costs 0.1.
    public static func score(_ said: String, title: String) -> Double {
        let heard = words(said), name = words(title)
        // "VisionQuest" is "vision quest" without the space.
        if !heard.isEmpty, heard.joined() == name.joined() { return Double(heard.count) }
        let missed = name.filter { n in !heard.contains { similar($0, n) } }.count
        return hits(said, title: title) - 0.1 * Double(missed)
    }

    /// How many heard words fit a title word.
    static func hits(_ said: String, title: String) -> Double {
        let heard = words(said), name = words(title)
        if !heard.isEmpty, heard.joined() == name.joined() { return Double(heard.count) }
        return Double(heard.filter { h in name.contains { similar(h, $0) } }.count)
    }

    public static func words(_ s: String) -> [String] {
        s.lowercased().folding(options: .diacriticInsensitive, locale: nil)
            .split { !$0.isLetter && !$0.isNumber }.map(String.init)
            .filter { $0.count > 1 && !["the", "an", "one", "wala", "wali", "waala", "waali"].contains($0) }
    }

    /// Same word, a plural or cut-off ("bizar" / "bizarre"), or one or two letters off.
    public static func similar(_ a: String, _ b: String) -> Bool {
        if a == b { return true }
        guard min(a.count, b.count) >= 4 else { return false }
        if a.hasPrefix(b) || b.hasPrefix(a) { return true }
        return distance(a, b) <= (max(a.count, b.count) >= 7 ? 2 : 1)
    }

    public static func distance(_ a: String, _ b: String) -> Int {
        let a = Array(a), b = Array(b)
        var row = Array(0...b.count)
        for i in 1...a.count {
            var prev = row[0]; row[0] = i
            for j in 1...b.count {
                let old = row[j]
                row[j] = min(row[j] + 1, row[j - 1] + 1, prev + (a[i - 1] == b[j - 1] ? 0 : 1))
                prev = old
            }
        }
        return row[b.count]
    }
}
