import AppKit
import ApplicationServices
import ScreenCaptureKit
import OSLog
import Vision

let deskLog = Logger(subsystem: "dev.nova.Nova", category: "desk")

/// The Mac things Nova touches outside the shell: the selection, the screen, other apps' text
/// boxes and Music. A protocol so `Assistant` can be tested without them.
@MainActor
public protocol Desk {
    /// Opens the editor's diff of a fix: the old copy Nova kept against the file it wrote.
    func showDiff(old: String, new: String) async
    /// Text selected in the front app, if any.
    func selectedText() async -> String?
    /// The front window as PNG, its app's name, and the text read off it.
    func captureFrontWindow() async -> Screenshot?
    /// Opens the app (in a new chat unless `newChat` is false), pastes the image (if any) then the
    /// text, and sends. Returns false when Nova can't type for you (no Accessibility); everything
    /// is then on the clipboard.
    func paste(into bundleID: String, image: Data?, text: String, newChat: Bool) async -> Bool
    /// The app in front: (bundle id, name).
    func frontApp() -> (id: String, name: String)?
    /// The file open in the front window (VS Code, Xcode…) and whether it has unsaved changes.
    func frontDocument() -> (url: URL, unsaved: Bool)?
    /// The same, for an app that may be behind another (you asked from the AI app's window).
    func document(in bundleID: String) -> (url: URL, unsaved: Bool)?
    /// All the text in the front editor, as it is on screen (unsaved or never-saved files too).
    func editorText(in bundleID: String) async -> String?
    /// Waits for the AI app to finish answering, then presses its Copy button: the last code
    /// block if the answer has one and `code` is true, else the whole answer.
    func copyReply(from bundleID: String, code: Bool) async -> String?
    /// Brings the app forward and pastes the text at its cursor, or over the whole file.
    func pasteText(_ text: String, into bundleID: String, replaceAll: Bool) async -> Bool
    /// Pastes at the cursor of the app in front, then puts your clipboard back. False without Accessibility.
    func insert(_ text: String) async -> Bool
    /// Plays a Music playlist by its exact name.
    func playPlaylist(_ name: String) async -> Bool
    /// Your playlists' names.
    func playlists() async -> [String]
    /// (artist, play count) for every library track you've played.
    func plays() async -> [(artist: String, count: Int)]
    /// Opens the song's album in Music.app and plays the song. False if something else is playing.
    /// Plays the song on its album page (the album carries on after it), or the whole album
    /// from track 1.
    func playSong(_ song: Music.Song, fromTop: Bool) async -> Bool
    /// "pause" or "next".
    func controlMusic(_ command: String) async
    /// The song Music is playing (or paused on), nil when it's stopped.
    func nowPlaying() async -> (title: String, artist: String, album: String)?
}

public extension Desk {
    func frontDocument() -> (url: URL, unsaved: Bool)? { nil }
    func document(in bundleID: String) -> (url: URL, unsaved: Bool)? { nil }
    func editorText(in bundleID: String) async -> String? { nil }
    func insert(_ text: String) async -> Bool { false }
}

public struct Screenshot: Sendable {
    public var png: Data, app: String, lines: [String]
    public init(png: Data, app: String, lines: [String]) { (self.png, self.app, self.lines) = (png, app, lines) }
}

@MainActor
public extension Desk {
    func showDiff(old: String, new: String) async {}
}

public struct MacDesk: Desk {
    public func showDiff(old: String, new: String) async {
        guard FileManager.default.isExecutableFile(atPath: Shell.vscode) else { return }
        _ = try? await Shell.run(Shell.vscode, ["--reuse-window", "--diff", old, new])
    }

    public init() {}

    public func selectedText() async -> String? {
        // Accessibility first; many apps (browsers, Electron) don't expose it, so then ⌘C.
        var focused: CFTypeRef?
        if AXUIElementCopyAttributeValue(AXUIElementCreateSystemWide(), kAXFocusedUIElementAttribute as CFString, &focused) == .success,
           let element = focused {
            var selected: CFTypeRef?
            // swiftlint:disable:next force_cast
            if AXUIElementCopyAttributeValue(element as! AXUIElement, kAXSelectedTextAttribute as CFString, &selected) == .success,
               let text = selected as? String, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return text
            }
        }
        guard trusted(prompt: true) else { return nil }
        let board = NSPasteboard.general
        let saved = board.string(forType: .string), count = board.changeCount
        press(0x08, command: true) // ⌘C
        try? await Task.sleep(for: .milliseconds(200))
        guard board.changeCount != count else { return nil }
        let text = board.string(forType: .string)
        board.clearContents()
        if let saved { board.setString(saved, forType: .string) }
        return text?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false ? text : nil
    }

    public func captureFrontWindow() async -> Screenshot? {
        guard CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess(),
              let front = NSWorkspace.shared.frontmostApplication,
              let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true),
              let window = content.windows.first(where: {
                  // By bundle too: an app that relaunched itself (Discord's updater) can report pid -1 (2026-12-06).
                  let owner = $0.owningApplication
                  return (owner?.processID == front.processIdentifier || (front.bundleIdentifier != nil && owner?.bundleIdentifier == front.bundleIdentifier))
                      && $0.windowLayer == 0 && $0.frame.width > 100
              }) else {
                  deskLog.error("no window to capture for \(NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "?", privacy: .public)")
                  return nil
              }
        let config = SCStreamConfiguration()
        config.width = Int(window.frame.width * 2)
        config.height = Int(window.frame.height * 2)
        guard let image = try? await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(desktopIndependentWindow: window), configuration: config),
              let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
            deskLog.error("screenshot failed (Screen Recording allowed: \(CGPreflightScreenCaptureAccess(), privacy: .public))")
            return nil
        }
        // The older VN request, fast: on macOS 27 the accurate model fails (e5rt error) and the Swift
        // RecognizeTextRequest returns no lines even in fast mode (2026-12-06). The rough read is only a hint.
        let read = VNRecognizeTextRequest()
        read.recognitionLevel = .fast
        try? VNImageRequestHandler(cgImage: image).perform([read])
        let lines = (read.results ?? []).compactMap { $0.topCandidates(1).first?.string }
        return Screenshot(png: png, app: front.localizedName ?? "this window", lines: lines)
    }

    public func paste(into bundleID: String, image: Data?, text: String, newChat: Bool) async -> Bool {
        let board = NSPasteboard.general
        func put(_ write: () -> Void) { board.clearContents(); write() }
        guard trusted(prompt: true) else {
            deskLog.error("paste: no Accessibility, left it on the clipboard (\(bundleID, privacy: .public))")
            put { board.setString(text, forType: .string) }
            _ = await bringForward(bundleID)
            return false
        }
        guard let app = await bringForward(bundleID) else { return false }
        let root = AXUIElementCreateApplication(app.processIdentifier)
        // The newest chat in the sidebar before sending: the one after it is ours.
        let topBefore = Self.newestChat(in: root)?.1
        deskLog.info("paste: into \(bundleID, privacy: .public), image: \(image != nil, privacy: .public), new chat: \(newChat, privacy: .public)")
        // The menu item, not ⌘N: in ChatGPT ⌘N opens a new window.
        if newChat, pressMenuItem(in: app, titled: ["new chat"]) {
            try? await Task.sleep(for: .seconds(1.2))
        }
        // ChatGPT's Work tab sends and stays on its home page; the Chat tab opens the conversation.
        if let chatTab = Self.toggle(in: root, labeled: "chat"), (Self.attr(chatTab, kAXValueAttribute) as? Int) != 1 {
            AXUIElementPerformAction(chatTab, kAXPressAction as CFString)
            try? await Task.sleep(for: .seconds(0.5))
        }
        if let image {
            put { board.setData(image, forType: .png) }
            press(0x09, command: true) // ⌘V
            try? await Task.sleep(for: .seconds(2)) // let the upload start before sending
        }
        put { board.setString(text, forType: .string) }
        press(0x09, command: true)
        try? await Task.sleep(for: .seconds(0.5))
        press(0x24) // ⏎ send
        // ChatGPT can send and then show an empty new chat. As soon as the chat we just started
        // shows up at the top of the sidebar, click it.
        guard newChat else { return true }
        for _ in 0..<30 {
            try? await Task.sleep(for: .milliseconds(300))
            let labels = Self.buttons(in: root).map(\.1)
            if labels.contains(where: { ["copy message", "edit message", "user attachment"].contains($0) }) { return true } // already in it
            if let newest = Self.newestChat(in: root), newest.1 != topBefore {
                deskLog.info("paste: opening the chat just sent: \(newest.1, privacy: .public)")
                AXUIElementPerformAction(newest.0, kAXPressAction as CFString)
                return true
            }
        }
        deskLog.error("paste: sent, but couldn't find the new chat in the sidebar")
        return true
    }

    /// The top chat in ChatGPT's sidebar: the first button followed by its "Pin chat" button.
    private static func newestChat(in root: AXUIElement) -> (AXUIElement, String)? {
        let all = buttons(in: root)
        return all.indices.dropLast().first { all[$0 + 1].1 == "pin chat" }.map { all[$0] }
    }

    public func frontApp() -> (id: String, name: String)? {
        guard let app = NSWorkspace.shared.frontmostApplication, let id = app.bundleIdentifier else { return nil }
        return (id, app.localizedName ?? id)
    }

    public func frontDocument() -> (url: URL, unsaved: Bool)? {
        NSWorkspace.shared.frontmostApplication?.bundleIdentifier.flatMap(document(in:))
    }

    public func document(in bundleID: String) -> (url: URL, unsaved: Bool)? {
        guard let front = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first else { return nil }
        let app = AXUIElementCreateApplication(front.processIdentifier)
        var window: CFTypeRef?, document: CFTypeRef?, title: CFTypeRef?, edited: CFTypeRef?
        // swiftlint:disable force_cast
        guard AXUIElementCopyAttributeValue(app, kAXFocusedWindowAttribute as CFString, &window) == .success, let window,
              AXUIElementCopyAttributeValue(window as! AXUIElement, kAXDocumentAttribute as CFString, &document) == .success,
              let path = document as? String, let url = URL(string: path), url.isFileURL else { return nil }
        AXUIElementCopyAttributeValue(window as! AXUIElement, kAXTitleAttribute as CFString, &title)
        AXUIElementCopyAttributeValue(window as! AXUIElement, "AXIsEdited" as CFString, &edited)
        // swiftlint:enable force_cast
        // VS Code marks unsaved files with a ● in the title; native apps say AXIsEdited.
        let unsaved = (title as? String)?.hasPrefix("●") == true || (edited as? Bool) == true
        return (url, unsaved)
    }

    public func editorText(in bundleID: String) async -> String? {
        // Select All and ⌘C go to the front app: bring the editor forward, not the AI app you asked from.
        guard trusted(prompt: true), let app = await bringForward(bundleID) else { return nil }
        let board = NSPasteboard.general
        let saved = board.string(forType: .string), count = board.changeCount
        if bundleID == "com.microsoft.VSCode" {
            press(0x12, command: true) // ⌘1: the editor, not the terminal panel
            try? await Task.sleep(for: .milliseconds(250))
        }
        // The menu's Select All, not ⌘A: editors with Vim keys eat the keypress.
        if !pressMenuItem(in: app, titled: ["select all"]) { press(0x00, command: true) }
        try? await Task.sleep(for: .milliseconds(200))
        press(0x08, command: true) // ⌘C
        try? await Task.sleep(for: .milliseconds(250))
        press(0x35) // esc: drop the selection (Vim keys: back out of visual mode)
        try? await Task.sleep(for: .milliseconds(120))
        press(0x35)
        let text = board.changeCount != count ? board.string(forType: .string) : nil
        board.clearContents()
        if let saved { board.setString(saved, forType: .string) }
        return text?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false ? text : nil
    }

    public func copyReply(from bundleID: String, code: Bool) async -> String? {
        guard trusted(prompt: true),
              let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first else { return nil }
        let root = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetAttributeValue(root, "AXManualAccessibility" as CFString, kCFBooleanTrue) // Electron apps
        // Still answering while there's a Stop button or no Copy button under your last message
        // yet. Up to two minutes.
        var buttons: [(AXUIElement, String)] = []
        var index: Int?
        for _ in 0..<240 {
            buttons = Self.buttons(in: root)
            index = AskAI.copyButton(buttons.map(\.1), code: code)
            if index != nil, !buttons.contains(where: { $0.1.hasPrefix("stop") }) { break }
            try? await Task.sleep(for: .seconds(0.5))
        }
        guard let index else {
            deskLog.error("copy reply: no copy button in \(bundleID, privacy: .public)")
            return nil
        }
        // Web apps only write to the clipboard while they're in front, and the app may have more
        // than one window: raise the one holding the answer.
        _ = await bringForward(bundleID)
        if let window = Self.attr(buttons[index].0, kAXWindowAttribute) {
            // swiftlint:disable:next force_cast
            let window = window as! AXUIElement
            AXUIElementPerformAction(window, kAXRaiseAction as CFString)
            AXUIElementSetAttributeValue(window, kAXMainAttribute as CFString, kCFBooleanTrue)
            try? await Task.sleep(for: .milliseconds(300))
        }
        func copy(_ button: AXUIElement) async -> String? {
            let board = NSPasteboard.general, count = board.changeCount
            AXUIElementPerformAction(button, kAXPressAction as CFString)
            for _ in 0..<20 where board.changeCount == count { try? await Task.sleep(for: .milliseconds(100)) }
            return board.changeCount == count ? nil : board.string(forType: .string)
        }
        guard code, buttons[index].1 == "copy code" else { return await copy(buttons[index].0) }
        // Every code block in the answer, then the best one (the fix, not the output).
        let start = (buttons.lastIndex { ["copy message", "edit message", "user attachment"].contains($0.1) } ?? -1) + 1
        var blocks: [String] = []
        for button in buttons[start...] where button.1 == "copy code" {
            if let text = await copy(button.0) { blocks.append(text) }
        }
        guard let best = AskAI.bestCode(blocks) else { return nil }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(best, forType: .string)
        return best
    }

    public func pasteText(_ text: String, into bundleID: String, replaceAll: Bool) async -> Bool {
        guard trusted(prompt: true), await bringForward(bundleID) != nil else { return false }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        if bundleID == "com.microsoft.VSCode" {
            press(0x12, command: true) // ⌘1: the editor, not the terminal panel you were looking at
            try? await Task.sleep(for: .milliseconds(300))
        }
        if replaceAll {
            // The menu's Select All, not ⌘A: editors with Vim keys (VS Code's -- INSERT --) eat the keypress.
            if let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first,
               pressMenuItem(in: app, titled: ["select all"]) {
            } else {
                press(0x00, command: true)
            }
            try? await Task.sleep(for: .milliseconds(250))
        }
        press(0x09, command: true)
        return true
    }

    public func insert(_ text: String) async -> Bool {
        guard trusted(prompt: true) else { return false }
        let board = NSPasteboard.general
        let saved = board.pasteboardItems?.map { item in item.types.compactMap { t in item.data(forType: t).map { (t, $0) } } } ?? []
        board.clearContents()
        board.setString(text, forType: .string)
        press(0x09, command: true) // ⌘V
        try? await Task.sleep(for: .milliseconds(400)) // let the app read it before the old clipboard returns
        board.clearContents()
        board.writeObjects(saved.map { pairs in
            let item = NSPasteboardItem()
            for (type, data) in pairs { item.setData(data, forType: type) }
            return item
        })
        return true
    }

    public func playlists() async -> [String] {
        (run("tell application \"Music\" to get name of every user playlist")?.coerce(toDescriptorType: typeAEList)).map { list in
            (0..<list.numberOfItems).compactMap { list.atIndex($0 + 1)?.stringValue }
        } ?? []
    }

    public func plays() async -> [(artist: String, count: Int)] {
        guard let result = run("tell application \"Music\" to get {artist, played count} of (every track of library playlist 1 whose played count > 0)"),
              let artists = result.atIndex(1), let counts = result.atIndex(2) else { return [] }
        return (0..<min(artists.numberOfItems, counts.numberOfItems)).compactMap { i in
            guard let artist = artists.atIndex(i + 1)?.stringValue, !artist.isEmpty else { return nil }
            return (artist, Int(counts.atIndex(i + 1)?.int32Value ?? 0))
        }
    }

    public func playPlaylist(_ name: String) async -> Bool {
        run("tell application \"Music\" to play playlist \"\(Self.quoted(name))\"") != nil
    }

    public func playSong(_ song: Music.Song, fromTop: Bool) async -> Bool {
        guard let music = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Music"),
              let link = Music.appLink(song.url) else { return false }
        var app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Music").first
        if app == nil { app = try? await NSWorkspace.shared.openApplication(at: music, configuration: .init()) }
        guard let app else { return false }
        let root = AXUIElementCreateApplication(app.processIdentifier)
        // No skipping: open the album page, select the song's row (or the first, to play the
        // album from the top) and press Return, like playing it from the keyboard.
        // Just launched (the playlists lookup starts it): Music ignores links until its window is up.
        for _ in 0..<20 where (Self.attr(root, kAXWindowsAttribute) as? [AXUIElement])?.isEmpty ?? true {
            try? await Task.sleep(for: .seconds(0.25))
        }
        let before = Self.albumTitle(root)
        _ = run("tell application \"Music\" to stop")
        _ = try? await NSWorkspace.shared.open([link], withApplicationAt: music, configuration: .init())
        for attempt in 0..<24 {
            try? await Task.sleep(for: .seconds(0.5))
            // Still no album page after 3s: Music dropped the link (it was busy starting), so send it again.
            if attempt == 6, Self.albumTitle(root) == before, Music.albumKey(before ?? "") != Music.albumKey(song.album) {
                deskLog.notice("music: album page didn't open, opening the link again")
                _ = try? await NSWorkspace.shared.open([link], withApplicationAt: music, configuration: .init())
            }
            // The old page lingers for a moment; wait for this album's.
            guard let title = Self.albumTitle(root), title != before || Music.albumKey(title) == Music.albumKey(song.album),
                  let table = Self.find(in: root, id: "trackTable"),
                  let rows = Self.attr(table, kAXRowsAttribute) as? [AXUIElement], !rows.isEmpty else { continue }
            let row = fromTop ? rows.first : rows.first { row in Self.texts(in: row).contains { Music.sameSong($0, song.title) } }
            guard let row else { continue } // rows can still be filling in
            AXUIElementSetAttributeValue(table, kAXSelectedRowsAttribute as CFString, [row] as CFArray)
            AXUIElementSetAttributeValue(table, kAXFocusedAttribute as CFString, kCFBooleanTrue)
            for down in [true, false] { CGEvent(keyboardEventSource: nil, virtualKey: 36, keyDown: down)?.postToPid(app.processIdentifier) }
            for _ in 0..<10 {
                try? await Task.sleep(for: .seconds(0.4))
                let now = run("tell application \"Music\" to get name of current track")?.stringValue ?? ""
                if run("tell application \"Music\" to get player state as text")?.stringValue == "playing",
                   fromTop || Music.sameSong(now, song.title) {
                    deskLog.notice("music: playing \(now, privacy: .public) from \(title, privacy: .public)")
                    return true
                }
            }
            deskLog.error("music: pressed play on \(song.title, privacy: .public) but it didn't start")
            return false
        }
        deskLog.error("music: \(song.title, privacy: .public) not found on \(Self.albumTitle(root) ?? "?", privacy: .public)")
        return false
    }

    /// The album page's title in Music, if one is showing.
    private static func albumTitle(_ root: AXUIElement) -> String? {
        find(in: root, id: "detailsScroller").flatMap { find(in: $0, id: "title") }.flatMap { attr($0, kAXValueAttribute) as? String }
    }

    /// Every bit of text in a table row (its cells, and their children).
    private static func texts(in row: AXUIElement) -> [String] {
        children(row).flatMap { [$0] + children($0) }
            .compactMap { attr($0, kAXValueAttribute) as? String }
            .map { $0.replacingOccurrences(of: "\u{FFFC}", with: "").trimmingCharacters(in: .whitespaces) }
    }

    /// The first element with this accessibility identifier, searched depth-first.
    private static func find(in element: AXUIElement, id: String, depth: Int = 0) -> AXUIElement? {
        if attr(element, kAXIdentifierAttribute) as? String == id { return element }
        guard depth < 30 else { return nil }
        for child in children(element) {
            if let hit = find(in: child, id: id, depth: depth + 1) { return hit }
        }
        return nil
    }

    public func controlMusic(_ command: String) async {
        let script = switch command {
        case "next": "next track"
        case "previous": "previous track"
        case "resume": "play"
        case "again": "set player position to 0\nplay"
        case "louder": "set sound volume to (sound volume + 20)"
        case "quieter": "set sound volume to (sound volume - 20)"
        default: "pause"
        }
        _ = run("tell application \"Music\"\n\(script)\nend tell")
    }

    public func nowPlaying() async -> (title: String, artist: String, album: String)? {
        guard run("tell application \"Music\" to get player state as text")?.stringValue != "stopped",
              let info = run("tell application \"Music\" to get {name, artist, album} of current track"),
              let title = info.atIndex(1)?.stringValue, !title.isEmpty else { return nil }
        return (title, info.atIndex(2)?.stringValue ?? "", info.atIndex(3)?.stringValue ?? "")
    }

    // MARK: Helpers

    /// Opens or activates the app and waits until it's really in front, so keys go to it.
    private func bringForward(_ bundleID: String) async -> NSRunningApplication? {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
        let app = try? await NSWorkspace.shared.openApplication(at: url, configuration: .init())
        for _ in 0..<50 where NSWorkspace.shared.frontmostApplication?.bundleIdentifier != bundleID {
            try? await Task.sleep(for: .milliseconds(100))
        }
        try? await Task.sleep(for: .seconds(0.6)) // a cold start still needs its window
        return app
    }

    private func pressMenuItem(in app: NSRunningApplication, titled titles: [String]) -> Bool {
        let root = AXUIElementCreateApplication(app.processIdentifier)
        guard let bar = Self.attr(root, kAXMenuBarAttribute) else { return false }
        // swiftlint:disable:next force_cast
        for menu in Self.children(bar as! AXUIElement) {
            for item in Self.children(menu).flatMap(Self.children) {
                let title = (Self.attr(item, kAXTitleAttribute) as? String ?? "").lowercased()
                if titles.contains(title) { return AXUIElementPerformAction(item, kAXPressAction as CFString) == .success }
            }
        }
        return false
    }

    /// Every button in the app's windows, in screen order, with its lowercased label.
    private static func buttons(in root: AXUIElement) -> [(AXUIElement, String)] {
        var found: [(AXUIElement, String)] = [], seen = 0
        func walk(_ e: AXUIElement, _ depth: Int) {
            seen += 1
            guard depth < 80, seen < 30000 else { return }
            if attr(e, kAXRoleAttribute) as? String == kAXButtonRole {
                let label = [kAXDescriptionAttribute, kAXTitleAttribute].compactMap { attr(e, $0) as? String }.first { !$0.isEmpty }
                if let label { found.append((e, label.lowercased())) }
            }
            children(e).forEach { walk($0, depth + 1) }
        }
        // swiftlint:disable:next force_cast
        ((attr(root, kAXWindowsAttribute) as? [AXUIElement]) ?? []).forEach { walk($0, 0) }
        return found
    }

    /// A toggle button (ChatGPT's Chat/Work tabs are checkboxes) by its label.
    private static func toggle(in root: AXUIElement, labeled label: String) -> AXUIElement? {
        var seen = 0
        func find(_ e: AXUIElement, _ depth: Int) -> AXUIElement? {
            seen += 1
            guard depth < 80, seen < 30000 else { return nil }
            if attr(e, kAXRoleAttribute) as? String == kAXCheckBoxRole,
               [kAXDescriptionAttribute, kAXTitleAttribute].compactMap({ attr(e, $0) as? String }).contains(where: { $0.lowercased() == label }) {
                return e
            }
            for child in children(e) { if let hit = find(child, depth + 1) { return hit } }
            return nil
        }
        return ((attr(root, kAXWindowsAttribute) as? [AXUIElement]) ?? []).lazy.compactMap { find($0, 0) }.first
    }

    private static func attr(_ e: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(e, name as CFString, &value) == .success ? value : nil
    }

    private static func children(_ e: AXUIElement) -> [AXUIElement] {
        (attr(e, kAXChildrenAttribute) as? [AXUIElement]) ?? []
    }

    private func run(_ source: String) -> NSAppleEventDescriptor? {
        var error: NSDictionary?
        let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
        return error == nil ? result : nil
    }

    /// A playlist name inside an AppleScript string literal.
    nonisolated static func quoted(_ s: String) -> String {
        s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
    }

    private func trusted(prompt: Bool) -> Bool {
        AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": prompt] as CFDictionary)
    }

    private func press(_ key: CGKeyCode, command: Bool = false) {
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: nil, virtualKey: key, keyDown: down)
            if command { event?.flags = .maskCommand }
            event?.post(tap: .cghidEventTap)
        }
    }
}
