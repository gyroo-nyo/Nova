import Foundation
import Testing
@testable import NovaKit

@Suite("Code help")
@MainActor
struct CodeHelpTests {
    let file = "func load() {\n    let user = fetch()\n    print(user.name)\n}\n"

    @Test("SEARCH/REPLACE blocks are read and applied, loosely indented ones too")
    func edits() {
        let answer = """
            <<<<<<< SEARCH
            let user = fetch()
            =======
            let user = await fetch()
            >>>>>>> REPLACE
            Why: fetch is async.
            """
        let edits = CodeHelp.edits(in: answer)
        #expect(edits == [CodeHelp.Edit(search: "let user = fetch()", replace: "let user = await fetch()")])
        #expect(CodeHelp.apply(edits, to: file) == file.replacingOccurrences(of: "= fetch()", with: "= await fetch()"))
        #expect(CodeHelp.why(in: answer) == "fetch is async.")
        // A misquoted SEARCH applies nothing.
        #expect(CodeHelp.apply([.init(search: "let usr = fetch()", replace: "x")], to: file) == nil)
        // Indented differently from the file: the file's indent is kept.
        let loose = CodeHelp.apply([.init(search: "  let user = fetch()\n  print(user.name)", replace: "  guard let user = fetch() else { return }\n  print(user.name)")], to: file)
        #expect(loose == "func load() {\n    guard let user = fetch() else { return }\n    print(user.name)\n}\n")
    }

    @Test("A whole fixed file in a code block is taken too, but not a snippet")
    func wholeFile() {
        let file = "\n#include <iostream>\n\nint main() {\n    std::cout << 1;\n    return 0\n}\n"
        let answer = "```\n#include <iostream>\n\nint main() {\n    std::cout << 1;\n    return 0;\n}\n```\nWhy: Added a semicolon."
        let fixed = CodeHelp.wholeFile(in: answer, replacing: file)
        #expect(fixed == file.replacingOccurrences(of: "return 0\n", with: "return 0;\n"))
        #expect(CodeHelp.diff(from: file, to: fixed!) == ["−     return 0", "+     return 0;"])
        #expect(CodeHelp.wholeFile(in: "```\nreturn 0;\n```", replacing: file) == nil) // a snippet
        #expect(CodeHelp.nothingToFix(in: answer, changed: true) == nil)
    }

    @Test("Code that's already right is said so, not a failed fix")
    func nothingToFix() {
        #expect(CodeHelp.nothingToFix(in: "No fix: the semicolon is already there.", changed: false) == "the semicolon is already there.")
        #expect(CodeHelp.nothingToFix(in: "```\nint a;\n```\nWhy: The code was already correct.", changed: false) == "The code was already correct.")
        #expect(CodeHelp.nothingToFix(in: "<<<<<<< SEARCH\na\n=======\nb\n>>>>>>> REPLACE\nWhy: x", changed: true) == nil)
    }

    @Test("The notch gets the first line, without markdown")
    func headline() {
        #expect(CodeHelp.headline("\n**`main.swift:3`: user is nil.**\n\nMore here.") == "main.swift:3: user is nil.")
        #expect(CodeHelp.codeBlock(in: "Here:\n```swift\nlet a = 1\n```\nWhy: x") == "let a = 1")
    }

    @Test("The explain prompt carries the selection, numbered file and screen")
    func prompt() {
        let c = CodeHelp.Context(app: "Code", file: .init(path: "/p/a.swift", text: "let a = 1\nlet b = a +"), screen: ["error: expected expression"])
        let p = CodeHelp.explainPrompt(c)
        #expect(p.contains("a.swift") && p.contains("2  let b = a +") && p.contains("expected expression"))
    }

    struct FakeCoder: CodeModel {
        var answer: String
        func isReady() async -> Bool { true }
        func complete(_ prompt: String, system: String) async throws -> String { answer }
    }

    @MainActor
    final class CodeDesk: Desk {
        var selection: String?
        var doc: (url: URL, unsaved: Bool)?
        var typed: [(String, Bool)] = []
        var buffer: String?
        func editorText(in bundleID: String) async -> String? { buffer }
        init(selection: String?, doc: (url: URL, unsaved: Bool)?) { (self.selection, self.doc) = (selection, doc) }
        func selectedText() async -> String? { selection }
        func captureFrontWindow() async -> Screenshot? { Screenshot(png: Data(), app: "Code", lines: ["error: value of optional type"]) }
        func paste(into bundleID: String, image: Data?, text: String, newChat: Bool) async -> Bool { true }
        func frontApp() -> (id: String, name: String)? { ("com.microsoft.VSCode", "Code") }
        func frontDocument() -> (url: URL, unsaved: Bool)? { doc }
        func copyReply(from bundleID: String, code: Bool) async -> String? { nil }
        func pasteText(_ text: String, into bundleID: String, replaceAll: Bool) async -> Bool { typed.append((text, replaceAll)); return true }
        func playPlaylist(_ name: String) async -> Bool { false }
        func playlists() async -> [String] { [] }
        func plays() async -> [(artist: String, count: Int)] { [] }
        func playSong(_ song: Music.Song, fromTop: Bool) async -> Bool { false }
        func controlMusic(_ command: String) async {}
        func nowPlaying() async -> (title: String, artist: String, album: String)? { nil }
    }

    struct Silent: ModelBackend { func reply(to text: String, history: [String]) async throws -> String { "" } }

    @Test("Kya dikkat hai: one line in the notch, the whole answer copied")
    func explain() async {
        var copied = ""
        let desk = CodeDesk(selection: "print(user.name)", doc: nil)
        let assistant = Assistant(backend: Silent(), confirm: { _ in false }, copy: { copied = $0 }, desk: desk,
                                  coder: FakeCoder(answer: "user is optional here.\n\nUnwrap it with guard let."))
        let (state, content) = await assistant.handle("kya dikkat hai")
        #expect(state == .speaking && content.reply == "user is optional here.")
        #expect(copied.contains("guard let"))
    }

    @Test("Fix this: the file is changed only after ⏎, and saved with a backup")
    func fixFile() async throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "nova-fix-\(UUID()).swift")
        try file.write(to: url, atomically: true, encoding: .utf8)
        let answer = "<<<<<<< SEARCH\n    let user = fetch()\n=======\n    let user = await fetch()\n>>>>>>> REPLACE\nWhy: fetch is async."
        var asked: HUDContent?
        let desk = CodeDesk(selection: nil, doc: (url, false))
        let no = Assistant(backend: Silent(), confirm: { asked = $0; return false }, copy: { _ in }, desk: desk, coder: FakeCoder(answer: answer))
        _ = await no.handle("fix this")
        #expect(asked?.output.contains("+     let user = await fetch()") == true)
        #expect(try String(contentsOf: url, encoding: .utf8) == file) // esc: untouched

        let yes = Assistant(backend: Silent(), confirm: { _ in true }, copy: { _ in }, desk: desk, coder: FakeCoder(answer: answer))
        let (state, _) = await yes.handle("fix this")
        #expect(state == .success)
        #expect(try String(contentsOf: url, encoding: .utf8).contains("await fetch()"))

        // Unsaved changes in the editor: it asks you to save first instead of overwriting them.
        desk.doc = (url, true)
        let (_, content) = await yes.handle("fix this")
        #expect(content.reply?.contains("Save the file first") == true)
    }

    @Test("Fix this on a never-saved file reads the editor and types the fix back in")
    func fixUntitled() async {
        let desk = CodeDesk(selection: nil, doc: nil)
        desk.buffer = "int main() {\n    return 0\n}"
        let assistant = Assistant(backend: Silent(), confirm: { _ in true }, copy: { _ in }, desk: desk,
                                  coder: FakeCoder(answer: "<<<<<<< SEARCH\n    return 0\n=======\n    return 0;\n>>>>>>> REPLACE\nWhy: missing semicolon."))
        let (state, content) = await assistant.handle("fix the code")
        #expect(state == .success && content.meta == "⌘Z undoes it")
        #expect(desk.typed.first?.0 == "int main() {\n    return 0;\n}" && desk.typed.first?.1 == true)
    }

    @Test("Fix this on a selection types the fixed code over it")
    func fixSelection() async {
        let desk = CodeDesk(selection: "print(user.name)", doc: nil)
        let assistant = Assistant(backend: Silent(), confirm: { _ in true }, copy: { _ in }, desk: desk,
                                  coder: FakeCoder(answer: "```swift\nprint(user?.name ?? \"\")\n```\nWhy: user can be nil."))
        let (state, _) = await assistant.handle("fix this")
        #expect(state == .success)
        #expect(desk.typed.first?.0 == "print(user?.name ?? \"\")" && desk.typed.first?.1 == false)
    }
}
