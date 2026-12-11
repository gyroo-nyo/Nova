import Foundation
import Testing
@testable import NovaKit

@Suite("Games")
struct GamesTests {
    @Test("File names become spoken names")
    func spoken() {
        #expect(Games.spoken("DyingLightGame_x64_rwdi") == "Dying Light Game x 64 rwdi")
        #expect(Games.spoken("APlagueTaleInnocence_x64.app") == "A Plague Tale Innocence x 64")
        #expect(Games.spoken("MilesMorales") == "Miles Morales")
        #expect(Games.spoken("Yakuza0") == "Yakuza 0")
    }

    @Test("A Windows shortcut's install folders give the real name")
    func shortcut() {
        var lnk = Data([0x4C, 0, 0, 0])
        lnk += Data(#"C:\users\Public\game\Some-Pack\Metal Gear Solid V - The Phantom Pain\mgsvtpp.exe"#.utf8) + Data([0])
        let names = Games.shortcutNames(lnk)
        #expect(names.first == "mgsvtpp")
        #expect(names.contains("Metal Gear Solid V The Phantom Pain"))
        #expect(Games.clean("Yakuza-0-SomeSite.com(1)") == "Yakuza-0")
        #expect(Games.clean("OMORI Build 8879120") == "OMORI")
        #expect(Games.readable("Titanfall 2") && !Games.readable("P 3 R") && !Games.readable("DL 2 B 23654647"))
    }

    @Test("A bottle's Start Menu shortcut starts through CrossOver's wine, and nothing else does")
    func wineStart() {
        let lnk = URL(fileURLWithPath: "/Volumes/hi/Bottles/Steam/drive_c/users/crossover/AppData/Roaming/Microsoft/Windows/Start Menu/P3R.lnk")
        let args = Games.wineStart(lnk)
        #expect(args == ["--bottle", "Steam", "--start", "C:/users/crossover/AppData/Roaming/Microsoft/Windows/Start Menu/P3R.lnk"])
        #expect(Shell.isAllowed(Games.wine, args ?? []))
        #expect(!Shell.isAllowed(Games.wine, ["--bottle", "Steam", "--start", "C:/windows/system32/cmd.exe"]))
        #expect(!Shell.isAllowed(Games.wine, ["--bottle", "Steam", "--start", "C:/users/crossover/AppData/Roaming/Microsoft/Windows/Start Menu/../x.lnk"]))
        #expect(!Shell.isAllowed(Games.wine, ["--bottle", "Steam", "--cx-app", "C:/users/crossover/AppData/Roaming/Microsoft/Windows/Start Menu/P3R.lnk"]))
        #expect(Games.skipsCrossOver("._P3R") && Games.skipsCrossOver("SmartSteamLoader_x64") && !Games.skipsCrossOver("P3R"))
    }

    @Test("A running game is spotted; Windows itself, Steam and helpers aren't games")
    func playing() {
        let idle = #"C:\windows\system32\winedevice.exe"# + "\n" + #"C:\Program Files (x86)\Steam\steam.exe"#
            + "\n" + #"C:\Program Files (x86)\Steam\bin\cef\steamwebhelper.exe"# + "\n/Applications/Zen.app/Contents/MacOS/zen"
        #expect(!Games.playing(idle, macGames: ["/Applications/Chess.app"]))
        #expect(Games.playing(idle + "\n" + #"C:\users\Public\game\P3R\P3R\Binaries\Win64\P3R.exe"#, macGames: []))
        #expect(Games.playing(idle + "\n/Applications/Chess.app/Contents/MacOS/Chess", macGames: ["/Applications/Chess.app"]))
        // Newer CrossOver: the game runs inside its launcher bundle, with no .exe line.
        let p3r = "/Users/me/Applications/CrossOver/P3R.app"
        #expect(Games.playing(idle + "\n" + p3r + "/Contents/MacOS/Menu Helper", macGames: [p3r]))
        #expect(Shell.isAllowed("/bin/ps", ["-axo", "comm="]) && !Shell.isAllowed("/bin/ps", ["aux"]))
        // Room for his TV and sofa only while he's idle; calling him shrinks it back as usual.
        let notch = NotchGeometry(width: 200, height: 32)
        #expect(PillLayout(state: .idle, content: .empty, notch: notch, leisure: true).shoulder == PillLayout.leisureShoulder)
        #expect(PillLayout(state: .listening, content: .empty, notch: notch, leisure: true).shoulder == PillLayout.listeningShoulder)
    }

    @Test("Spelled-out codes are put back together")
    func codes() {
        #expect(Games.codes("P three R") == "p3r")
        #expect(Games.codes("witcher three") == "witcher 3")
        #expect(Games.codes("gta 5") == "gta 5")
        let p3r = Games.App(title: "P3R", names: ["P3R"], url: URL(fileURLWithPath: "/p.app"), isGame: true, source: "crossover")
        #expect(Games.match("P three R", in: [p3r]) == p3r)
    }

    @Test("Games win over other apps, and names match loosely")
    func match() {
        let url = URL(fileURLWithPath: "/x.app")
        let apps = [
            Games.App(title: "Titanfall 2", names: ["Titanfall 2", "Titanfall2"], url: url, isGame: true, source: "crossover"),
            Games.App(title: "Metal Gear Solid V The Phantom Pain", names: ["Metal Gear Solid V The Phantom Pain", "mgsvtpp"], url: url, isGame: true, source: "crossover"),
            Games.App(title: "Zen", names: ["Zen"], url: url, isGame: false, source: "app"),
        ]
        #expect(Games.match("titanfall 2", in: apps)?.title == "Titanfall 2")
        #expect(Games.match("metal gear solid", in: apps)?.title == "Metal Gear Solid V The Phantom Pain")
        #expect(Games.match("zen", in: apps)?.title == "Zen")
        #expect(Games.match("photoshop", in: apps) == nil)
        let steam = Games.App(title: "Steam", names: ["Steam"], url: url, isGame: false, source: "app")
        let tagged = Games.App(title: "Dark Souls III", names: ["Dark Souls III Steam RIP"], url: url, isGame: true, source: "crossover")
        #expect(Games.match("steam", in: [tagged, steam])?.title == "Steam")
    }

    @Test("Open and kholo route to launch; only app bundles may be opened")
    func routing() {
        #expect(Router.route("open Titanfall 2") == .launch("titanfall 2"))
        #expect(Router.route("launch dying light") == .launch("dying light"))
        #expect(Router.route("Zen kholo") == .launch("zen"))
        #expect(Router.route("run the tests") == .tests)
        #expect(Shell.isAllowed("/usr/bin/open", ["-a", "/Users/me/Applications/CrossOver/Titanfall2.app"]))
        #expect(!Shell.isAllowed("/usr/bin/open", ["-a", "/tmp/evil.sh"]))
        #expect(!Shell.isAllowed("/usr/bin/open", ["-a", "relative.app"]))
    }
}
