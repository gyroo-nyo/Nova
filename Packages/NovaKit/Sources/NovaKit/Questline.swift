import Foundation

/// The link to Questline (Rook, the planner). Rook plans; Nova is his hands.
/// Both sides share files in ~/Library/Application Support/Questline: Rook writes now.json
/// (the next quest), Nova writes nova.json (gaming / watching). Times are seconds since 1970.
public enum Questline {
    public struct Now: Decodable, Equatable, Sendable {
        public var quest: String?, next: String?, line: String?
        public init(quest: String?, next: String?, line: String?) { (self.quest, self.next, self.line) = (quest, next, line) }
    }

    public static var dir: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Questline")
    }

    /// nil when Questline isn't installed or hasn't run yet.
    public static func now() -> Now? {
        (try? Data(contentsOf: dir.appendingPathComponent("now.json"))).flatMap { try? JSONDecoder().decode(Now.self, from: $0) }
    }

    /// What Nova says for "what's next?", credited to Rook.
    public static func reply(_ now: Now?) -> String {
        guard let now else { return "Rook isn't running. Open Questline first." }
        guard let quest = now.quest else { return "Rook says the list is clear. Rest." }
        return "Rook says: \(quest)." + (now.next.map { " Then \($0)." } ?? "")
    }

    /// Tells Rook what you're doing, so he stays quiet while you game and the day report is true.
    /// Only when Questline has run on this Mac (its folder exists): Nova never creates it.
    public static func writeSignal(_ leisure: Leisure?, now: Date = .now) {
        guard FileManager.default.fileExists(atPath: dir.path) else { return }
        let value: String? = switch leisure { case .gaming: "gaming"; case .watching: "watching"; case .studying, nil: nil }
        let json: [String: Any] = ["leisure": value as Any? ?? NSNull(), "at": now.timeIntervalSince1970]
        try? JSONSerialization.data(withJSONObject: json).write(to: dir.appendingPathComponent("nova.json"), options: .atomic)
    }
}
