import Foundation
import OSLog

let codeLog = Logger(subsystem: "dev.nova.Nova", category: "code")

/// A language model Nova can talk to. On-device Foundation Models by default; a cloud model
/// can stand in behind the same protocol later (off by default, PLAN.md).
public protocol ModelBackend: Sendable {
    /// A short reply to `text`, given the recent conversation (`You: …` / `Nova: …` lines).
    func reply(to text: String, history: [String]) async throws -> String
    /// An Apple Music search ("Artist Title") for a song that fits the vibe at this moment.
    func songSearch(for vibe: String, at moment: String) async throws -> String
    /// Text written to `instructions` (a proofread): no persona, no chat history.
    func write(_ text: String, instructions: String) async throws -> String
}

public struct NoWriter: Error {}

public extension ModelBackend {
    func songSearch(for vibe: String, at moment: String) async throws -> String { vibe }
    func write(_ text: String, instructions: String) async throws -> String { throw NoWriter() }
}

/// Routes a command to its tool and returns what the notch should show.
/// The `switch` in `handle` is the tool registry.
@MainActor
public final class Assistant {
    /// Lines of conversation the model sees (3 exchanges).
    public static let historyLimit = 6
    /// Replies longer than this go to the clipboard; the notch shows the first sentence.
    public static let notchReplyLimit = 160

    private let backend: ModelBackend
    /// Wink: shows the confirmation and returns whether you pressed ⏎.
    private let confirm: @MainActor (HUDContent) async -> Bool
    private let copy: @MainActor (String) -> Void
    private let desk: any Desk
    /// The local code model for "kya dikkat hai" and "fix this" (Ollama); nil or not running falls back.
    private let coder: (any CodeModel)?
    public private(set) var history: [String] = []
    /// The AI app Nova last sent to, and the app you were in then (where its answer goes back).
    private var lastAI: (key: String, source: (id: String, name: String)?, at: Date)?
    /// A message to the same AI within this long of the last one continues that chat, errors
    /// and screenshots included; "new chat" or a longer break starts a fresh one.
    public static let sameChatFor: TimeInterval = 30 * 60

    public init(
        backend: ModelBackend,
        confirm: @escaping @MainActor (HUDContent) async -> Bool,
        copy: @escaping @MainActor (String) -> Void,
        desk: any Desk = MacDesk(),
        coder: (any CodeModel)? = nil,
        askSite: @escaping @MainActor () async -> String? = { nil },
        showCommands: @escaping @MainActor () -> Void = {}
    ) {
        self.desk = desk
        self.coder = coder
        self.showCommands = showCommands
        self.askSite = askSite
        self.backend = backend
        self.confirm = confirm
        self.copy = copy
    }

    public func handle(_ text: String) async -> (FaceState, HUDContent) {
        switch Router.route(text) {
        case let .chat(text): return await chat(text)
        case let .port(port): return await portCheck(port)
        case let .music(vibe): return await music(vibe)
        case let .musicControl(command): return await musicControl(command)
        case let .search(query, site): return await search(query, site: site)
        case let .ask(question): return await search(question, aiMode: true)
        case .gold: return await gold()
        case let .watch(title): return await watch(title)
        case let .launch(name): return await launch(name)
        // A screenshot send waits for the answer and brings it back to the notch.
        case let .askAI(app, question, screenshot): return await askAI(app, question: question, screenshot: screenshot, answerHere: screenshot)
        case let .bringBack(code, replace): return await bringBack(code: code, replace: replace)
        case .explain: return await explain(text)
        case .fix: return await fix()
        case .proofread: return await proofread()
        case .tests: return later("Running tests", phase: 7)
        case .commit: return later("Committing", phase: 7)
        case let .quest(start):
            let now = Questline.now()
            if start, now?.quest != nil, let url = URL(string: "questline://start") {
                _ = try? await Shell.run("/usr/bin/open", [url.absoluteString])
                return (.success, HUDContent(reply: "Starting it: \(now?.quest ?? "")."))
            }
            return (.speaking, HUDContent(reply: Questline.reply(now)))
        case .help:
            showCommands()
            return (.speaking, HUDContent(reply: "Here's everything I can do."))
        case .time:
            let now = Date.now.formatted(.dateTime.hour().minute())
            let day = Date.now.formatted(.dateTime.weekday(.wide).day().month(.wide))
            return (.speaking, HUDContent(reply: "It's \(now), \(day)."))
        }
    }

    private func later(_ what: String, phase: Int) -> (FaceState, HUDContent) {
        (.speaking, HUDContent(reply: "\(what) comes in phase \(phase).", meta: "routed, not built yet"))
    }

    private func chat(_ text: String) async -> (FaceState, HUDContent) {
        let reply: String
        do {
            reply = try await backend.reply(to: text, history: history).trimmingCharacters(in: .whitespacesAndNewlines)
        } catch {
            return (.failure, HUDContent(reply: "I couldn't think of a reply.", output: [error.localizedDescription]))
        }
        history += ["You: \(text)", "Nova: \(reply)"]
        history = Array(history.suffix(Self.historyLimit))

        guard reply.count > Self.notchReplyLimit else { return (.speaking, HUDContent(reply: reply)) }
        copy(reply)
        let first = reply.prefix { !".?\n".contains($0) }
        return (.speaking, HUDContent(reply: String(first.prefix(Self.notchReplyLimit)) + ".", meta: "full answer copied", keys: [KeyHint("⌘V", "paste")]))
    }

    /// The page a search opens. `aiMode` is Google's AI Mode, which answers the question itself
    /// (free and current; the API's Google Search isn't free).
    public static func searchURL(_ query: String, site: SearchSite = .google, aiMode: Bool = false) -> String {
        let q = query.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? query
        switch site {
        case .github: return "https://github.com/search?q=\(q)&type=repositories"
        case .docs:
            let apple = ["swift", "swiftui", "appkit", "uikit", "xcode", "apple", "ios", "macos", "combine", "foundation"]
            return Fuzzy.words(query).contains(where: apple.contains)
                ? "https://developer.apple.com/search/?q=\(q)" : "https://devdocs.io/#q=\(q)"
        case .google: return "https://www.google.com/search?q=\(q)" + (aiMode ? "&udm=50" : "")
        }
    }

    private func search(_ query: String, site: SearchSite = .google, aiMode: Bool = false) async -> (FaceState, HUDContent) {
        var query = query
        if query == "this" {
            guard let selected = await desk.selectedText() else {
                return (.speaking, HUDContent(reply: "Select some text first, then say search this.", meta: "nothing selected"))
            }
            query = String(selected.trimmingCharacters(in: .whitespacesAndNewlines).prefix(300))
        }
        do {
            _ = try await Shell.run("/usr/bin/open", [Self.searchURL(query, site: site, aiMode: aiMode)]) // your default browser
            let reply = aiMode ? "Opened that in Google AI Mode." : site == .google ? "Searching for \(query)." : "Searching \(site == .github ? "GitHub" : "the docs") for \(query)."
            return (.success, HUDContent(reply: reply, meta: aiMode ? "google ai mode" : site.rawValue))
        } catch {
            return (.failure, HUDContent(reply: "Couldn't open your browser.", output: ["\(error)"]))
        }
    }

    private func music(_ text: String) async -> (FaceState, HUDContent) {
        let lists = await desk.playlists()
        lastArtist = nil // set again below if this is an artist; "play more" then follows what's playing
        if Music.wantsChart(text) {
            let chart = await Music.chart()
            for (rank, pick) in chart.enumerated().shuffled().prefix(4) {
                guard let song = try? await Music.find("\(pick.artist) \(pick.title)").first, !recentSongs.contains(Music.key(song)) else { continue }
                if let played = await play([song], why: ", #\(rank + 1) on the charts") { return played }
            }
            if chart.isEmpty { return (.failure, HUDContent(reply: "Couldn't get the charts right now.", meta: "apple music")) }
        }
        let term: String
        switch Music.request(text) {
        case let .playlist(name):
            guard let list = Fuzzy.best(name, lists, name: { $0 }) else {
                return (.failure, HUDContent(reply: "You don't have a playlist called \(name).", meta: "music"))
            }
            return await playlist(list)
        case let .song(name):
            if let list = lists.first(where: { Fuzzy.words($0) == Fuzzy.words(name) }) { return await playlist(list) }
            // "Play Gorillaz": one of their top songs, a different one each time.
            // …unless it's a song's exact name ("blinding lights" is also some band's name).
            let asSong = (try? await Music.find(name)) ?? []
            // "Hola Amigo by Krishna": that artist's song, not whoever Apple ranks first.
            // ("Stand By Me" is a song's whole name, so it isn't split.)
            if !asSong.contains(where: { Music.isWholeName(name, of: $0.title) }),
               let (title, by) = Music.titleAndArtist(name), let song = await Music.song(title, by: by),
               let played = await play([song]) { return played }
            var artist: (id: Int, name: String)?
            if Music.namesArtist(text) {
                artist = await Music.artist(named: name, loose: true)
                if artist == nil, let likely = Music.mostCommonArtist(asSong) { artist = await Music.artist(named: likely) }
            } else if Music.meansArtist(name, songs: asSong) {
                artist = await Music.artist(named: name)
            }
            if let artist {
                lastArtist = artist
                if let played = await topAlbum(of: artist, next: false) { return played }
                let top = Music.fresh(Array(await Music.topSongs(of: artist.id).prefix(10)).shuffled(), recent: recentSongs)
                if let played = await play(top, why: ", one of their top songs") { return played }
                return (.failure, HUDContent(reply: "Couldn't play \(artist.name) right now.", meta: "apple music"))
            }
            term = name
        case let .vibe(vibe):
            // A couple of your favourites to lean on (different ones each time), and what to avoid.
            let favourites = Music.favouriteArtists(await desk.plays(), top: 12).shuffled().prefix(2)
            var moment = Music.moment()
            if !favourites.isEmpty { moment += ". Lean toward music like \(favourites.joined(separator: " or ")), but pick a different great song than last time" }
            if !recentSongs.isEmpty { moment += ". Don't pick these, played recently: \(recentSongs.suffix(10).joined(separator: ", "))" }
            term = (try? await backend.songSearch(for: vibe, at: moment)) ?? vibe
        }
        let songs = Music.fresh((try? await Music.find(term)) ?? [], recent: recentSongs)
        guard let first = songs.first else {
            return (.failure, HUDContent(reply: "Couldn't find a song for that.", meta: term))
        }
        return await play(songs) ?? (.speaking, HUDContent(reply: "Opened `\(first.title)` in Music. Press play.", meta: "apple music"))
    }

    /// Songs Nova played lately, so "play something" doesn't keep landing on the same one.
    private var recentSongs: [String] = []
    /// The artist you last asked for, so "play more" plays another of theirs.
    private var lastArtist: (id: Int, name: String)?

    /// Plays the first of `songs` that starts (some album pages never do).
    private func play(_ songs: [Music.Song], why: String = "") async -> (FaceState, HUDContent)? {
        for song in songs.prefix(3) where await desk.playSong(song, fromTop: false) {
            recentSongs = Array((recentSongs + [Music.key(song)]).suffix(30))
            lastAlbum = song // its album page, for "play the album again"
            return (.success, HUDContent(reply: "Playing `\(song.title)` by \(song.artist)\(why).", meta: "apple music"))
        }
        return nil
    }

    /// Which of an artist's ranked albums played last (artist id → rank), for "play more".
    private var albumRank: [Int: Int] = [:]
    /// The album Nova last started, for "play the album again".
    private var lastAlbum: Music.Song?

    /// "Play some Kendrick": their best album from track 1. `next`: the one after the last
    /// one played ("play more"), back to the best after the last, never the album already on.
    private func topAlbum(of artist: (id: Int, name: String), next: Bool, notAlbum: String? = nil) async -> (FaceState, HUDContent)? {
        var albums = await Music.bestAlbums(of: artist.id)
        if albums.isEmpty { albums = Music.topAlbums(await Music.topSongs(of: artist.id), by: artist.name) }
        guard !albums.isEmpty else { return nil }
        let start = next ? ((albumRank[artist.id] ?? -1) + 1) % albums.count : 0
        let order = (0..<albums.count).map { (start + $0) % albums.count }
            .filter { notAlbum.map(Music.albumKey) != Music.albumKey(albums[$0].album) }
        for rank in order.prefix(2) {
            var album = albums[rank]
            album.artist = artist.name
            guard await desk.playSong(album, fromTop: true) else { continue }
            albumRank[artist.id] = rank
            lastAlbum = album
            let which = rank == 0 ? "their best album" : "#\(rank + 1) of their best"
            return (.success, HUDContent(reply: "Playing `\(album.album)` by \(artist.name) from the top, \(which).", meta: "apple music"))
        }
        return nil
    }

    private func musicControl(_ command: String) async -> (FaceState, HUDContent) {
        let playing = await desk.nowPlaying()
        switch command {
        case "more":
            // More of the artist you asked for, or of whoever is playing now.
            var artist = lastArtist
            if let playing, artist.map({ !playing.artist.lowercased().hasPrefix($0.name.lowercased()) }) ?? true {
                artist = await Music.artist(named: Music.leadArtist(playing.artist))
            }
            guard let artist else { return await music("play something") }
            lastArtist = artist
            if let played = await topAlbum(of: artist, next: true, notAlbum: playing?.album) { return played }
            let top = Music.fresh(Array(await Music.topSongs(of: artist.id).prefix(15)).shuffled(), recent: recentSongs)
            return await play(top, why: ", more \(artist.name)") ?? (.failure, HUDContent(reply: "Couldn't find more \(artist.name) right now.", meta: "apple music"))
        case "albumAgain":
            guard let playing else { return (.speaking, HUDContent(reply: "Nothing's playing, so no album to restart.", meta: "music")) }
            var album = lastAlbum.flatMap { Music.albumKey($0.album) == Music.albumKey(playing.album) ? $0 : nil }
            if album == nil {
                album = ((try? await Music.find("\(Music.leadArtist(playing.artist)) \(playing.album)")) ?? [])
                    .first { Music.albumKey($0.album) == Music.albumKey(playing.album) }
            }
            guard let album, await desk.playSong(album, fromTop: true) else {
                return (.failure, HUDContent(reply: "Couldn't find `\(playing.album)` to restart it.", meta: "apple music"))
            }
            lastAlbum = album
            return (.success, HUDContent(reply: "`\(playing.album)` again, from the top.", meta: "apple music"))
        case "nowPlaying":
            guard let playing else { return (.speaking, HUDContent(reply: "Nothing's playing right now.", meta: "music")) }
            return (.speaking, HUDContent(reply: "That's `\(playing.title)` by \(playing.artist), from \(playing.album).", meta: "music"))
        default:
            if playing == nil, command != "resume" {
                return (.speaking, HUDContent(reply: "Nothing's playing right now.", meta: "music"))
            }
            await desk.controlMusic(command)
            let replies = ["pause": "Paused.", "resume": "Playing.", "next": "Next song.", "previous": "Previous song.",
                           "again": "From the start of `\(playing?.title ?? "the song")`.", "louder": "Louder.", "quieter": "Quieter."]
            return (.success, HUDContent(reply: replies[command] ?? "Done.", meta: "music"))
        }
    }

    private func playlist(_ name: String) async -> (FaceState, HUDContent) {
        await desk.playPlaylist(name)
            ? (.success, HUDContent(reply: "Playing your `\(name)` playlist.", meta: "music"))
            : (.failure, HUDContent(reply: "Couldn't play \(name).", meta: "music"))
    }

    /// Wink before a screenshot leaves the Mac: it can show secrets.
    private func askAI(_ key: String, question spoken: String, screenshot: Bool, answerHere: Bool = false) async -> (FaceState, HUDContent) {
        let key = key == "last" ? lastAI?.key ?? "" : key
        guard let app = AskAI.apps[key] else {
            return (.speaking, HUDContent(reply: "Tell who? Say tell Claude, ChatGPT or Gemini first."))
        }
        let question = AskAI.question(from: spoken)
        let aiApps = Set(AskAI.apps.values.map(\.bundleID))
        let front = desk.frontApp()
        let source = front.flatMap { aiApps.contains($0.id) ? nil : $0 } ?? lastAI?.source
        let sameChat = !AskAI.wantsNewChat(spoken) && lastAI?.key == key && Date.now.timeIntervalSince(lastAI!.at) < Self.sameChatFor
        var image: Data?, prompt = question
        if screenshot {
            guard let shot = await desk.captureFrontWindow() else {
                return (.failure, HUDContent(reply: "I couldn't take a screenshot.", meta: "needs Screen Recording for Nova"))
            }
            let send = await confirm(HUDContent(reply: "Send a screenshot of \(shot.app) to \(app.name)?", keys: [KeyHint("⏎", "send"), KeyHint("esc", "cancel")]))
            guard send else { return (.speaking, HUDContent(reply: "Okay, not sending it.")) }
            image = shot.png
            prompt = AskAI.prompt(question: question, screen: shot.lines, followUp: sameChat)
        } else if question.isEmpty {
            return (.speaking, HUDContent(reply: "What should I ask \(app.name)?"))
        }
        guard await desk.paste(into: app.bundleID, image: image, text: prompt, newChat: !sameChat) else {
            return (.speaking, HUDContent(reply: "Copied for \(app.name). Paste it there.", meta: "needs Accessibility to paste", keys: [KeyHint("⌘V", "paste")]))
        }
        lastAI = (key, source, .now)
        // The local model merges the answer only when you say "paste it", not on every answer.
        if answerHere, let answer = await desk.copyReply(from: app.bundleID, code: false) {
            // The Copy button already put the whole answer on the clipboard.
            let first = answer.split(separator: "\n").first { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.map(String.init) ?? answer
            let short = first.count > Self.notchReplyLimit ? String(first.prefix(Self.notchReplyLimit)) + "…" : first
            return (.speaking, HUDContent(reply: short, meta: "\(app.name) · full answer copied", keys: [KeyHint("⌘V", "paste")]))
        }
        return (.success, HUDContent(reply: sameChat ? "Told \(app.name)." : "Sent to \(app.name).", meta: image == nil ? "question" : "screenshot"))
    }

    // MARK: Code help (local model)

    /// Editors whose whole text Nova may read (Select All, copy) when the file isn't saved.
    static let editors: Set = ["com.microsoft.VSCode", "com.apple.dt.Xcode", "com.todesktop.230313mzl4w4u92", "dev.zed.Zed"]

    /// Selection, then the file open in the front window, then the text on screen. All local:
    /// the screenshot is only read here (OCR), so it doesn't need a wink.
    private func codeContext() async -> CodeHelp.Context {
        let front = desk.frontApp()
        var selection = await desk.selectedText()
        // VS Code copies the whole current line when nothing is selected: that's not a selection.
        if front?.id == "com.microsoft.VSCode", let s = selection, s.hasSuffix("\n"), s.dropLast().contains("\n") == false { selection = nil }
        let doc = desk.frontDocument()
        var file = doc.flatMap { d in (try? String(contentsOf: d.url, encoding: .utf8)).map { CodeHelp.File(path: d.url.path, text: $0) } }
        // Unsaved changes, or a file never saved ("Untitled-1"): read what's on screen instead.
        if selection == nil, file == nil || doc?.unsaved == true, let front, Self.editors.contains(front.id),
           let text = await desk.editorText(in: front.id) {
            file = CodeHelp.File(path: doc?.url.path ?? "", text: text, inEditor: true)
        }
        let shot = await desk.captureFrontWindow()
        return CodeHelp.Context(app: front?.name ?? shot?.app ?? "this app", selection: selection, file: file, screen: shot?.lines ?? [])
    }

    /// "Kya dikkat hai?": the local model reads what you're looking at and says what's wrong in a
    /// line; the whole answer goes to the clipboard. Without Ollama, your AI app answers instead.
    private func explain(_ text: String) async -> (FaceState, HUDContent) {
        guard let coder, await coder.ensureRunning() else {
            return await askAI(lastAI?.key ?? "chatgpt", question: text, screenshot: true, answerHere: true)
        }
        let context = await codeContext()
        guard !context.isEmpty else { return (.speaking, HUDContent(reply: "I can't see any code or error. Select it, or open the file.")) }
        guard let answer = try? await coder.complete(CodeHelp.explainPrompt(context), system: CodeHelp.explainSystem),
              !answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return (.failure, HUDContent(reply: "The local model didn't answer.", meta: "is Ollama running?"))
        }
        copy(answer.trimmingCharacters(in: .whitespacesAndNewlines))
        let line = CodeHelp.headline(answer)
        let short = line.count > Self.notchReplyLimit ? String(line.prefix(Self.notchReplyLimit)) + "…" : line
        return (.speaking, HUDContent(reply: short, meta: "local model · full answer copied", keys: [KeyHint("⌘V", "paste")]))
    }

    /// "Fix this": the local model fixes the selection or the open file. It always shows the
    /// change and waits for ⏎ (wink); it's typed into your editor, so ⌘Z undoes it.
    private func fix() async -> (FaceState, HUDContent) {
        guard let coder, await coder.ensureRunning() else {
            return (.speaking, HUDContent(reply: "Fixing code needs the local model.", output: ["brew install ollama", "ollama pull \(Ollama.defaultModel)"], meta: "then say fix this again"))
        }
        let front = desk.frontApp()
        let context = await codeContext()
        guard let target = front, context.selection != nil || context.file != nil else {
            return (.speaking, HUDContent(reply: "I can't see the code to fix. Select it, or open the file in your editor."))
        }
        let selection = context.selection != nil
        if !selection, context.file?.inEditor == false, desk.frontDocument()?.unsaved == true {
            return (.speaking, HUDContent(reply: "Save the file first, so I fix what's on screen.", keys: [KeyHint("⌘S", "save")]))
        }
        guard let answer = try? await coder.complete(CodeHelp.fixPrompt(context), system: selection ? CodeHelp.fixSelectionSystem : CodeHelp.fixSystem) else {
            return (.failure, HUDContent(reply: "The local model didn't answer.", meta: "is Ollama running?"))
        }
        codeLog.notice("fix answer: \(answer, privacy: .public)")
        let why = CodeHelp.why(in: answer)
        let fixed: String, preview: [String], whole: Bool
        if selection {
            if let fine = CodeHelp.nothingToFix(in: answer, changed: CodeHelp.codeBlock(in: answer).map { $0 != context.selection } ?? false) {
                return (.speaking, HUDContent(reply: "Looks right already. \(fine)", meta: "the error on screen may be old"))
            }
            guard let code = CodeHelp.codeBlock(in: answer), code != context.selection else {
                return (.failure, HUDContent(reply: "I couldn't find a fix for that.", meta: "local model"))
            }
            (fixed, preview, whole) = (code, code.components(separatedBy: "\n"), false)
        } else {
            let original = context.file?.text ?? ""
            let edits = CodeHelp.edits(in: answer)
            // Edit blocks, else (small files: the model often ignores the format) the whole fixed file.
            let result = CodeHelp.apply(edits, to: original) ?? CodeHelp.wholeFile(in: answer, replacing: original)
            if let fine = CodeHelp.nothingToFix(in: answer, changed: result != nil) {
                return (.speaking, HUDContent(reply: "Looks right already. \(fine)", meta: "the error on screen may be old"))
            }
            guard let result else {
                return (.failure, HUDContent(reply: "I couldn't find a fix I could apply.", meta: "local model"))
            }
            (fixed, preview, whole) = (result, CodeHelp.diff(from: original, to: result), true)
        }
        let where_ = context.file.map { $0.name } ?? target.name
        let apply = await confirm(HUDContent(reply: why.map { "Fix \(where_)? \($0)" } ?? "Apply this fix to \(where_)?", output: preview,
                                             meta: whole && context.file?.inEditor == false ? "saves the file" : "⌘Z undoes it", keys: [KeyHint("⏎", "apply"), KeyHint("esc", "cancel")]))
        guard apply else { return (.speaking, HUDContent(reply: "Okay, left it as it was.")) }
        if whole, let file = context.file { return await save(fixed, to: file, in: target) }
        guard await desk.pasteText(fixed, into: target.id, replaceAll: whole) else {
            copy(fixed)
            return (.failure, HUDContent(reply: "Couldn't type it into \(target.name). The fix is on your clipboard.", keys: [KeyHint("⌘V", "paste")]))
        }
        return (.success, HUDContent(reply: "Fixed it in \(target.name).", meta: "⌘Z undoes it"))
    }

    // MARK: Writing (Apple's on-device model)

    static let proofreadInstructions = """
        Correct the spelling, grammar and punctuation of the user's text. Keep their words, tone, language (Hinglish stays \
        Hinglish) and formatting: line breaks, lists, Markdown, code. Don't rephrase anything that is already correct. \
        Return only the corrected text.
        """

    /// "Proofread this": the selection, corrected where it is. ⌘Z undoes it.
    private func proofread() async -> (FaceState, HUDContent) {
        guard let front = desk.frontApp(), let text = await desk.selectedText() else {
            return (.speaking, HUDContent(reply: "Select the text first, then say proofread this."))
        }
        guard text.count <= 4000 else { return (.speaking, HUDContent(reply: "That's too long for me. Try a paragraph or two.")) }
        let fixed: String
        do {
            fixed = try await backend.write(text, instructions: Self.proofreadInstructions) // Apple's model proofreads better than qwen3 (tested 2026-12-06)
        } catch {
            return Self.writerFailed(error)
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !fixed.isEmpty, fixed != trimmed else { return (.success, HUDContent(reply: "Looks clean already.")) }
        // Keep the selection's own outer whitespace, so a selected line keeps its newline.
        let lead = text.prefix { $0.isWhitespace }, tail = String(text.reversed().prefix { $0.isWhitespace }.reversed())
        return await insert(lead + fixed + tail, in: front, over: text, done: "Proofread it.")
    }

    /// Pastes `text` in the app you were in, only if you're still there and (for a selection) it hasn't changed.
    private func insert(_ text: String, in app: (id: String, name: String), over selection: String?, done: String) async -> (FaceState, HUDContent) {
        let moved = desk.frontApp()?.id != app.id
        let changed = selection != nil && !moved ? await desk.selectedText() != selection : false
        guard !moved, !changed, await desk.insert(text) else {
            copy(text)
            return (.speaking, HUDContent(reply: "You moved on, so it's on your clipboard instead.", keys: [KeyHint("⌘V", "paste")]))
        }
        return (.success, HUDContent(reply: done, meta: "⌘Z undoes it"))
    }

    /// Replies: the local Ollama model when it's running (it's far better at chat and Hinglish); Apple's model otherwise.
    private func write(_ text: String, instructions: String) async throws -> String {
        if let coder, await coder.isReady(), let out = try? await coder.complete(text, system: instructions) {
            let clean = Self.cleanWritten(out)
            if !clean.isEmpty { return clean }
        }
        return try await backend.write(text, instructions: instructions)
    }

    /// A chat model's answer as text to insert: no leftover <think> block, no wrapping quotes.
    nonisolated static func cleanWritten(_ text: String) -> String {
        var t = text
        if let end = t.range(of: "</think>") { t = String(t[end.upperBound...]) }
        t = t.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.hasPrefix("Reply:") { t = t.dropFirst(6).trimmingCharacters(in: .whitespaces) }
        if t.count > 1, let f = t.first, let l = t.last, (f == "\"" && l == "\"") || (f == "“" && l == "”") { t = String(t.dropFirst().dropLast()) }
        return t
    }

    private static func writerFailed(_ error: Error) -> (FaceState, HUDContent) {
        (.failure, HUDContent(reply: "My writing brain isn't available.", output: [error.localizedDescription], meta: "needs Apple Intelligence on"))
    }

    /// Copies the AI's latest answer and, after a wink with a preview, pastes it where you were.
    private func bringBack(code: Bool, replace: Bool) async -> (FaceState, HUDContent) {
        guard let last = lastAI, let app = AskAI.apps[last.key] else {
            return (.speaking, HUDContent(reply: "Ask Claude, ChatGPT or Gemini something first."))
        }
        // Where you are now (before Nova switches to the AI app to copy), else where you asked from.
        let aiApps = Set(AskAI.apps.values.map(\.bundleID))
        let target = desk.frontApp().flatMap { aiApps.contains($0.id) ? nil : $0 } ?? last.source
        let doc = target.flatMap { desk.document(in: $0.id) } // the editor's file even when the AI app is in front
        guard let answer = await desk.copyReply(from: app.bundleID, code: code)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !answer.isEmpty else {
            return (.failure, HUDContent(reply: "Couldn't copy \(app.name)'s answer.", meta: "no copy button found"))
        }
        guard let target else {
            return (.success, HUDContent(reply: "Copied \(app.name)'s answer.", keys: [KeyHint("⌘V", "paste")]))
        }
        guard !AskAI.terminals.contains(target.id) else {
            return (.speaking, HUDContent(reply: "That's a terminal, so I won't paste code there. It's on your clipboard.", keys: [KeyHint("⌘V", "paste")]))
        }
        // A function or a line out of your file: swapped in for the old one, not dropped at the cursor.
        if code, !replace, !AskAI.looksLikeWholeFile(answer), Self.editors.contains(target.id) || doc != nil,
           let file = await editorFile(doc, in: target.id) {
            // The local model reads the whole answer: which blocks are the fix, which are the old code
            // or an optional rewrite (2026-12-05: Claude's longest block was the optional one).
            if let coder, await coder.ensureRunning(), let full = await desk.copyReply(from: app.bundleID, code: false),
               let reply = try? await coder.complete(CodeHelp.mergePrompt(file: file, answer: full), system: CodeHelp.mergeSystem),
               let result = await offerMerge(reply, file: file, from: app.name, into: target) {
                return result
            }
            guard let merged = CodeHelp.replaceBlock(answer, in: file.text) else {
                // It's in the file more than once (or Nova can't see where it ends): pasting would only add a copy.
                guard !CodeHelp.isAlreadyIn(answer, file: file.text) else {
                    return (.speaking, HUDContent(reply: "That code is in \(file.name) more than once, so I can't tell which to swap. It's on your clipboard.",
                                                  keys: [KeyHint("⌘V", "paste")]))
                }
                return await pasteAtCursor(answer, from: app.name, into: target)
            }
            guard merged != file.text else { return (.speaking, HUDContent(reply: "\(file.name) already has that.")) }
            let swap = await confirm(HUDContent(reply: "Swap \(app.name)'s fix into \(file.name)?", output: CodeHelp.diff(from: file.text, to: merged),
                                                meta: file.inEditor ? "⌘Z undoes it" : "saves the file", keys: [KeyHint("⏎", "swap"), KeyHint("esc", "keep it copied")]))
            guard swap else { return (.speaking, HUDContent(reply: "It's on your clipboard.", keys: [KeyHint("⌘V", "paste")])) }
            return await save(merged, to: file, in: target)
        }
        return await pasteAtCursor(answer, from: app.name, into: target, whole: replace || (code && AskAI.looksLikeWholeFile(answer)))
    }

    /// The local model's edits applied to the file, shown, and saved after ⏎. Nil when they don't apply.
    private func offerMerge(_ reply: String, file: CodeHelp.File, from name: String, into target: (id: String, name: String)) async -> (FaceState, HUDContent)? {
        codeLog.notice("merge answer: \(reply, privacy: .public)")
        let edits = CodeHelp.edits(in: reply)
        let merged = (edits.isEmpty ? nil : CodeHelp.apply(edits, to: file.text))
            ?? CodeHelp.wholeFile(in: reply, replacing: file.text) ?? CodeHelp.applyBlocks(reply, to: file.text)
        if merged == nil, let fine = CodeHelp.nothingToFix(in: reply, changed: true) { // only its "No fix:" line, not edits that missed
            return (.speaking, HUDContent(reply: "\(name)'s answer doesn't change \(file.name). \(fine)", keys: [KeyHint("⌘V", "paste")]))
        }
        guard let merged, merged != file.text else { return nil }
        let why = CodeHelp.why(in: reply).map { " \($0)" } ?? ""
        let swap = await confirm(HUDContent(reply: "Apply \(name)'s fix to \(file.name)?\(why)", output: CodeHelp.diff(from: file.text, to: merged),
                                            meta: file.inEditor ? "⌘Z undoes it" : "saves the file", keys: [KeyHint("⏎", "apply"), KeyHint("esc", "keep it copied")]))
        guard swap else { return (.speaking, HUDContent(reply: "It's on your clipboard.", keys: [KeyHint("⌘V", "paste")])) }
        return await save(merged, to: file, in: target)
    }

    /// New code at the cursor, or over the whole file, after a wink with a preview.
    private func pasteAtCursor(_ answer: String, from name: String, into target: (id: String, name: String), whole: Bool = false) async -> (FaceState, HUDContent) {
        let preview = answer.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        let ask = whole ? "Replace the whole file in \(target.name) with \(name)'s code?" : "Paste \(name)'s answer into \(target.name)?"
        let paste = await confirm(HUDContent(reply: ask, output: preview, meta: whole ? "⌘Z undoes it" : nil,
                                             keys: [KeyHint("⏎", whole ? "replace" : "paste"), KeyHint("esc", "keep it copied")]))
        guard paste else { return (.speaking, HUDContent(reply: "It's on your clipboard.", keys: [KeyHint("⌘V", "paste")])) }
        guard await desk.pasteText(answer, into: target.id, replaceAll: whole) else {
            return (.failure, HUDContent(reply: "Couldn't paste into \(target.name). It's on your clipboard.", keys: [KeyHint("⌘V", "paste")]))
        }
        return (.success, HUDContent(reply: whole ? "Replaced the file in \(target.name)." : "Pasted into \(target.name).",
                                     meta: "\(preview.count) lines from \(name)" + (whole ? " · ⌘Z undoes it" : "")))
    }

    /// The editor's open file: from disk when saved, else read out of the editor.
    private func editorFile(_ doc: (url: URL, unsaved: Bool)?, in id: String) async -> CodeHelp.File? {
        if let doc, !doc.unsaved, let text = try? String(contentsOf: doc.url, encoding: .utf8) { return CodeHelp.File(path: doc.url.path, text: text) }
        guard Self.editors.contains(id), let text = await desk.editorText(in: id) else { return nil }
        return CodeHelp.File(path: doc?.url.path ?? "", text: text, inEditor: true)
    }

    /// Puts a whole fixed file in place. Saved files are written to disk (your editor reloads it, so it
    /// lands in that file even with split panes), the old version kept and VS Code showing the diff;
    /// unsaved ones are typed over in the editor.
    private func save(_ fixed: String, to file: CodeHelp.File, in target: (id: String, name: String)) async -> (FaceState, HUDContent) {
        guard !file.inEditor else {
            guard await desk.pasteText(fixed, into: target.id, replaceAll: true) else {
                copy(fixed)
                return (.failure, HUDContent(reply: "Couldn't type it into \(target.name). The fix is on your clipboard.", keys: [KeyHint("⌘V", "paste")]))
            }
            return (.success, HUDContent(reply: "Fixed \(file.name).", meta: "⌘Z undoes it"))
        }
        guard let backup = CodeHelp.backup(file), (try? fixed.write(toFile: file.path, atomically: true, encoding: .utf8)) != nil else {
            copy(fixed)
            return (.failure, HUDContent(reply: "Couldn't save \(file.name). The fixed file is on your clipboard.", keys: [KeyHint("⌘V", "paste")]))
        }
        if target.id == "com.microsoft.VSCode" { await desk.showDiff(old: NSString(string: backup).expandingTildeInPath, new: file.path) }
        return (.success, HUDContent(reply: "Fixed \(file.name).", meta: "old version: \(backup)"))
    }

    /// Opens the "What can I say?" window.
    private let showCommands: @MainActor () -> Void

    /// Asks which site to watch on, when there's no Stremio (the app shows a text box).
    private let askSite: @MainActor () async -> String?

    private func watch(_ title: String) async -> (FaceState, HUDContent) {
        // A movie site you set wins over Stremio, unless you say "…on Stremio".
        let onStremio = title.range(of: #"\s(on|in) stremio$"#, options: [.regularExpression, .caseInsensitive]) != nil
        guard Stremio.isInstalled, Watch.site == nil || onStremio else { return await watchOnSite(title) }
        do {
            guard let target = try await Stremio.target(for: title) else {
                return (.failure, HUDContent(reply: "Couldn't find \(title) on Stremio."))
            }
            _ = try await Shell.run("/usr/bin/open", ["-b", Stremio.bundleID, target.link])
            return (.success, HUDContent(reply: target.say, meta: "stremio"))
        } catch let error as URLError where [.notConnectedToInternet, .networkConnectionLost, .timedOut, .cannotFindHost].contains(error.code) {
            return (.failure, HUDContent(reply: "No internet, so I can't look up \(title). Try again in a bit."))
        } catch {
            return (.failure, HUDContent(reply: "Couldn't open Stremio.", output: [error.localizedDescription]))
        }
    }

    private func launch(_ name: String) async -> (FaceState, HUDContent) {
        guard let app = Games.match(name, in: Games.installed()) else {
            if Games.bottlesMissing() {
                return (.failure, HUDContent(reply: "I couldn't find \(name). Is your games drive plugged in?", meta: "CrossOver bottles are on it"))
            }
            return (.failure, HUDContent(reply: "I couldn't find \(name) on this Mac.", meta: "games and apps"))
        }
        return await open(app)
    }

    private func open(_ app: Games.App) async -> (FaceState, HUDContent) {
        do {
            if app.url.pathExtension.lowercased() == "lnk", let args = Games.wineStart(app.url) {
                _ = try await Shell.run(Games.wine, args)
            } else {
                _ = try await Shell.run("/usr/bin/open", ["-a", app.url.path])
            }
            return (.success, HUDContent(reply: "Opening \(app.title).", meta: app.source))
        } catch {
            return (.failure, HUDContent(reply: "Couldn't open \(app.title).", output: ["\(error)"]))
        }
    }

    /// No Stremio: the title's page on your site, which Nova asks for the first time.
    private func watchOnSite(_ title: String) async -> (FaceState, HUDContent) {
        var site = Watch.site
        if site == nil {
            guard let typed = await askSite() else {
                return (.speaking, HUDContent(reply: "No site yet. Pick one under `Movie site…` in my menu.", meta: "watch"))
            }
            guard let link = Watch.site(from: typed) else {
                return (.failure, HUDContent(reply: "That doesn't look like a link. Try again, or use `Movie site…` in my menu.", meta: "watch"))
            }
            UserDefaults.standard.set(link, forKey: Watch.key)
            site = link
        }
        guard let site else { return (.failure, HUDContent(reply: "No site set.", meta: "watch")) }
        // The catalog fixes misspelled names ("jujutsu kaisan" → "Jujutsu Kaisen"), but only
        // when it's the same title: "jujutsu kaisen" mustn't become the movie "Jujutsu Kaisen 0".
        let said = Stremio.ask(title).title
        let found = (try? await Stremio.search(title))?.name
        let name = found.flatMap { Watch.sameTitle(said, $0) ? $0 : nil } ?? said
        guard let url = Watch.url(for: name, site: site) else { return (.failure, HUDContent(reply: "Couldn't make a link for \(name).", meta: "watch")) }
        do {
            _ = try await Shell.run("/usr/bin/open", [url])
            return (.success, HUDContent(reply: "Opening \(name) on \(Watch.host(of: site)).", meta: "watch"))
        } catch {
            return (.failure, HUDContent(reply: "Couldn't open your browser.", output: ["\(error)"]))
        }
    }

    private func gold() async -> (FaceState, HUDContent) {
        do {
            let (usd, inr) = try await Lookup.gold()
            let rupees = inr.formatted(.currency(code: "INR").locale(Locale(identifier: "en_IN")).precision(.fractionLength(0)))
            let dollars = usd.formatted(.currency(code: "USD").precision(.fractionLength(0)))
            return (.speaking, HUDContent(reply: "Gold is about `\(rupees)` per 10g, or `\(dollars)` an ounce.", meta: "24K spot · before duty and GST"))
        } catch {
            return (.failure, HUDContent(reply: "I couldn't get the gold rate.", output: [error.localizedDescription]))
        }
    }

    private func portCheck(_ port: Int) async -> (FaceState, HUDContent) {
        let lsof = try? await Shell.run("/usr/sbin/lsof", ["-nP", "-iTCP:\(port)", "-sTCP:LISTEN", "-Fpc"])
        guard let (pid, name) = lsof.flatMap(Shell.parseListener) else {
            return (.speaking, HUDContent(reply: "Nothing is listening on port `\(port)`.", meta: "lsof"))
        }
        let found = "Port `\(port)`: \(name), PID `\(pid)`."
        let kill = await confirm(HUDContent(reply: "\(found) Stop it?", keys: [KeyHint("⏎", "stop"), KeyHint("esc", "keep")]))
        guard kill else { return (.speaking, HUDContent(reply: found, meta: "lsof")) }
        do {
            _ = try await Shell.run("/bin/kill", ["\(pid)"])
            return (.success, HUDContent(reply: "Stopped \(name) on port `\(port)`.", meta: "kill \(pid)"))
        } catch {
            return (.failure, HUDContent(reply: "Couldn't stop \(name).", output: ["\(error)"]))
        }
    }
}
