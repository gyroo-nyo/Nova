import Foundation
import Testing
@testable import NovaKit

@Suite("Claude Code watch")
struct ClaudeWatchTests {
    let theirs: [String: Any] = ["model": "opus", "hooks": ["Stop": [["hooks": [["type": "command", "command": "say done"]]]]]]

    @Test("Installs after the user's own hooks, and removing leaves only theirs")
    func roundTrip() throws {
        let installed = ClaudeWatch.installing(theirs)
        #expect(ClaudeWatch.isInstalled(installed))
        #expect(!ClaudeWatch.isInstalled(theirs))
        let stop = (installed["hooks"] as! [String: Any])["Stop"] as! [[String: Any]]
        #expect(stop.count == 2) // theirs first, ours after
        #expect(ClaudeWatch.installing(installed)["hooks"].map { NSDictionary(dictionary: $0 as! [String: Any]) } == NSDictionary(dictionary: installed["hooks"] as! [String: Any]))
        let removed = ClaudeWatch.removing(installed)
        #expect(NSDictionary(dictionary: removed) == NSDictionary(dictionary: theirs))
        #expect(ClaudeWatch.removing(ClaudeWatch.installing([:])).isEmpty)
    }

    func event(_ json: String) throws -> ClaudeWatch.Event {
        try JSONDecoder().decode(ClaudeWatch.Event.self, from: Data(json.utf8))
    }

    @Test("Says done only after a long turn, and when Claude asks for permission")
    func announces() throws {
        let stop = try event(#"{"hook_event_name":"Stop","session_id":"a","cwd":"/Users/x/GYROO","stop_hook_active":false}"#)
        let now = Date()
        #expect(ClaudeWatch.announcement(for: stop, turnStarted: now - 5, now: now) == nil)
        #expect(ClaudeWatch.announcement(for: stop, turnStarted: nil, now: now) == nil)
        #expect(ClaudeWatch.announcement(for: stop, turnStarted: now - 60, now: now)?.1.reply == "Claude's done in GYROO.")
        let ask = try event(#"{"hook_event_name":"Notification","session_id":"a","cwd":"/p/app","message":"Claude needs your permission to use Bash","notification_type":"permission_prompt"}"#)
        #expect(ClaudeWatch.announcement(for: ask, turnStarted: nil)?.1.output == ["Claude needs your permission to use Bash"])
        let idle = try event(#"{"hook_event_name":"Notification","session_id":"a","message":"waiting","notification_type":"idle_prompt"}"#)
        #expect(ClaudeWatch.announcement(for: idle, turnStarted: nil) == nil)
    }

    @Test("The hook never fails and writes one file per event")
    func hookCommand() throws {
        let home = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        task.arguments = ["-c", ClaudeWatch.command]
        task.environment = ["HOME": home.path]
        let input = Pipe()
        task.standardInput = input
        try task.run()
        input.fileHandleForWriting.write(Data(#"{"hook_event_name":"Stop"}"#.utf8))
        try input.fileHandleForWriting.close()
        task.waitUntilExit()
        #expect(task.terminationStatus == 0)
        let files = try FileManager.default.contentsOfDirectory(atPath: home.appending(path: "Library/Application Support/Nova/claude").path)
        #expect(files.count == 1 && files[0].hasSuffix(".json"))
        try? FileManager.default.removeItem(at: home)
    }
}
