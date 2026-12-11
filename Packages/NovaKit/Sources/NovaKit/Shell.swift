import Foundation

/// Runs shell commands, but only ones on the allowlist. CONTRIBUTING.md: shell commands run only
/// from the allowlist; anything that kills, writes or deletes also goes through wink first
/// (the caller's job: see `Assistant`).
public enum Shell {
    /// Each entry: the executable and a check on its arguments.
    static let allowlist: [String: @Sendable ([String]) -> Bool] = [
        "/usr/sbin/lsof": { $0.count == 4 && $0[0] == "-nP" && $0[1].wholeMatch(of: #/-iTCP:\d{1,5}/#) != nil && $0[2] == "-sTCP:LISTEN" && $0[3] == "-Fpc" },
        // Running programs' paths, to tell when you're playing a game (Games.playing).
        "/bin/ps": { $0 == ["-axo", "comm="] },
        // Ollama, started for code help when it isn't running (Ollama.isReady); stopped when Nova quits.
        "/opt/homebrew/bin/ollama": { $0 == ["serve"] },
        "/usr/local/bin/ollama": { $0 == ["serve"] },
        "/bin/kill": { $0.count == 1 && $0[0].wholeMatch(of: /[1-9]\d*/) != nil },
        // A game shortcut in a CrossOver bottle, when its launcher app is gone (Games.wineStart).
        Games.wine: { $0.count == 4 && $0[0] == "--bottle" && $0[1].wholeMatch(of: /[\w .-]+/) != nil && $0[2] == "--start"
            && $0[3].wholeMatch(of: #/C:/users/crossover/AppData/Roaming/Microsoft/Windows/Start Menu/[^/\\]+\.lnk/#) != nil && !$0[3].contains("..") },
        // VS Code's diff of a fix: a backup Nova kept in Caches/Nova/fixes against the file it wrote (Assistant.fix).
        vscode: { $0.count == 4 && $0[0] == "--reuse-window" && $0[1] == "--diff" && $0[2].hasPrefix(fixes) && $0[3].hasPrefix("/")
            && !$0[2...].contains { $0.contains("/../") } },
        "/usr/bin/open": { args in
            // An app or game bundle on this Mac or a connected drive (Games).
            if args.count == 2, args[0] == "-a" { return args[1].hasPrefix("/") && args[1].hasSuffix(".app") && !args[1].contains("/../") }
            // A search page, in your default browser.
            if args.count == 1 { return webPages.contains { args[0].hasPrefix($0) } || Watch.allows(args[0], site: Watch.site) }
            // A Stremio title page only (by bundle id: the background service also claims stremio://).
            return args.count == 3 && args[0] == "-b" && args[1] == Stremio.bundleID
                && args[2].wholeMatch(of: #/stremio:///detail/(movie|series)/tt\d+/tt\d+(:\d+:\d+)?/#) != nil
        },
    ]

    /// VS Code's command line tool, inside the app.
    public static let vscode = "/Applications/Visual Studio Code.app/Contents/Resources/app/bin/code"
    static let fixes = FileManager.default.homeDirectoryForCurrentUser.path + "/Library/Caches/Nova/fixes/"

    /// The only web pages Nova opens.
    static let webPages = ["https://www.google.com/search?q=", "https://github.com/search?q=",
                           "https://developer.apple.com/search/?q=", "https://devdocs.io/#q="]

    public static func isAllowed(_ executable: String, _ args: [String]) -> Bool {
        allowlist[executable]?(args) ?? false
    }

    public struct NotAllowed: Error, CustomStringConvertible {
        public let command: String
        public var description: String { "not on the allowlist: \(command)" }
    }

    /// Stdout of the command, or nil if it didn't finish within `seconds`.
    public static func run(_ executable: String, _ args: [String], seconds: Double = 5) async throws -> String? {
        guard isAllowed(executable, args) else {
            throw NotAllowed(command: ([executable] + args).joined(separator: " "))
        }
        return await withDeadline(seconds: seconds) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: executable)
            process.arguments = args
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = FileHandle.nullDevice
            try process.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return String(decoding: data, as: UTF8.self)
        }
    }

    /// The listener on a TCP port: (pid, command name), from `lsof -Fpc` output (`p123\ncnode\n`).
    public static func parseListener(_ lsofOutput: String) -> (pid: Int, name: String)? {
        var pid: Int?
        for line in lsofOutput.split(separator: "\n") {
            if line.first == "p" { pid = Int(line.dropFirst()) }
            if line.first == "c", let pid { return (pid, String(line.dropFirst())) }
        }
        return nil
    }
}
