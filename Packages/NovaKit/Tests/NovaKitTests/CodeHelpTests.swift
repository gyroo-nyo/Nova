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
        var front = ("com.microsoft.VSCode", "Code"), reply: String?, copies = 0
        func document(in bundleID: String) -> (url: URL, unsaved: Bool)? { bundleID == "com.microsoft.VSCode" ? doc : nil }
        func editorText(in bundleID: String) async -> String? { buffer }
        init(selection: String?, doc: (url: URL, unsaved: Bool)?) { (self.selection, self.doc) = (selection, doc) }
        func selectedText() async -> String? { selection }
        func captureFrontWindow() async -> Screenshot? { Screenshot(png: Data(), app: "Code", lines: ["error: value of optional type"]) }
        func paste(into bundleID: String, image: Data?, text: String, newChat: Bool) async -> Bool { true }
        func frontApp() -> (id: String, name: String)? { front }
        func frontDocument() -> (url: URL, unsaved: Bool)? { document(in: front.0) }
        func copyReply(from bundleID: String, code: Bool) async -> String? { copies += 1; return reply }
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

    /// Ollama when it isn't running yet: only code help may start it.
    struct StoppedCoder: CodeModel {
        var answer: String
        func isReady() async -> Bool { false }
        func ensureRunning() async -> Bool { true }
        func complete(_ prompt: String, system: String) async throws -> String { answer }
    }

    @Test("Code help starts the local model when it isn't running; Ollama's own probe never starts it")
    func codeHelpStartsModel() async {
        var copied = ""
        let assistant = Assistant(backend: Silent(), confirm: { _ in false }, copy: { copied = $0 }, desk: CodeDesk(selection: "print(user.name)", doc: nil),
                                  coder: StoppedCoder(answer: "user is optional here.\n\nUnwrap it with guard let."))
        _ = await assistant.handle("kya dikkat hai")
        #expect(copied.contains("guard let"))
        // Orphan cleanup only ever stops an Ollama binary.
        #expect(!Ollama.isOllama("/bin/zsh") && !Ollama.isOllama(""))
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

    @Test("Paste it swaps the function or line it fixes, instead of dropping it at the cursor")
    func replaceBlock() {
        let file = """
        // Shopping cart total, with a 10% discount over ₹1000.
        function cartTotal(items) {
          let total = 0;
          for (let i = 0; i <= items.length; i++) {
            total += items[i].price * items[i].qty;
          }
          if (total > 1000) {
            total = total * 0.1;
          }
          return total;
        }

        console.log(cartTotal([]));
        """
        // Claude's whole function (with its comment, unindented, extra line) replaces the old one once.
        let fixed = "// Shopping cart total, with a 10% discount over ₹1000.\nfunction cartTotal(items) {\n  let total = 0;\n  for (let i = 0; i < items.length; i++) {\n    total += items[i].price * items[i].qty;\n  }\n  if (total > 1000) {\n    total = total * 0.9;\n  }\n  // done\n  return total;\n}\n"
        let merged = CodeHelp.replaceBlock(fixed, in: file)
        #expect(merged == fixed + "\nconsole.log(cartTotal([]));")
        // One line: the line most like it, indentation kept.
        #expect(CodeHelp.replaceBlock("total = total * 0.9;", in: file)?.contains("\n    total = total * 0.9;\n") == true)
        // The inner block alone, at a different indent.
        let loop = "for (let i = 0; i <= items.length; i++) {\n  total += items[i].price;\n}"
        #expect(CodeHelp.replaceBlock(loop, in: file)?.contains("\n  for (let i = 0; i <= items.length; i++) {\n    total += items[i].price;\n  }\n  if") == true)
        // Python: the block is the deeper-indented lines.
        let py = "def f(x):\n    return x\n\nprint(f(1))"
        #expect(CodeHelp.replaceBlock("def f(x):\n    return x + 1", in: py) == "def f(x):\n    return x + 1\n\nprint(f(1))")
        // Can't tell where: the function twice, or nothing like it in the file.
        #expect(CodeHelp.replaceBlock(fixed, in: file + "\n" + file) == nil)
        #expect(CodeHelp.replaceBlock("const tax = 0.18;", in: file) == nil)
        #expect(CodeHelp.replaceBlock("function other() {\n  return 1;\n}", in: file) == nil)
        // Twice in the file: not pasted at the cursor either (that only adds a copy); new code is.
        #expect(CodeHelp.isAlreadyIn(fixed, file: file + "\n" + file))
        #expect(!CodeHelp.isAlreadyIn("function other() {\n  return 1;\n}", file: file))
    }

    @Test("Paste it from Claude's window swaps the fix into the editor's file, not at the cursor")
    func pasteItFromClaude() async throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "nova-cart-\(UUID().uuidString).js")
        let buggy = "// total\nfunction cartTotal(items) {\n  let total = 0;\n  for (let i = 0; i <= items.length; i++) {\n    total += items[i].price;\n  }\n  return total;\n}\n\nconsole.log(cartTotal([]));\n"
        try buggy.write(to: url, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: url) }
        let desk = CodeDesk(selection: nil, doc: (url, false))
        let assistant = Assistant(backend: Silent(), confirm: { _ in true }, copy: { _ in }, desk: desk)
        _ = await assistant.handle("send this error to Claude")
        desk.front = ("com.anthropic.claudefordesktop", "Claude") // Nova left you in Claude
        desk.reply = "function cartTotal(items) {\n  let total = 0;\n  for (let i = 0; i < items.length; i++) {\n    total += items[i].price;\n  }\n  return total;\n}"
        let (state, _) = await assistant.handle("paste it")
        #expect(state == .success)
        #expect(desk.typed.isEmpty) // nothing typed at the cursor
        #expect(try String(contentsOf: url, encoding: .utf8) == buggy.replacingOccurrences(of: "i <= items", with: "i < items"))
    }

    @Test("Paste it with the local model applies the answer's fixes, not its optional rewrite")
    func pasteItMerges() async throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "nova-cart-\(UUID().uuidString).js")
        let buggy = "function cartTotal(items) {\n  let total = 0;\n  for (let i = 0; i <= items.length; i++) {\n    total += items[i].price;\n  }\n  if (total > 1000) {\n    total = total * 0.1;\n  }\n  return total;\n}\n"
        try buggy.write(to: url, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: url) }
        let desk = CodeDesk(selection: nil, doc: (url, false))
        let edits = "<<<<<<< SEARCH\n  for (let i = 0; i <= items.length; i++) {\n=======\n  for (let i = 0; i < items.length; i++) {\n>>>>>>> REPLACE\n<<<<<<< SEARCH\n    total = total * 0.1;\n=======\n    total = total * 0.9;\n>>>>>>> REPLACE\nWhy: loop bound and discount."
        var asked = ""
        let assistant = Assistant(backend: Silent(), confirm: { asked = $0.reply ?? ""; return true }, copy: { _ in }, desk: desk, coder: FakeCoder(answer: edits))
        _ = await assistant.handle("send this error to Claude")
        desk.front = ("com.anthropic.claudefordesktop", "Claude")
        desk.reply = "Two bugs.\n```\ntotal = total * 0.9;\n```\nOptional:\n```\nlet total = items.reduce((s, i) => s + i.price, 0);\n```"
        let (state, _) = await assistant.handle("paste it")
        #expect(state == .success && asked.hasPrefix("Apply Claude's fix to"))
        #expect(try String(contentsOf: url, encoding: .utf8) == buggy.replacingOccurrences(of: "i <= items", with: "i < items").replacingOccurrences(of: "0.1", with: "0.9"))
        #expect(desk.typed.isEmpty)
        #expect(["beast it", "pay state", "pay date", "pastast it"].allSatisfy { Router.route($0) == .bringBack(code: true) })
    }

    static let cart = "// Shopping cart total, with a 10% discount over ₹1000.\nfunction cartTotal(items) {\n  let total = 0;\n  for (let i = 0; i <= items.length; i++) {\n    total += items[i].price * items[i].qty;\n  }\n  if (total > 1000) {\n    total = total * 0.1;\n  }\n  return total;\n}\n\nconsole.log(cartTotal([\n  { price: 499, qty: 2 },\n  { price: 150, qty: 1 },\n]));"
    static let fixedCart = cart.replacingOccurrences(of: "i <= items", with: "i < items").replacingOccurrences(of: "* 0.1", with: "* 0.9")
    static let claudeAnswer = """
        cart.js has two bugs.

        1. The loop runs one step too far, line 4
        ```
        for (let i = 0; i <= items.length; i++) {
        ```
        `<=` reads items[items.length], which is undefined, so `.price` crashes. Use `<`:
        ```
        for (let i = 0; i < items.length; i++) {
        ```

        2. The discount keeps 10% instead of taking 10% off, line 8
        ```
        total = total * 0.1;
        ```
        This sets the total to 10% of its value, which is a 90% discount. For a 10% discount you keep 90%:
        ```
        total = total * 0.9;
        ```

        After both fixes
        The cart adds up to 499×2 + 150 = ₹1148, so the output is 1033.2. I checked that number with Node.

        If you want shorter code that avoids the off-by-one mistake entirely, you can replace the loop with:
        ```
        let total = items.reduce((sum, item) => sum + item.price * item.qty, 0);
        ```

        cart.js has two bugs. Nothing in your project has been edited yet. Should I apply both fixes to cart.js?
        """

    @Test("The model's loose code blocks (the real reply, 2026-12-05) still land on the right lines")
    func looseBlocks() {
        let reply = "```js\nfor (let i = 0; i < items.length; i++) {   // line 4: < instead of <=\n```\n\n```js\ntotal = total * 0.9;                       // line 8: 0.9 instead of 0.1\n```\n\nWhy: The loop should stop before the length."
        #expect(CodeHelp.applyBlocks(reply, to: Self.cart) == Self.fixedCart)
        // With the stray line the earlier paste left at the bottom, the fixes still go to lines 4 and 8.
        let stray = "\nlet total = items.reduce((sum, item) => sum + item.price * item.qty, 0);"
        #expect(CodeHelp.applyBlocks(reply, to: Self.cart + stray) == Self.fixedCart + stray)
    }

    @Test("Live: the real local model applies Claude's answer to cart.js (NOVA_LIVE=1)",
          .enabled(if: ProcessInfo.processInfo.environment["NOVA_LIVE"] == "1"))
    func liveMerge() async throws {
        let file = CodeHelp.File(path: "/x/cart.js", text: Self.cart, inEditor: true)
        for run in 1...5 {
            let reply = try await Ollama().complete(CodeHelp.mergePrompt(file: file, answer: Self.claudeAnswer), system: CodeHelp.mergeSystem)
            let edits = CodeHelp.edits(in: reply)
            let merged = (edits.isEmpty ? nil : CodeHelp.apply(edits, to: file.text))
                ?? CodeHelp.wholeFile(in: reply, replacing: file.text) ?? CodeHelp.applyBlocks(reply, to: file.text)
            print("run \(run): \(merged == Self.fixedCart ? "OK" : "WRONG")\n\(reply)\n")
            #expect(merged == Self.fixedCart)
        }
    }

    actor CountingCoder: CodeModel {
        let answer: String
        var calls = 0
        init(answer: String) { self.answer = answer }
        func isReady() async -> Bool { true }
        func complete(_ prompt: String, system: String) async throws -> String { calls += 1; return answer }
    }

    @Test("Paste it merges with the local model then, on the file as it is now (nothing is worked out ahead)")
    func pasteItMergesAtPasteTime() async throws {
        let edits = "<<<<<<< SEARCH\n  for (let i = 0; i <= items.length; i++) {\n=======\n  for (let i = 0; i < items.length; i++) {\n>>>>>>> REPLACE\n<<<<<<< SEARCH\n    total = total * 0.1;\n=======\n    total = total * 0.9;\n>>>>>>> REPLACE"
        for changedSince in [false, true] {
            let url = FileManager.default.temporaryDirectory.appending(path: "nova-cart-\(UUID().uuidString).js")
            try Self.cart.write(to: url, atomically: true, encoding: .utf8)
            defer { try? FileManager.default.removeItem(at: url) }
            let desk = CodeDesk(selection: nil, doc: (url, false))
            desk.reply = Self.claudeAnswer
            let coder = CountingCoder(answer: edits)
            let assistant = Assistant(backend: Silent(), confirm: { _ in true }, copy: { _ in }, desk: desk, coder: coder)
            _ = await assistant.handle("send this error to Claude")
            #expect(await coder.calls == 0) // no model run just because an answer came in
            if changedSince { try (Self.cart + "\n// note").write(to: url, atomically: true, encoding: .utf8) }
            desk.front = ("com.anthropic.claudefordesktop", "Claude")
            desk.copies = 0
            let (state, _) = await assistant.handle("paste it")
            #expect(state == .success)
            let expected = changedSince ? Self.fixedCart + "\n// note" : Self.fixedCart
            #expect(try String(contentsOf: url, encoding: .utf8) == expected)
            #expect(desk.copies == 2)
            #expect(await coder.calls == 1)
        }
    }
}
