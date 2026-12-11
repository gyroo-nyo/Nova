import Testing
@testable import NovaKit

@Suite("Leisure")
struct LeisureTests {
    func hold(_ process: String, _ type: String = "NoDisplaySleepAssertion") -> Leisure.Hold { .init(process: process, type: type) }

    @Test("Video players and browsers count while they keep the display awake; Discord and others don't")
    func watching() {
        for player in ["Stremio", "IINA", "VLC", "QuickTime Player", "zen", "Safari", "Google Chrome Helper", "com.apple.WebKit.GPU", "TV", "Arc"] {
            #expect(Leisure.watching([hold(player)]), "\(player)")
        }
        #expect(Leisure.watching([hold("Stremio", "PreventUserIdleDisplaySleep")]))
        #expect(!Leisure.watching([hold("Discord")])) // a call or a stream, not a movie
        #expect(!Leisure.watching([hold("Stremio", "PreventUserIdleSystemSleep")])) // music-style hold, display can sleep
        #expect(!Leisure.watching([hold("Settings"), hold("Activity Monitor")])) // "tv" isn't in "Activity"
        #expect(!Leisure.watching([]))
    }

    @Test("A browser counts only while it's in front: a reel in a background tab isn't a movie")
    func front() {
        let zen = [hold("zen")]
        #expect(Leisure.watching(zen, front: "Zen"))
        #expect(!Leisure.watching(zen, front: "Friday Night Funkin'"))
        #expect(Leisure.watching([hold("IINA")], front: "Friday Night Funkin'")) // a real player counts anywhere
        #expect(!Leisure.watching([hold("Stremio")], front: "Brave Browser")) // Stremio holds while paused/behind
        #expect(Leisure.watching([hold("Stremio")], front: "Stremio"))
        #expect(Leisure.detect(ps: "/usr/bin/zsh", macGames: [], holds: zen, front: "Code") == .studying) // coding, the browser video is behind
    }

    @Test("A game wins over a movie, and he only joins in when there's something to join")
    func detect() {
        let game = #"C:\users\Public\game\P3R\P3R\Binaries\Win64\P3R.exe"#
        let movie = [hold("Stremio")]
        #expect(Leisure.detect(ps: game, macGames: [], holds: movie) == .gaming)
        #expect(Leisure.detect(ps: "/usr/bin/zsh", macGames: [], holds: movie) == .watching)
        #expect(Leisure.detect(ps: "/usr/bin/zsh", macGames: [], holds: []) == nil)
        #expect(Leisure.detect(ps: "/usr/bin/zsh", macGames: [], holds: [], front: "Microsoft PowerPoint") == .studying)
        #expect(Leisure.detect(ps: "/usr/bin/zsh", macGames: [], holds: [hold("IINA")], front: "Code") == .watching) // a real player counts anywhere
        #expect(Leisure.detect(ps: "/usr/bin/zsh", macGames: [], holds: [], front: "Zen") == nil)
    }

    @Test("The pill widens for either, but only while idle")
    func widens() {
        let notch = NotchGeometry(width: 200, height: 32)
        #expect(PillLayout(state: .idle, content: .empty, notch: notch, leisure: true).shoulder == PillLayout.leisureShoulder)
        #expect(PillLayout(state: .listening, content: .empty, notch: notch, leisure: true).shoulder == PillLayout.listeningShoulder)
    }
}
