import Testing
import Foundation
@testable import NovaKit

@Suite("Router")
struct RouterTests {
    @Test("Only slow jobs get the laptop")
    func slowJobs() {
        #expect(Intent.music(vibe: "chill").isSlow)
        #expect(Intent.askAI(app: "claude", question: "fix", screenshot: true).isSlow)
        #expect(!Intent.chat("how are you").isSlow)
        #expect(!Intent.search("swift", site: .google).isSlow)
        #expect(!Intent.port(3000).isSlow)
    }

    @Test("Commands route to their tool", arguments: [
        ("send this error to Claude", Intent.askAI(app: "claude", question: "send this error to Claude", screenshot: true)),
        ("ask chatgpt what a monad is", .askAI(app: "chatgpt", question: "ask chatgpt what a monad is", screenshot: false)),
        ("Gemini ko ye error bhejo", .askAI(app: "gemini", question: "Gemini ko ye error bhejo", screenshot: true)),
        ("port 3000 pe kya chal raha hai", .port(3000)),
        ("what's on port 8080?", .port(8080)),
        ("Kya dikkat hai?", .explain),
        ("fix this", .fix),
        ("Fix.", .fix),
        ("can you fix these errors", .fix),
        ("isko fix kar do", .fix),
        ("tests chalao", .tests),
        ("proofread this", .proofread),
        ("fix my grammar", .proofread),
        ("can you fix the spelling here", .proofread),
        ("commit kar do", .commit),
        ("search swift actors in Zen", .search("swift actors")),
        ("what's the gold rate", .gold),
        ("who is the ceo of nvidia", .ask("who is the ceo of nvidia")),
        ("what is stack", .ask("what is stack")),
        ("Jensen Huang kaun hai", .ask("Jensen Huang kaun hai")),
        ("what is your name", .chat("what is your name")),
        ("petrol price of delhi", .ask("petrol price of delhi")),
        ("late-night debugging ke liye kuch chala do", .music(vibe: "late-night debugging ke liye kuch chala do")),
        ("what time is it", .time),
        ("time kya hua hai", .time),
        ("how are you doing today", .chat("how are you doing today")),
    ])
    func routes(text: String, intent: Intent) {
        #expect(Router.route(text) == intent)
    }
}

@Suite("Shell allowlist")
struct ShellTests {
    @Test("Only the exact allowed shapes run")
    func allowlist() {
        #expect(Shell.isAllowed("/usr/sbin/lsof", ["-nP", "-iTCP:3000", "-sTCP:LISTEN", "-Fpc"]))
        #expect(Shell.isAllowed("/bin/kill", ["48211"]))
        #expect(Shell.isAllowed("/usr/bin/open", ["https://www.google.com/search?q=swift%20actors"]))
        #expect(!Shell.isAllowed("/usr/bin/open", ["https://evil.example/search?q=x"]) && !Shell.isAllowed("/usr/bin/open", ["/Applications/Calculator.app"]))
        #expect(!Shell.isAllowed("/bin/kill", ["-9", "1"]))
        #expect(!Shell.isAllowed("/bin/kill", ["0"]))
        #expect(!Shell.isAllowed("/usr/sbin/lsof", ["-nP", "-iTCP:3000;rm -rf ~", "-sTCP:LISTEN", "-Fpc"]))
        #expect(!Shell.isAllowed("/bin/rm", ["-rf", "/"]))
        #expect(Shell.isAllowed("/opt/homebrew/bin/ollama", ["serve"]) && !Shell.isAllowed("/opt/homebrew/bin/ollama", ["rm", "qwen3:8b"]))
        #expect(Shell.isAllowed("/usr/bin/open", ["https://www.google.com/search?q=x"]))
        #expect(!Shell.isAllowed("/usr/bin/open", ["-a", "Terminal", "https://www.google.com/search?q=x"]))
        #expect(!Shell.isAllowed("/usr/bin/open", ["file:///etc/passwd"]))
    }

    @Test("A command off the allowlist throws instead of running")
    func refuses() async {
        await #expect(throws: Shell.NotAllowed.self) { try await Shell.run("/bin/rm", ["x"]) }
    }

    @Test("Parses lsof's field output")
    func parses() {
        #expect(Shell.parseListener("p48211\ncnode\n")! == (48211, "node"))
        #expect(Shell.parseListener("") == nil)
    }
}

@Suite("Assistant")
@MainActor
struct AssistantTests {
    struct Echo: ModelBackend {
        let answer: String
        func reply(to text: String, history: [String]) async throws -> String { answer }
    }

    @Test("Chat replies and remembers only the last few lines")
    func chat() async {
        let assistant = Assistant(backend: Echo(answer: "Doing fine."), confirm: { _ in false }, copy: { _ in })
        for _ in 0..<5 { _ = await assistant.handle("how are you") }
        let (state, content) = await assistant.handle("how are you")
        #expect(state == .speaking)
        #expect(content.reply == "Doing fine.")
        #expect(assistant.history.count == Assistant.historyLimit)
        #expect(assistant.history.last == "Nova: Doing fine.")
    }

    @Test("A long reply goes to the clipboard; the notch gets the first sentence")
    func longReply() async {
        let long = "Short first sentence. " + String(repeating: "more words ", count: 30)
        var copied: String?
        let assistant = Assistant(backend: Echo(answer: long), confirm: { _ in false }, copy: { copied = $0 })
        let (_, content) = await assistant.handle("tell me everything")
        #expect(copied == long.trimmingCharacters(in: .whitespaces))
        #expect(content.reply == "Short first sentence.")
    }

    @Test("A free port needs no confirmation")
    func freePort() async {
        var asked = false
        let assistant = Assistant(backend: Echo(answer: ""), confirm: { _ in asked = true; return false }, copy: { _ in })
        let (_, content) = await assistant.handle("what's on port 59999")
        #expect(!asked)
        #expect(content.reply == "Nothing is listening on port `59999`.")
    }
}

@Suite("Talk")
struct TalkTests {
    @Test("Splits code spans and numbers out of a reply; the first three are pointed at")
    func segments() {
        let parts = Talk.segments("Port `3000`: node, PID 48211, up 2 days, 9 restarts.")
        #expect(parts.map(\.text).joined() == "Port 3000: node, PID 48211, up 2 days, 9 restarts.")
        #expect(parts.first { $0.emphasis == 0 } == Talk.Segment(text: "3000", code: true, emphasis: 0))
        #expect(parts.first { $0.emphasis == 1 }?.text == "48211")
        #expect(parts.first { $0.text == "9" }?.emphasis == nil) // only three points
        #expect(Talk.segments("It's 9:41 PM.").contains(Talk.Segment(text: "9:41", code: false, emphasis: 0)))
    }

    @Test("Points left to right, and none for plain chat")
    func emphasis() {
        let points = Talk.emphasis(in: "Port `3000`: node, PID `48211`, up 2 days.")
        #expect(points.count == 3 && points == points.sorted())
        #expect(points.allSatisfy { (0..<1).contains($0) })
        #expect(Talk.emphasis(in: "Doing fine.").isEmpty)
    }

    @Test("He walks the full width: the start of the reply is far left, the end is his seat")
    func stand() {
        #expect(Talk.standX(at: 1, pillWidth: 420, shoulder: 117) == 0)
        #expect(Talk.standX(at: 0, pillWidth: 420, shoulder: 117) == 28 - (420 - 58.5))
    }

    @Test("The stroll is slow and at least as long as reading the reply")
    func plan() {
        let reply = "Port `3000`: node, PID `48211`."
        let plan = Talk.plan(reply: reply, pillWidth: 420, shoulder: 117)
        #expect(plan.strollSpeed <= Talk.maxStrollSpeed)
        #expect(-plan.start / plan.strollSpeed >= Talk.readingTime(of: reply) - 0.001)
        #expect(plan.stops.count == 2 && plan.stops == plan.stops.sorted())
        #expect(plan.duration > Talk.readingTime(of: reply))
    }

    @Test("A walk stops with the legs together")
    func gait() {
        let cadence = Gait.cadence(for: 3.3, base: 1.1)
        let end = Gait.at(phase: 3.3 * cadence, stride: 1)
        #expect(abs(end.leg) < 0.0001 && abs(end.dip) < 0.0001)
        #expect(Gait.at(phase: 0.25, stride: 1).leg == 24)
        #expect(Gait.at(phase: 0.25, stride: 1).dip > 0)
    }

    @Test("A reply stays until he's back on his seat, even when reading it is quicker")
    func holdsForTheWalk() {
        let reply = "Octopuses can change color to hide from predators. Cool, right?"
        let plan = Talk.plan(reply: reply, pillWidth: 420, shoulder: 110)
        let stay = Talk.holdTime(reply: reply, pillWidth: 420, shoulder: 110)
        #expect(Talk.readingTime(of: reply) < plan.duration) // the case that broke: listening began mid-stroll
        #expect(stay >= plan.duration && stay >= Talk.readingTime(of: reply))
    }

    @Test("Short replies are spoken from his seat, no walk")
    func shortRepliesStay() {
        #expect(!Talk.walks("Done. Opened Zen."))
        #expect(Talk.holdTime(reply: "Done. Opened Zen.", pillWidth: 420, shoulder: 110) == Talk.readingTime(of: "Done. Opened Zen."))
    }
}

@Suite("Lookup")
struct LookupTests {
    @Test("Gold per 10g in rupees")
    func gold() {
        #expect(abs(Lookup.inrPer10g(usdPerOunce: 311.035, inrPerUSD: 1) - 100) < 0.001)
    }
}

@Suite("Banter")
struct BanterTests {
    @Test("Always jokes when asked, never twice in a row unprompted, never when you're down")
    func rules() {
        #expect(Banter.joke(for: "roast Kus", lastWasJoke: true, roll: 0.99))
        #expect(Banter.joke(for: "kuma pe ek mazak bana", lastWasJoke: false, roll: 0.99))
        #expect(!Banter.joke(for: "how are you", lastWasJoke: true, roll: 0))
        #expect(!Banter.joke(for: "i am so tired", lastWasJoke: false, roll: 0))
        #expect(Banter.joke(for: "how are you", lastWasJoke: false, roll: 0.1))
        #expect(!Banter.joke(for: "how are you", lastWasJoke: false, roll: 0.9))
    }
}

@Suite("Stremio")
struct StremioTests {
    static let hotd = Stremio.Item(id: "tt11198330", name: "House of the Dragon", type: "series",
                                  videoID: "tt11198330:2:6", progress: 0.4, lastWatched: "2026-10-18T16:38:01Z")

    @Test("Watch phrases route to Stremio", arguments: [
        ("I want to watch House of the Dragon", "house of the dragon"),
        ("let's watch interstellar", "interstellar"),
        ("black clover dekhna hai", "black clover"),
        ("watch one piece", "one piece"),
        ("hey nova, watch interstellar", "interstellar"),
    ])
    func routes(text: String, title: String) {
        #expect(Router.route(text) == .watch(title))
    }

    @Test("\"watch out\" isn't a movie")
    func notAMovie() {
        #expect(Router.route("watch out") != .watch("out"))
    }

    @Test("Reads Stremio's UTF-16 library entry")
    func parses() {
        let json = #"{"uid":"x","items":{"tt1":{"_id":"tt1","name":"Ted","type":"movie","state":{"video_id":"tt1","timeOffset":50,"duration":100,"lastWatched":"2026"}}}}"#
        let items = Stremio.parseLibrary(json.data(using: .utf16LittleEndian)!)
        #expect(items == [Stremio.Item(id: "tt1", name: "Ted", type: "movie", videoID: "tt1", progress: 0.5, lastWatched: "2026")])
    }

    @Test("Picks up where you left off; the next episode once you'd finished one")
    func resume() {
        let eps = ["tt11198330:2:5", "tt11198330:2:6", "tt11198330:2:7"]
        #expect(Stremio.resume(Self.hotd, episodes: eps) == "tt11198330:2:6")
        var done = Self.hotd; done.progress = 0.95
        #expect(Stremio.resume(done, episodes: eps) == "tt11198330:2:7")
        #expect(Stremio.resume(nil, episodes: eps) == "tt11198330:2:5")
        #expect(Stremio.match("house of the dragon", in: [Self.hotd]) == Self.hotd)
        #expect(Stremio.episodeName("tt11198330:2:6") == "S2 E6")
        // Next week's episode is listed but not out: finishing E6 stays on E6.
        let meta = #"{"meta":{"videos":[{"id":"bc:2:6","season":2,"episode":6,"released":"2026-11-07T10:00:00.000Z"},{"id":"bc:2:7","season":2,"episode":7,"released":"2026-11-14T10:00:00.000Z"}]}}"#
        let out = Stremio.episodes(inMeta: meta.data(using: .utf8)!, now: ISO8601DateFormatter().date(from: "2026-11-12T18:00:00Z")!)
        #expect(out == ["bc:2:6"])
        let watching = Stremio.Item(id: "bc", name: "Black Clover", type: "series", videoID: "bc:2:6", progress: 0.94, lastWatched: "2026")
        #expect(Stremio.resume(watching, episodes: out) == "bc:2:6")
        // The account API's library answer.
        let api = #"{"result":[{"_id":"bc","name":"Black Clover","type":"series","state":{"video_id":"bc:2:6","timeOffset":500,"duration":1000,"lastWatched":"2026-11-12"}}]}"#
        #expect(Stremio.parseAccountLibrary(api.data(using: .utf8)!) == [Stremio.Item(id: "bc", name: "Black Clover", type: "series", videoID: "bc:2:6", progress: 0.5, lastWatched: "2026-11-12")])
    }

    @Test("A misheard title still finds the show, word by word")
    func fuzzy() {
        let heard = "jojo bizar adventures steel golden"
        let sbr = Fuzzy.score(heard, title: "Steel Ball Run: JoJo's Bizarre Adventure")
        #expect(sbr > Fuzzy.score(heard, title: "JoJo's Bizarre Adventure"))
        #expect(sbr > Fuzzy.score(heard, title: "Adventures of Jojo"))
        #expect(Stremio.match("blak clover", in: [Self.hotd, .init(id: "tt7441658", name: "Black Clover", type: "series", videoID: nil, progress: 0, lastWatched: "")])?.name == "Black Clover")
        #expect(Stremio.match("the office", in: [Self.hotd]) == nil)
    }

    @Test("Spaces don't matter, ties go to the newest, and a year or \"old\" picks the older one")
    func newest() {
        let found = [Stremio.Title(id: "tt0090270", name: "Vision Quest", type: "movie", year: 1985),
                     Stremio.Title(id: "tt23112594", name: "VisionQuest", type: "series", year: 2026)]
        #expect(Stremio.pick(Stremio.ask("vision quest"), from: found)?.year == 2026)
        #expect(Stremio.pick(Stremio.ask("the new vision quest"), from: found)?.year == 2026)
        #expect(Stremio.pick(Stremio.ask("vision quest 1985"), from: found)?.year == 1985)
        #expect(Stremio.pick(Stremio.ask("old vision quest"), from: found)?.year == 1985)
    }

    @Test("Only Stremio title pages open")
    func allowlist() {
        #expect(Shell.isAllowed("/usr/bin/open", ["-b", Stremio.bundleID, Stremio.link(type: "series", id: "tt11198330", video: "tt11198330:2:6")]))
        #expect(Shell.isAllowed("/usr/bin/open", ["-b", Stremio.bundleID, Stremio.link(type: "movie", id: "tt1637725", video: nil)]))
        #expect(!Shell.isAllowed("/usr/bin/open", ["-b", Stremio.bundleID, "stremio:///player/abc"]))
        #expect(!Shell.isAllowed("/usr/bin/open", ["-b", "com.apple.Terminal", "stremio:///detail/movie/tt1/tt1"]))
    }
}

@Suite("Phase 4 commands")
@MainActor
struct Phase4Tests {
    @MainActor
    final class FakeDesk: Desk {
        var pasted: [(String, Bool, String, Bool)] = []
        var front = ("com.microsoft.VSCode", "Code")
        var typed: [(String, String, Bool)] = []
        var played: [String] = []
        func selectedText() async -> String? { "EADDRINUSE" }
        func captureFrontWindow() async -> Screenshot? {
            Screenshot(png: Data([1]), app: "Ghostty", lines: ["$ npm run dev", "Error: listen EADDRINUSE :::3000"])
        }
        func paste(into bundleID: String, image: Data?, text: String, newChat: Bool) async -> Bool {
            pasted.append((bundleID, image != nil, text, newChat)); return true
        }
        func frontApp() -> (id: String, name: String)? { front }
        func copyReply(from bundleID: String, code: Bool) async -> String? { "int main() {\n    return 0;\n}" }
        func pasteText(_ text: String, into bundleID: String, replaceAll: Bool) async -> Bool { typed.append((bundleID, text, replaceAll)); return true }
        func playPlaylist(_ name: String) async -> Bool { played.append(name); return true }
        func playlists() async -> [String] { ["Favourite Songs", "WORKOUT PLAYLIST 2026", "Nirvana"] }
        func plays() async -> [(artist: String, count: Int)] { [("Gorillaz", 3), ("Kawai Sprite", 2), ("Gorillaz", 4)] }
        func playSong(_ song: Music.Song, fromTop: Bool) async -> Bool { false }
        func controlMusic(_ command: String) async { played.append(command) }
        func nowPlaying() async -> (title: String, artist: String, album: String)? { ("Money Trees", "Kendrick Lamar, Jay Rock", "good kid, m.A.A.d city") }
    }
    struct Silent: ModelBackend { func reply(to text: String, history: [String]) async throws -> String { "" } }

    @Test("Search variants, music controls and playlists route", arguments: [
        ("GitHub pe search karo swift actors", Intent.search("swift actors", site: .github)),
        ("search docs for swiftui navigation stack", .search("swiftui navigation stack", site: .docs)),
        ("search this", .search("this")),
        ("ye google karo", .search("this")),
        ("stop the music", .musicControl("pause")),
        ("agla gaana", .musicControl("next")),
        ("ask cloud what an array is", .askAI(app: "claude", question: "ask Claude what an array is", screenshot: false)),
        ("send this error to cloud", .askAI(app: "claude", question: "send this error to Claude", screenshot: true)),
        ("ask jemini what an array is", .askAI(app: "gemini", question: "ask Gemini what an array is", screenshot: false)),
        ("is it cloudy today", .chat("is it cloudy today")),
        ("play more", .musicControl("more")),
        ("Play next album.", .musicControl("more")),
        ("aur bajao", .musicControl("more")),
        ("play it again", .musicControl("again")),
        ("replay", .musicControl("again")),
        ("one more time", .musicControl("again")),
        ("phir se chalao", .musicControl("again")),
        ("play the album again", .musicControl("albumAgain")),
        ("start the album from the top", .musicControl("albumAgain")),
        ("album phir se chalao", .musicControl("albumAgain")),
        ("previous song", .musicControl("previous")),
        ("go back", .musicControl("previous")),
        ("skip", .musicControl("next")),
        ("skip this one", .musicControl("next")),
        ("pause", .musicControl("pause")),
        ("gaana band karo", .musicControl("pause")),
        ("resume", .musicControl("resume")),
        ("turn it up", .musicControl("louder")),
        ("volume down", .musicControl("quieter")),
        ("what song is this", .musicControl("nowPlaying")),
        ("ye kaunsa gaana hai", .musicControl("nowPlaying")),
        ("play some kendrick lamar", .music(vibe: "play some kendrick lamar")),
        ("play blinding lights", .music(vibe: "play blinding lights")),
    ])
    func routes(text: String, intent: Intent) {
        #expect(Router.route(text) == intent)
    }

    @Test("Songs, playlists and vibes")
    func requests() {
        #expect(Music.wantsChart("play something trending") && !Music.wantsChart("play something chill"))
        #expect(Music.isWholeName("tame impala", of: "Tame Impala") && Music.isWholeName("gorilaz", of: "Gorillaz"))
        #expect(!Music.isWholeName("blinding lights", of: "The Weeknd") && !Music.isWholeName("feel good", of: "Feel Good Inc"))
        // Real search results: mostly BLACKPINK plus one song titled "Black Pink" → the artist.
        let bp = (0..<9).map { Music.Song(title: "Hit \($0)", artist: "BLACKPINK", url: URL(string: "https://x")!) }
            + [Music.Song(title: "Black Pink", artist: "Shree Brar", url: URL(string: "https://x")!)]
        #expect(Music.meansArtist("black pink", songs: bp))
        let bl = (0..<5).map { _ in Music.Song(title: "Blinding Lights", artist: "The Weeknd", url: URL(string: "https://x")!) }
            + [Music.Song(title: "Blinding Lights", artist: "Loi", url: URL(string: "https://x")!)]
        #expect(!Music.meansArtist("blinding lights", songs: bl))
        let a = Music.Song(title: "Feel Good Inc.", artist: "Gorillaz", url: URL(string: "https://x")!)
        let b = Music.Song(title: "On Melancholy Hill", artist: "Gorillaz", url: URL(string: "https://y")!)
        #expect(Music.fresh([a, b], recent: [Music.key(a)]) == [b])
        #expect(Music.fresh([a], recent: [Music.key(a)]) == [a])
        let k = { Music.Song(title: "x", artist: $0, url: URL(string: "https://x")!) }
        #expect(Music.mostCommonArtist([k("Sia"), k("Kendrick Lamar, SZA"), k("The Weeknd & Kendrick Lamar")]) == "Kendrick Lamar")
        #expect(Music.favouriteArtists([("Gorillaz", 3), ("Kawai Sprite", 2), ("Gorillaz", 4), ("ATLUS", 5)]) == ["Gorillaz", "ATLUS", "Kawai Sprite"])
        let feed = #"{"feed":{"results":[{"name":"Housewife","artistName":"Tate McRae"}]}}"#.data(using: .utf8)!
        #expect(Music.parseChart(feed).first?.title == "Housewife")
        let on = { (album: String, tracks: Int) in Music.Song(title: "x", artist: "Kendrick Lamar", url: URL(string: "https://x")!, album: album, albumTracks: tracks) }
        let sia = Music.Song(title: "The Greatest (feat. Kendrick Lamar)", artist: "Sia", url: URL(string: "https://x")!, album: "This Is Acting", albumTracks: 12)
        let tops = Music.topAlbums([on("Not Like Us - Single", 1), sia, on("GNX", 12), on("DAMN.", 14), on("GNX", 12), on("good kid, m.A.A.d city (Deluxe)", 17), on("good kid, m.A.A.d city", 12)], by: "Kendrick Lamar")
        #expect(tops.map(\.album) == ["GNX", "DAMN.", "good kid, m.A.A.d city (Deluxe)"])
        func page(_ sections: [[String: Any]]) -> String {
            let json = String(decoding: try! JSONSerialization.data(withJSONObject: ["data": sections]), as: UTF8.self)
            return #"<script type="application/json" id="serialized-server-data">"# + json + "</script>"
        }
        let essentials: [String: Any] = ["id": "a.marker.Essentials-AdaptiveHorizontalSquareLockupSection", "items": [
            ["horizontalLockup": ["id": "1", "title": "DAMN. COLLECTORS EDITION."]], ["horizontalLockup": ["id": "2", "title": "DAMN."]],
            ["horizontalLockup": ["id": "3", "title": "To Pimp a Butterfly"]]]]
        let studio: [String: Any] = ["id": "a.marker.Albums-SquareLockupSection", "items": [
            ["id": "10", "titleLinks": [["title": "Power Up"]]], ["id": "11", "titleLinks": [["title": "Back In Black"]]], ["id": "12", "titleLinks": [["title": "Highway to Hell"]]]]]
        let top: [String: Any] = ["id": "a.marker.TopSongs-TrackLockupSection", "items": [
            ["contentDescriptor": ["url": "https://music.apple.com/in/album/back-in-black/11?i=5"]], ["contentDescriptor": ["url": "https://music.apple.com/in/album/highway/12?i=6"]]]]
        #expect(Music.bestAlbums(inPage: page([essentials, studio, top])).map(\.title) == ["DAMN.", "To Pimp a Butterfly", "Back In Black", "Highway to Hell", "Power Up"])
        #expect(Music.bestAlbums(inPage: page([studio, top])).map(\.title) == ["Back In Black", "Highway to Hell", "Power Up"])
        #expect(Music.bestAlbums(inPage: "<html></html>").isEmpty)
        #expect(Music.request("play blinding lights") == .song("blinding lights"))
        #expect(Music.request("play my workout playlist") == .playlist("workout"))
        #expect(Music.request("play something") == .vibe("play something"))
        #expect(Music.request("play some kanye") == .song("kanye"))
        let v = { (title: String, artist: String) in Music.Song(title: title, artist: artist, url: URL(string: "https://x")!) }
        let versions = [v("Blinding Lights (Remix)", "The Weeknd & ROSALÍA"), v("Blinding Lights", "Loi"), v("Blinding Lights", "The Weeknd"),
                        v("Blinding Lights", "The Weeknd"), v("Blinding Lights (Major Lazer Remix)", "The Weeknd")]
        #expect(Music.rank("blinding lights", versions).first?.artist == "The Weeknd")
        #expect(Music.rank("blinding lights loi", versions).first?.artist == "Loi")
        #expect(Music.leadArtist("Kendrick Lamar, SZA") == "Kendrick Lamar" && Music.leadArtist("Future & Metro Boomin") == "Future")
        #expect(Music.leadArtist("Calvin Harris feat. Rihanna") == "Calvin Harris" && Music.leadArtist("AC/DC") == "AC/DC")
        #expect(Music.namesArtist("Play some Drake.") && Music.namesArtist("play songs by drake") && !Music.namesArtist("play drake"))
        #expect(Music.request("play songs by michael jackson") == .song("michael jackson"))
        #expect(Music.request("play some chill music") == .vibe("play some chill music"))
        #expect(Music.sameSong("Billie Jean (Single Version)", "Billie Jean") && !Music.sameSong("Thriller", "Billie Jean"))
        #expect(Music.wantsMore("play more") && Music.wantsMore("ek aur gaana"))
        #expect(Music.startsName("kanye", of: "Kanye West") && !Music.startsName("west", of: "Kanye West"))
        #expect(Router.route("play more") == .musicControl("more"))
        #expect(Router.route(VocabularyFixer.fix("Playmore.")) == .musicControl("more"))
        #expect(AskAI.question(from: Router.fixAppNames("ask cloud what an array is")) == "what an array is")
        #expect(Music.request("late-night debugging ke liye kuch chala do") == .vibe("late-night debugging ke liye kuch chala do"))
        // Seen on a MacBook Neo, 2026-11-20: commas and a repeated ask went to the vibe path.
        #expect(Music.request(". play, Naksha, play Naksha.") == .song("naksha"))
        #expect(Music.request("Play Sensitive.") == .song("sensitive"))
        #expect(Music.request("play Oola Amigo by Krishna") == .song("oola amigo by krishna"))
        #expect(Music.titleAndArtist("oola amigo by krishna")! == ("oola amigo", "krishna"))
        #expect(Music.catalogName("Krishna") == "kr$na" && Music.catalogName("drake") == "drake")
        #expect(Music.startsName("kr$na", of: "KR$NA"))
    }

    @Test("Store links open in Music.app on the song")
    func appLink() {
        let store = URL(string: "https://music.apple.com/in/album/blinding-lights/1499385848?i=1499386265&uo=4")!
        #expect(Music.appLink(store)?.absoluteString == "music://music.apple.com/in/album/blinding-lights/1499385848?i=1499386265&app=music")
    }

    @Test("The ask keeps only your question, and adds the error off the screen")
    func ask() {
        #expect(AskAI.question(from: "ask chatgpt what a monad is") == "what a monad is")
        #expect(AskAI.question(from: "send this error to Claude") == "")
        let prompt = AskAI.prompt(question: "", screen: ["$ npm run dev", "Error: listen EADDRINUSE :::3000"])
        #expect(prompt == "What's wrong here, and how do I fix it?\n\nThe error on my screen:\nError: listen EADDRINUSE :::3000")
        #expect(AskAI.prompt(question: AskAI.question(from: "send this, Sarah to ChatGPT."), screen: []) == "What's wrong here, and how do I fix it?")
    }

    @Test("Search pages are on the allowlist; nothing else is")
    func pages() {
        for url in [Assistant.searchURL("swift actors", site: .github), Assistant.searchURL("swiftui list", site: .docs),
                    Assistant.searchURL("flexbox", site: .docs), Assistant.searchURL("x", aiMode: true)] {
            #expect(Shell.isAllowed("/usr/bin/open", [url]))
        }
        #expect(Assistant.searchURL("swiftui list", site: .docs).hasPrefix("https://developer.apple.com"))
        #expect(!Shell.isAllowed("/usr/bin/open", ["https://evil.example/search?q=x"]))
        // VS Code only diffs one of Nova's backups against a file
        let kept = Shell.fixes + "2026-12-05T120000-cart.js"
        #expect(Shell.isAllowed(Shell.vscode, ["--reuse-window", "--diff", kept, "/Users/me/cart.js"]))
        #expect(!Shell.isAllowed(Shell.vscode, ["--reuse-window", "--diff", "/etc/passwd", "/Users/me/cart.js"]))
        #expect(!Shell.isAllowed(Shell.vscode, ["--reuse-window", "--diff", Shell.fixes + "../../x", "/Users/me/cart.js"]))
        #expect(!Shell.isAllowed(Shell.vscode, ["--install-extension", "evil"]))
    }

    @Test("A screenshot only leaves after you press ⏎")
    func wink() async {
        let desk = FakeDesk()
        let no = Assistant(backend: Silent(), confirm: { _ in false }, copy: { _ in }, desk: desk)
        _ = await no.handle("send this error to Claude")
        #expect(desk.pasted.isEmpty)
        let yes = Assistant(backend: Silent(), confirm: { _ in true }, copy: { _ in }, desk: desk)
        let (state, hud) = await yes.handle("send this error to Claude")
        #expect(state == .speaking)   // waited for the answer: its first line is in the notch
        #expect(hud.reply == "int main() {" && hud.meta == "Claude · full answer copied")
        #expect(desk.pasted.first?.0 == "com.anthropic.claudefordesktop" && desk.pasted.first?.1 == true)
        #expect(desk.pasted.first?.2.contains("EADDRINUSE") == true)
    }

    @Test("Follow-ups stay in the chat; the answer comes back to where you were, after ⏎")
    func followUp() async {
        let desk = FakeDesk()
        var winks: [HUDContent] = []
        let assistant = Assistant(backend: Silent(), confirm: { winks.append($0); return true }, copy: { _ in }, desk: desk)
        #expect(Router.route("tell him to use a vector instead") == .askAI(app: "last", question: "tell him to use a vector instead", screenshot: false))
        #expect(AskAI.question(from: "tell him to use a vector instead") == "use a vector instead")
        #expect(AskAI.question(from: "usko bolo vector use kare") == "vector use kare")
        _ = await assistant.handle("ask chatgpt why my loop never ends")
        desk.front = ("com.openai.codex", "ChatGPT")
        _ = await assistant.handle("tell him to use a vector instead")
        #expect(desk.pasted.map(\.3) == [true, false])
        #expect(desk.pasted.last?.2 == "use a vector instead")
        #expect(Router.route("paste it") == .bringBack(code: true))
        #expect(Router.route("paste, Ettu.") == .bringBack(code: true))
        #expect(Router.route("copy the correct code and paste it there") == .bringBack(code: true))
        #expect(Router.route("replace the whole file") == .bringBack(code: true, replace: true))
        let (state, content) = await assistant.handle("paste it")
        #expect(state == .success && content.reply == "Replaced the file in Code.") // a whole program replaces the file
        #expect(desk.typed.first?.0 == "com.microsoft.VSCode" && desk.typed.first?.2 == true)
        desk.front = ("com.mitchellh.ghostty", "Ghostty")
        let (_, terminal) = await assistant.handle("paste it")
        #expect(terminal.reply?.hasPrefix("That's a terminal") == true && desk.typed.count == 1)
        #expect(winks.last?.output.count == 3)
    }

    @Test("Mangled sends, \"what's wrong here\" and chatter after a title", arguments: [
        ("scientist, erratu, ChatGPT", "chatgpt"),
        ("Sand is added to ChatGPT.", "chatgpt"),
        ("Now send the Sarathu ChatGPT", "chatgpt"),
        ("What's wrong here, send it to ChatGPT?", "chatgpt"),
    ])
    func mangled(text: String, app: String) {
        guard case let .askAI(routed, _, screenshot) = Router.route(text) else { Issue.record("not an ask: \(Router.route(text))"); return }
        #expect(routed == app && screenshot)
    }

    @Test("Not every mention of an AI app is a send")
    func notASend() {
        #expect(Router.route("what is chatgpt") == .ask("what is chatgpt"))
        #expect(AskAI.question(from: "What's wrong here, send it to ChatGPT?") == "What's wrong here,")
        #expect(Stremio.ask("Matrix, bro.").title == "Matrix")
        #expect(Stremio.ask("iron man").title == "iron man")
    }

    @Test("\"What's wrong here\" sends the screen and answers in the notch")
    func explain() async {
        let desk = FakeDesk()
        let assistant = Assistant(backend: Silent(), confirm: { _ in true }, copy: { _ in }, desk: desk)
        let (_, content) = await assistant.handle("what's wrong here")
        #expect(desk.pasted.first?.0 == "com.openai.codex" && desk.pasted.first?.1 == true)
        #expect(content.reply == "int main() {")
    }

    @Test("Errors keep going to the same chat until you ask for a new one")
    func sameChat() async {
        let desk = FakeDesk()
        let assistant = Assistant(backend: Silent(), confirm: { _ in true }, copy: { _ in }, desk: desk)
        _ = await assistant.handle("send this error to ChatGPT")
        _ = await assistant.handle("send this error to ChatGPT")
        _ = await assistant.handle("send this error to ChatGPT in a new chat")
        _ = await assistant.handle("send this error to Claude")
        #expect(desk.pasted.map(\.3) == [true, false, true, true])
        #expect(desk.pasted[1].2.hasPrefix("Now I get this one."))
        #expect(desk.pasted[0].2.hasPrefix("What's wrong here"))
    }

    @Test("The latest answer's code block, never an older one")
    func copyButton() {
        let chat = ["copy message", "edit message", "copy code", "copy", "copy message", "edit message", "copy code", "copy", "send"]
        #expect(AskAI.copyButton(chat, code: true) == 6)
        #expect(AskAI.copyButton(chat, code: false) == 7)
        #expect(AskAI.copyButton(["copy message", "edit message", "copy"], code: true) == 2)
        #expect(AskAI.copyButton(["copy", "copy message", "edit message"], code: false) == nil) // still answering
        let fixed = "#include <iostream>\nint main() {\n    return 0;\n}"
        #expect(AskAI.bestCode([fixed, "Hello, World!"]) == fixed)
        #expect(AskAI.bestCode(["x = 1", "for i in range(3):\n    print(i)"]) == "for i in range(3):\n    print(i)")
        #expect(Router.route("past") == .bringBack(code: true))
    }

    @Test("A playlist you name plays from your library")
    func playlist() async {
        let desk = FakeDesk()
        let assistant = Assistant(backend: Silent(), confirm: { _ in false }, copy: { _ in }, desk: desk)
        let (_, content) = await assistant.handle("play my workout playlist")
        #expect(desk.played == ["WORKOUT PLAYLIST 2026"])
        #expect(content.reply == "Playing your `WORKOUT PLAYLIST 2026` playlist.")
    }
}

@Suite("Watch without Stremio")
struct WatchTests {
    @Test("A typed site becomes a link, or nothing")
    func sites() {
        #expect(Watch.site(from: " netflix.com ") == "https://netflix.com")
        #expect(Watch.site(from: "https://www.justwatch.com/in/search?q={title}") == "https://www.justwatch.com/in/search?q={title}")
        #expect(Watch.site(from: "") == nil && Watch.site(from: "hello") == nil)
        #expect(Watch.site(from: "file:///etc/passwd") == nil && Watch.site(from: "javascript:alert(1)") == nil)
    }

    @Test("The title goes into the search link, or DuckDuckGo jumps to it on the site")
    func links() {
        #expect(Watch.url(for: "Jujutsu Kaisen", site: "https://www.justwatch.com/in/search?q={title}") == "https://www.justwatch.com/in/search?q=Jujutsu%20Kaisen")
        #expect(Watch.url(for: "The Boys", site: "https://www.mxplayer.in") == "https://duckduckgo.com/?q=%5Csite%3Awww.mxplayer.in%20The%20Boys")
        // a streaming site's home page searches on the site itself
        #expect(Watch.url(for: "Lanterns", site: "https://hotstar.com") == "https://www.hotstar.com/in/explore?search_query=Lanterns")
        #expect(Watch.url(for: "The Boys", site: "https://www.netflix.com/browse") == "https://www.netflix.com/search?q=The%20Boys")
        #expect(Watch.url(for: "Dark", site: "https://notnetflix.com") == "https://duckduckgo.com/?q=%5Csite%3Anotnetflix.com%20Dark")
        #expect(Watch.host(of: "https://www.netflix.com/browse") == "netflix.com")
        #expect(Watch.sameTitle("jujutsu kaisan", "Jujutsu Kaisen") && Watch.sameTitle("breking bad", "Breaking Bad"))
        #expect(!Watch.sameTitle("jujutsu kaisen", "Jujutsu Kaisen 0") && !Watch.sameTitle("the boys", "The Boys Presents: Diabolical"))
    }

    @Test("Only your site's pages may open")
    func allowlist() {
        let site = "https://www.netflix.com"
        #expect(Watch.allows(Watch.url(for: "Dark", site: site)!, site: site))
        #expect(!Watch.allows("https://www.hotstar.com/in/explore?search_query=x", site: site))
        let other = "https://www.mxplayer.in"
        #expect(Watch.allows(Watch.url(for: "Dark", site: other)!, site: other))
        #expect(!Watch.allows("https://duckduckgo.com/?q=%5Csite%3Aevil.com%20x", site: site))
        #expect(!Watch.allows("https://evil.com", site: nil))
        let search = "https://www.justwatch.com/in/search?q={title}"
        #expect(Watch.allows("https://www.justwatch.com/in/search?q=Dark", site: search))
        #expect(!Watch.allows("https://www.justwatch.com.evil.com/in/search?q=x", site: search))
    }
}

@Suite("Commands list")
struct CommandsListTests {
    @Test("Every listed phrase is a real command, not a chat")
    func everyPhraseRoutes() {
        for group in Commands.groups {
            for command in group.commands where command.routed {
                let intent = Router.route(command.say)
                if case .chat = intent { Issue.record("\"\(command.say)\" is listed but routes to chat") }
            }
        }
    }

    @Test("Listed phrases do what their group says")
    func groupsMatch() {
        for command in Commands.groups.first { $0.title == "Music" }!.commands {
            switch Router.route(command.say) {
            case .music, .musicControl: break
            default: Issue.record("\"\(command.say)\" isn't a music command")
            }
        }
        #expect(Router.route("What can you do?") == .help && Router.route("kya kya kar sakte ho") == .help && Router.route("help") == .help)
        #expect(Router.route("help me fix this") != .help)
    }
}

@Suite("Wake word in the middle of talk")
struct MidwayWakeTests {
    @Test("A greeting plus Nova, just said, wakes; the command is what follows")
    func midway() {
        let m = WakeWordMatcher()
        #expect(m.matchMidway("Ask Claude hey Jemina hey Jemina hey Nova", within: 6)?.command == "")
        #expect(m.matchMidway("so I was saying hey Nova ask Claude what a monad is")?.command == "ask Claude what a monad is")
        #expect(m.matchMidway("ok so hey nova, hey Nova, play some Drake")?.command == "play some Drake")
        #expect(m.matchMidway("He nova ask Claude")?.command == "ask Claude")
    }

    @Test("Talking about Nova, or an old mention, doesn't wake")
    func noFalseWake() {
        let m = WakeWordMatcher()
        #expect(m.matchMidway("I'm building Nova and it plays music", within: 6) == nil)
        #expect(m.matchMidway("hey Nova was cool and then we went for lunch and watched a movie later", within: 6) == nil)
        #expect(m.matchMidway("Nova", within: 6) == nil)
    }

    @Test("The listener wakes mid-sentence and drops the talk before it")
    func listener() {
        var listener = CommandListener(config: .init(sources: ["en"]))
        func live(_ text: String, at time: Double) -> TranscriptEvent {
            TranscriptEvent(source: "en", text: text, isFinal: false, confidence: nil, time: time, pieces: nil, lag: 0)
        }
        #expect(listener.handle(live("Ask Claude hey Jemina hey", at: 1)) == nil)
        #expect(listener.handle(live("Ask Claude hey Jemina hey Nova", at: 2)) == .wake)
        #expect(listener.handle(live("Ask Claude hey Jemina hey Nova ask Claude what a monad is", at: 3)) == .partial("ask Claude what a monad is"))
    }

    @Test("Whisper's clip starts at the greeting before Nova")
    func clipStart() {
        let pieces = [TimedText("Ask ", start: 0, end: 0.4), TimedText("Claude ", start: 0.4, end: 0.9), TimedText("hey ", start: 3.0, end: 3.2),
                      TimedText("Nova ", start: 3.2, end: 3.6), TimedText("ask ", start: 3.8, end: 4.0)]
        #expect(CommandListener.wakeStart(in: pieces) == 3.0)
    }
}

@Suite struct CleanWrittenTests {
    @Test func stripsThinkingAndQuotes() {
        #expect(Assistant.cleanWritten("<think>\nhmm\n</think>\n\n\"Haan, aa raha hu\"") == "Haan, aa raha hu")
        #expect(Assistant.cleanWritten("  Nah, I'm busy ") == "Nah, I'm busy")
        #expect(Assistant.cleanWritten("Reply: haan bhej raha hu") == "haan bhej raha hu")
        #expect(Assistant.cleanWritten("\"") == "\"")
    }
}
