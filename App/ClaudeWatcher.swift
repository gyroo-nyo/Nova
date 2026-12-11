import AppKit
import NovaKit

/// Shows Claude Code's "done" and "needs you" in the notch, from the hook files ClaudeWatch describes.
@MainActor
final class ClaudeWatcher {
    static let shared = ClaudeWatcher()
    private var model: HUDModel?
    /// When each session's current turn started (UserPromptSubmit), for "long enough to say done".
    private var turns: [String: Date] = [:]
    private var clearTask: Task<Void, Never>?

    func start(model: HUDModel) {
        self.model = model
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        CFNotificationCenterAddObserver(center, nil, { _, _, _, _, _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { ClaudeWatcher.shared.drain() } }
        }, ClaudeWatch.notification as CFString, nil, .deliverImmediately)
        drain() // events from while Nova was closed are stale: read them only to clear the folder
        turns = [:]
    }

    private func drain() {
        let files = (try? FileManager.default.contentsOfDirectory(at: ClaudeWatch.folder, includingPropertiesForKeys: nil)) ?? []
        let events = files.filter { $0.pathExtension == "json" }
            .sorted { $0.creationDate < $1.creationDate }
            .compactMap { url -> ClaudeWatch.Event? in
                defer { try? FileManager.default.removeItem(at: url) }
                return (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(ClaudeWatch.Event.self, from: $0) }
            }
        for event in events {
            if event.hook_event_name == "UserPromptSubmit" { turns[event.session_id] = .now; continue }
            let said = ClaudeWatch.announcement(for: event, turnStarted: turns[event.session_id])
            if event.hook_event_name == "Stop" { turns[event.session_id] = nil }
            if let said { show(said.0, said.1) }
        }
    }

    /// Only while he's idle: never over something you asked him for.
    private func show(_ state: FaceState, _ content: HUDContent) {
        guard let model, model.state == .idle || clearTask != nil else { return }
        model.show(state, content)
        clearTask?.cancel()
        clearTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(state == .success ? 4 : 8))
            guard !Task.isCancelled, let self, let model = self.model else { return }
            self.clearTask = nil
            if model.state == state { model.show(.idle) }
        }
    }

    // MARK: Settings

    static var settingsURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appending(path: ".claude/settings.json").resolvingSymlinksInPath()
    }

    static var isOn: Bool { (try? read()).map(ClaudeWatch.isInstalled) ?? false }

    /// Adds or removes Nova's hooks. Keeps a backup and refuses a settings file it can't parse.
    static func set(_ on: Bool) throws {
        let settings = try read()
        try? FileManager.default.removeItem(at: settingsURL.appendingPathExtension("nova-backup"))
        try? FileManager.default.copyItem(at: settingsURL, to: settingsURL.appendingPathExtension("nova-backup"))
        let changed = on ? ClaudeWatch.installing(settings) : ClaudeWatch.removing(settings)
        try FileManager.default.createDirectory(at: settingsURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONSerialization.data(withJSONObject: changed, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
            .write(to: settingsURL, options: .atomic)
    }

    private static func read() throws -> [String: Any] {
        guard let data = try? Data(contentsOf: settingsURL) else { return [:] } // no file yet
        guard let settings = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return settings
    }
}

private extension URL {
    var creationDate: Date { (try? resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast }
}
