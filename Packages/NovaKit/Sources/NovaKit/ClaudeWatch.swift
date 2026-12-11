import Foundation

/// Claude Code in the notch: hooks in ~/.claude/settings.json drop each event as a JSON file
/// into Nova's folder and post a Darwin notification; Nova says when Claude is done or needs you.
public enum ClaudeWatch {
    public static let notification = "dev.nova.claude"
    public static var folder: URL {
        FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Application Support/Nova/claude")
    }
    /// One file per event ($$ is the hook's pid), so two sessions can't overwrite each other.
    /// Never fails: a hook error would show up in every Claude Code turn.
    static let command = #"d="$HOME/Library/Application Support/Nova/claude"; mkdir -p "$d" && cat > "$d/$$.json" && /usr/bin/notifyutil -p dev.nova.claude; true"#
    static let events = ["UserPromptSubmit", "Stop", "Notification"]
    /// A turn shorter than this isn't worth a "done": you were probably watching it.
    public static let worthSaying: TimeInterval = 20

    // MARK: settings.json

    public static func isInstalled(_ settings: [String: Any]) -> Bool {
        let hooks = settings["hooks"] as? [String: Any] ?? [:]
        return events.allSatisfy { (hooks[$0] as? [[String: Any]] ?? []).contains(where: isOurs) }
    }

    /// The settings with Nova's hooks added after everything already there.
    public static func installing(_ settings: [String: Any]) -> [String: Any] {
        var settings = removing(settings)
        var hooks = settings["hooks"] as? [String: Any] ?? [:]
        for event in events {
            hooks[event] = (hooks[event] as? [[String: Any]] ?? []) + [["hooks": [["type": "command", "command": command, "timeout": 5]]]]
        }
        settings["hooks"] = hooks
        return settings
    }

    /// The settings without Nova's hooks; everyone else's stay exactly as they were.
    public static func removing(_ settings: [String: Any]) -> [String: Any] {
        var settings = settings
        guard var hooks = settings["hooks"] as? [String: Any] else { return settings }
        for event in events {
            guard let groups = hooks[event] as? [[String: Any]] else { continue }
            let kept = groups.filter { !isOurs($0) }
            hooks[event] = kept.isEmpty ? nil : kept
        }
        settings["hooks"] = hooks.isEmpty ? nil : hooks
        return settings
    }

    private static func isOurs(_ group: [String: Any]) -> Bool {
        (group["hooks"] as? [[String: Any]] ?? []).contains { ($0["command"] as? String)?.contains(notification) == true }
    }

    // MARK: Events

    public struct Event: Decodable, Sendable {
        public let hook_event_name: String
        public let session_id: String
        public let cwd: String?
        public let message: String?
        public let notification_type: String?
        public var project: String { cwd.map { URL(fileURLWithPath: $0).lastPathComponent } ?? "your project" }
    }

    /// What to say for an event, given when that session's turn started. Nil: stay quiet.
    public static func announcement(for event: Event, turnStarted: Date?, now: Date = .now) -> (FaceState, HUDContent)? {
        switch event.hook_event_name {
        case "Stop":
            guard let turnStarted, now.timeIntervalSince(turnStarted) >= worthSaying else { return nil }
            return (.success, HUDContent(reply: "Claude's done in \(event.project)."))
        case "Notification":
            // idle_prompt comes a minute after a "done" we already said; auth_success needs nothing.
            guard !["idle_prompt", "auth_success"].contains(event.notification_type ?? "") else { return nil }
            return (.speaking, HUDContent(reply: "Claude needs you in \(event.project).", output: event.message.map { [$0] } ?? []))
        default:
            return nil
        }
    }
}
