import Foundation
import IOKit.pwr_mgt

/// What you're doing on this Mac that he joins in: playing a game (he plays one too) or watching
/// a movie or an episode (he eats popcorn and watches too), or coding/studying (he works on his laptop too).
public enum Leisure: Sendable, Equatable {
    case gaming, watching, studying

    /// Apps you code or study in, matched against the app in front.
    static let studyApps = ["code", "cursor", "xcode", "intellij", "pycharm", "android studio", "terminal", "iterm", "ghostty", "warp",
                            "powerpoint", "word", "keynote", "pages", "preview", "acrobat", "obsidian", "notion"]

    /// One "keep the display awake" hold: which process, and which kind.
    public struct Hold: Equatable, Sendable {
        public var process: String, type: String
        public init(process: String, type: String) { (self.process, self.type) = (process, type) }
    }

    /// Video players hold the display awake while a film plays, and count wherever you are. Browsers
    /// do for any video (a reel in a background tab, say), so they count only while one is in
    /// front of you. Others hold it too (Discord for a call, a game): they don't count at all.
    /// Short names must match exactly ("TV" is in many words).
    /// Stremio keeps its hold while a video sits paused or it's left in the background, so it
    /// counts only while it's in front, like a browser.
    static let frontOnlyPlayers = ["stremio"]
    static let players = ["iina", "vlc", "quicktime", "infuse", "plex", "jellyfin", "mpv"]
    static let playerExact: Set = ["tv", "mpv"]
    static let browsers = ["zen", "firefox", "chrome", "safari", "brave", "opera", "vivaldi"]
    static let browserExact: Set = ["arc", "edge"]

    /// `front` is the app in front, when known; nil counts every browser hold.
    public static func watching(_ holds: [Hold], front: String? = nil) -> Bool {
        let front = front?.lowercased()
        return holds.contains { hold in
            let name = hold.process.lowercased()
            guard hold.type.contains("DisplaySleep") else { return false }
            if let key = frontOnlyPlayers.first(where: name.contains) { return front.map { $0.contains(key) } ?? true }
            if playerExact.contains(name) || players.contains(where: name.contains) { return true }
            if name.contains("webkit") { return front.map { $0.contains("safari") || $0.contains("stremio") } ?? true }
            let key = browsers.first(where: name.contains) ?? browserExact.first(where: { $0 == name })
            guard let key else { return false }
            return front.map { $0.contains(key) } ?? true
        }
    }

    /// A game wins over a movie, and a movie over studying, if somehow more than one is going.
    public static func detect(ps: String, macGames: [String], holds: [Hold], front: String? = nil) -> Leisure? {
        if Games.playing(ps, macGames: macGames) { return .gaming }
        if watching(holds, front: front) { return .watching }
        return studying(front: front) ? .studying : nil
    }

    public static func studying(front: String?) -> Bool {
        guard let front = front?.lowercased() else { return false }
        return studyApps.contains(where: front.contains)
    }

    /// Every display-sleep hold right now, read from the system (no shell, no permission).
    public static func currentHolds() -> [Hold] {
        var raw: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsByProcess(&raw) == kIOReturnSuccess, let all = raw?.takeRetainedValue() as NSDictionary? else { return [] }
        return all.allValues.flatMap { ($0 as? [[String: Any]]) ?? [] }.compactMap { hold in
            guard let type = hold["AssertType"] as? String, type.contains("DisplaySleep"),
                  let process = hold["Process Name"] as? String else { return nil }
            return Hold(process: process, type: type)
        }
    }
}
