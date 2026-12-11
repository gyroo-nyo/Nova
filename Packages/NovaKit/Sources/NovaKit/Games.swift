import Foundation

/// "Open Titanfall", "play Dying Light", "Zen kholo": games and apps already on this Mac.
/// Games come first (CrossOver launchers, Mac Steam games, Mac games in the Games category,
/// on this Mac or a connected drive); any other app is the fallback.
public enum Games {
    public struct App: Equatable, Sendable {
        /// What Nova says ("Titanfall 2"), every name it answers to, and the .app to open.
        public var title: String, names: [String], url: URL
        public var isGame: Bool, source: String
    }

    // MARK: Matching

    /// An app whose whole name you said ("steam" is Steam, though a game's folder mentions it),
    /// else the game you named, else any app you named.
    public static func match(_ said: String, in apps: [App]) -> App? {
        let said = codes(said)
        let heard = Fuzzy.words(said).joined()
        if !heard.isEmpty, let exact = apps.first(where: { Fuzzy.words($0.title).joined() == heard }) { return exact }
        func best(_ pool: [App]) -> App? {
            let pairs = pool.flatMap { app in app.names.map { (app, $0) } }
            return Fuzzy.best(said, pairs, name: \.1)?.0
        }
        return best(apps.filter(\.isGame)) ?? best(apps.filter { !$0.isGame })
    }

    /// Spelled-out codes come back together: "P three R" → "p3r", "witcher three" → "witcher 3".
    static func codes(_ said: String) -> String {
        let digits = ["zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten"]
        let tokens = said.lowercased().split(separator: " ").map { digits.firstIndex(of: String($0)).map(String.init) ?? String($0) }
        var out: [String] = []
        for (i, t) in tokens.enumerated() {
            // Runs of single letters/digits are one code ("p 3 r"); "gta 5" stays apart.
            if t.count == 1, i > 0, tokens[i - 1].count == 1 { out[out.count - 1] += t } else { out.append(t) }
        }
        return out.joined(separator: " ")
    }

    /// How a file name is said: "DyingLightGame_x64_rwdi" → "Dying Light Game x64 rwdi",
    /// "APlagueTaleInnocence" → "A Plague Tale Innocence", "Yakuza0" → "Yakuza 0".
    public static func spoken(_ name: String) -> String {
        var s = name.replacingOccurrences(of: #"\.(app|exe|lnk)$"#, with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: #"[_\-.]+"#, with: " ", options: .regularExpression)
        s = s.replacingOccurrences(of: #"([a-z0-9])([A-Z])"#, with: "$1 $2", options: .regularExpression)
        s = s.replacingOccurrences(of: #"([A-Z])([A-Z][a-z])"#, with: "$1 $2", options: .regularExpression)
        s = s.replacingOccurrences(of: #"([A-Za-z])([0-9])"#, with: "$1 $2", options: .regularExpression)
        return s.split(separator: " ").joined(separator: " ")
    }

    /// The folders a Windows shortcut points into, as names: `C:\…\Titanfall 2\Titanfall2.exe`
    /// gives "Titanfall 2" and "Titanfall 2" (from the exe). Install folders carry the real name
    /// when the exe doesn't ("mgsvtpp.exe" sits in "Metal Gear Solid V - The Phantom Pain").
    public static func shortcutNames(_ lnk: Data) -> [String] {
        let text = String(decoding: lnk.map { $0 == 0 ? 0x0A : $0 }, as: UTF8.self)
        guard let path = text.firstMatch(of: #/[A-Za-z]:\\[^\n]*?\.exe/#.ignoresCase())?.0 else { return [] }
        let generic: Set = ["users", "public", "game", "games", "program files", "program files (x86)", "binaries", "win64", "win32", "bin", "x64", "steamapps", "common", "steam", "game"]
        return path.split(separator: "\\").dropFirst()
            .map { clean(String($0)) }.filter { !$0.isEmpty && !generic.contains($0.lowercased()) }
            .reversed().map(spoken)
    }

    /// Folder names carry download tags: a web address, "Build 8879120", "(1)". None are the name.
    static func clean(_ folder: String) -> String {
        folder
            .replacingOccurrences(of: #"[-_ ]*[A-Za-z0-9]+\.(com|net|org|io|to|cc)\b"#, with: "", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: #"[-_ ]*(Build|v)[-_ ]?\d[\w.]*"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\(\d+\)|~\w+"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }

    /// A name worth showing: real words, not a code like "P 3 R" or "DL 2 B 23654647".
    static func readable(_ name: String) -> Bool {
        name.contains(" ") && !Fuzzy.words(name).isEmpty && name.firstMatch(of: /\d{4,}/) == nil
            && name.split(separator: " ").filter { $0.count == 1 && $0.first!.isLetter }.count <= 1
    }

    /// Whether a game is running, from `ps -axo comm=`: a Mac game's executable, or a Windows
    /// .exe under CrossOver (Wine shows those as `C:\…\P3R.exe`) that isn't Windows or a helper.
    public static func playing(_ ps: String, macGames: [String]) -> Bool {
        let helpers = ["steam.exe", "steamservice.exe", "steamerrorreporter.exe", "crash", "helper", "overlay", "setup", "install", "redist", "update"]
        return ps.split(separator: "\n").contains { line in
            let path = line.trimmingCharacters(in: .whitespaces)
            if macGames.contains(where: { path.hasPrefix($0 + "/") }) { return true }
            guard path.wholeMatch(of: #/[A-Za-z]:\\.+\.exe/#.ignoresCase()) != nil else { return false }
            let low = path.lowercased(), name = low.split(separator: "\\").last.map(String.init) ?? low
            return !low.contains(#"\windows\"#) && !helpers.contains { name.contains($0) }
        }
    }

    // MARK: What's installed

    public static func installed() -> [App] {
        let fm = FileManager.default, home = fm.homeDirectoryForCurrentUser
        var apps: [App] = []
        var seen: Set<String> = []
        func add(_ url: URL, title: String, names: [String], isGame: Bool, source: String) {
            guard seen.insert(title.lowercased()).inserted else { return }
            apps.append(App(title: title, names: [title] + names, url: url, isGame: isGame, source: source))
        }

        // CrossOver: launchers in ~/Applications/CrossOver, named from each bottle's shortcuts.
        let shortcuts = crossOverShortcuts(home: home)
        func addCrossOver(_ url: URL, file: String) {
            let bare = file.replacingOccurrences(of: #" \((Steam|Steam-\d+)\)$"#, with: "", options: .regularExpression)
            let names = shortcuts[file.lowercased()] ?? []
            // An install folder's name reads best ("Mad Max", not "AVA Main"); else the file name as is ("P3R").
            let title = names.dropFirst().first(where: readable) ?? names.first.flatMap { readable($0) ? $0 : nil } ?? bare
            add(url, title: title, names: names + [spoken(bare), bare], isGame: true, source: "crossover")
        }
        var launchers: Set<String> = []
        for url in bundles(in: home.appending(path: "Applications/CrossOver"), depth: 2) {
            let file = url.deletingPathExtension().lastPathComponent
            guard !skipsCrossOver(file) else { continue }
            launchers.insert(file.lowercased())
            addCrossOver(url, file: file)
        }
        // CrossOver deletes its launchers whenever the bottles' drive drops out, and makes them again
        // only when it runs. The bottle's own Start Menu shortcut stays, so it's the fallback.
        for lnk in bottleShortcuts(home: home) {
            let file = lnk.deletingPathExtension().lastPathComponent
            guard !skipsCrossOver(file), !launchers.contains(file.lowercased()) else { continue }
            addCrossOver(lnk, file: file)
        }

        // Mac Steam games: steamapps/common/<Game>/…/*.app, named by their folder.
        let common = home.appending(path: "Library/Application Support/Steam/steamapps/common")
        for folder in (try? fm.contentsOfDirectory(at: common, includingPropertiesForKeys: nil)) ?? [] {
            if let app = bundles(in: folder, depth: 3).first {
                // Named by the folder only: the app file can be "dontstarve_steam", and "steam" means Steam.
                add(app, title: folder.lastPathComponent, names: [], isGame: true, source: "steam")
            }
        }

        // Mac apps on this Mac and connected drives; the Games category counts as a game.
        var places = [URL(fileURLWithPath: "/Applications"), home.appending(path: "Applications"), URL(fileURLWithPath: "/System/Applications")]
        for volume in (try? fm.contentsOfDirectory(at: URL(fileURLWithPath: "/Volumes"), includingPropertiesForKeys: nil)) ?? []
        where volume.path != "/Volumes/Macintosh HD" {
            places += [volume.appending(path: "Applications"), volume]
        }
        for url in places.flatMap({ bundles(in: $0, depth: 1) }) {
            let info = Bundle(url: url)?.infoDictionary
            let title = (info?["CFBundleDisplayName"] as? String) ?? (info?["CFBundleName"] as? String) ?? url.deletingPathExtension().lastPathComponent
            let isGame = (info?["LSApplicationCategoryType"] as? String)?.contains("games") == true
            add(url, title: title, names: [spoken(url.lastPathComponent)], isGame: isGame, source: isGame ? "mac game" : "app")
        }
        return apps
    }

    /// The Steam clients themselves and helper/backup launchers aren't games.
    static func skipsCrossOver(_ file: String) -> Bool {
        file.hasPrefix("Steam (") || file.hasPrefix("Steam Support") || file.hasSuffix(".original")
            || file.hasPrefix("._") || file.lowercased().contains("steamloader")
    }

    static func bottles(home: URL) -> URL {
        // Often a link to an external drive, and listing a link fails unless it's resolved.
        home.appending(path: "Library/Application Support/CrossOver/Bottles").resolvingSymlinksInPath()
    }

    /// CrossOver keeps its bottles somewhere (often an external drive) that isn't there right now.
    public static func bottlesMissing(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> Bool {
        let link = home.appending(path: "Library/Application Support/CrossOver/Bottles")
        let isLink = (try? FileManager.default.destinationOfSymbolicLink(atPath: link.path)) != nil
        return isLink && !FileManager.default.fileExists(atPath: bottles(home: home).path)
    }

    static let startMenu = "drive_c/users/crossover/AppData/Roaming/Microsoft/Windows/Start Menu"

    /// The game shortcuts at the top of every bottle's Start Menu (what CrossOver's launchers open).
    static func bottleShortcuts(home: URL) -> [URL] {
        let fm = FileManager.default
        return ((try? fm.contentsOfDirectory(at: bottles(home: home), includingPropertiesForKeys: nil)) ?? []).flatMap { bottle in
            ((try? fm.contentsOfDirectory(at: bottle.appending(path: startMenu), includingPropertiesForKeys: nil)) ?? [])
                .filter { $0.pathExtension.lowercased() == "lnk" && !$0.lastPathComponent.hasPrefix("._") }
        }
    }

    public static let wine = "/Applications/CrossOver.app/Contents/SharedSupport/CrossOver/bin/wine"

    /// Arguments for CrossOver's `wine` to start a bottle's Start Menu shortcut, the way its launcher would.
    public static func wineStart(_ lnk: URL) -> [String]? {
        let parts = lnk.pathComponents
        guard let at = parts.lastIndex(of: "drive_c"), at > 0 else { return nil }
        return ["--bottle", parts[at - 1], "--start", "C:/users/crossover/AppData/Roaming/Microsoft/Windows/Start Menu/" + lnk.lastPathComponent]
    }

    /// Shortcut names per launcher, from every bottle's Start Menu (lowercased file name → names).
    static func crossOverShortcuts(home: URL) -> [String: [String]] {
        let fm = FileManager.default
        let bottles = bottles(home: home)
        var names: [String: [String]] = [:]
        for bottle in (try? fm.contentsOfDirectory(at: bottles, includingPropertiesForKeys: nil)) ?? [] {
            let menu = bottle.appending(path: startMenu)
            guard let walker = fm.enumerator(at: menu, includingPropertiesForKeys: nil) else { continue }
            for case let file as URL in walker where file.pathExtension.lowercased() == "lnk" {
                guard let data = try? Data(contentsOf: file) else { continue }
                names[file.deletingPathExtension().lastPathComponent.lowercased(), default: []] += shortcutNames(data)
            }
        }
        return names
    }

    /// .app bundles under `folder`, not looking inside bundles, at most `depth` levels down.
    static func bundles(in folder: URL, depth: Int) -> [URL] {
        guard depth > 0, let items = try? FileManager.default.contentsOfDirectory(at: folder.resolvingSymlinksInPath(), includingPropertiesForKeys: [.isDirectoryKey], options: .skipsHiddenFiles) else { return [] }
        return items.flatMap { item -> [URL] in
            if item.pathExtension == "app" { return [item] }
            let isDir = (try? item.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            return isDir ? bundles(in: item, depth: depth - 1) : []
        }
    }
}
