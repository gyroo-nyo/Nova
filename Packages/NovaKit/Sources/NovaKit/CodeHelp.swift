import Foundation

/// "Kya dikkat hai?" and "fix this": what Nova shows the local code model, and how its fixes
/// are read back and applied. Context comes in this order: what you selected, then the file
/// open in your editor, then the text read off the front window (an error in a terminal, say).
public enum CodeHelp {
    public struct Context: Sendable {
        public var app: String
        public var selection: String?
        public var file: File?
        public var screen: [String]

        public init(app: String, selection: String? = nil, file: File? = nil, screen: [String] = []) {
            (self.app, self.selection, self.file, self.screen) = (app, selection, file, screen)
        }

        public var isEmpty: Bool { selection == nil && file == nil && screen.isEmpty }
    }

    public struct File: Sendable, Equatable {
        public var path: String, text: String
        /// Read from the editor, not the disk (unsaved or never saved): a fix is typed back in there.
        public var inEditor: Bool
        public init(path: String, text: String, inEditor: Bool = false) { (self.path, self.text, self.inEditor) = (path, text, inEditor) }
        public var name: String { path.isEmpty ? "the open file" : (path as NSString).lastPathComponent }
    }

    /// The most of a file or screen the model sees (its window is 8K tokens; ~3 chars a token).
    static let fileLimit = 12_000, screenLimit = 3_000

    // MARK: Explain

    public static let explainSystem = """
        You are Nova, a senior developer looking over someone's shoulder. Find the actual problem.
        Answer in plain English. First line: the problem in one short sentence, naming file:line \
        when you can (example: "session.ts:42: user can be undefined here; the fetch has no await."). \
        Then a blank line and a short explanation with the fix. No greetings, no markdown headings.
        The error text on screen may be old: check it against the code, and if the code is already \
        fixed, say so in the first line.
        """

    public static func explainPrompt(_ c: Context) -> String {
        var parts = ["The developer is in \(c.app) and asks: what's wrong here?"]
        if let s = c.selection { parts.append("They selected this:\n```\n\(s.prefix(fileLimit))\n```") }
        if let f = c.file { parts.append("The open file, \(f.name), with line numbers:\n```\n\(numbered(f.text))\n```") }
        if !c.screen.isEmpty { parts.append("Text on their screen (OCR, may hold the error):\n\(screen(c.screen))") }
        return parts.joined(separator: "\n\n")
    }

    /// The first line for the notch, the whole answer for the clipboard.
    public static func headline(_ answer: String) -> String {
        let line = answer.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty } ?? ""
        return line.replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "`", with: "")
    }

    // MARK: Fix

    public static let fixSystem = """
        You fix bugs. Make the smallest change that fixes the problem; keep the code's style.
        Reply with one or more edits in exactly this form and nothing else:
        <<<<<<< SEARCH
        exact lines copied from the file
        =======
        the lines to put there instead
        >>>>>>> REPLACE
        SEARCH must match the file exactly, whitespace included, and be just a few lines.
        Then one last line starting with "Why:" saying what you fixed in a short sentence.
        The error text on screen may be old: check it against the code. If the code is already \
        correct, reply with only one line: "No fix: " and why, in a short sentence.
        """

    /// "Paste it" with the local model: another AI's whole answer, applied to your file.
    public static let mergeSystem = """
        Another AI answered a question about the file below. Apply the fix it recommends to the file: \
        every change it says is needed, and nothing it calls optional or an alternative. Code it quotes \
        as the current or broken version is not a change.
        Reply with one or more edits in exactly this form and nothing else:
        <<<<<<< SEARCH
        exact lines copied from the file
        =======
        the lines to put there instead
        >>>>>>> REPLACE
        SEARCH must match the file exactly, whitespace included, and be just a few lines.
        Then one last line starting with "Why:" saying what changed in a short sentence.
        If the answer recommends no change to this file, reply with only one line: "No fix: " and why.
        """

    public static func mergePrompt(file: File, answer: String) -> String {
        "The file \(file.name):\n```\n\(file.text.prefix(fileLimit))\n```\n\nAnother AI's answer about it:\n\n\(answer.prefix(fileLimit))"
    }

    public static let fixSelectionSystem = """
        You fix bugs. Make the smallest change that fixes the problem; keep the code's style.
        Reply with the corrected code in one ``` block, the whole selection and nothing more, \
        then one line starting with "Why:" saying what you fixed in a short sentence.
        The error text on screen may be old: check it against the code. If the code is already \
        correct, reply with only one line: "No fix: " and why, in a short sentence.
        """

    public static func fixPrompt(_ c: Context) -> String {
        var parts: [String] = []
        if let s = c.selection { parts.append("Fix this code:\n```\n\(s.prefix(fileLimit))\n```") }
        if let f = c.file, c.selection == nil { parts.append("Fix the bug in \(f.name):\n```\n\(f.text.prefix(fileLimit))\n```") }
        if !c.screen.isEmpty { parts.append("Text on screen (OCR, may hold the error):\n\(screen(c.screen))") }
        return parts.joined(separator: "\n\n")
    }

    public struct Edit: Equatable, Sendable {
        public var search: String, replace: String
        public init(search: String, replace: String) { (self.search, self.replace) = (search, replace) }
    }

    /// The SEARCH/REPLACE blocks in the model's answer.
    public static func edits(in answer: String) -> [Edit] {
        let pattern = #/<{5,}\s*SEARCH\n(?<search>[\s\S]*?)\n?={5,}\n(?<replace>[\s\S]*?)\n?>{5,}\s*REPLACE/#
        return answer.matches(of: pattern).map { Edit(search: String($0.search), replace: String($0.replace)) }
    }

    /// The file with every edit made, or nil when a SEARCH isn't in it (the model misquoted it).
    /// An exact match first; else one that ignores trailing spaces and indentation, keeping the file's.
    public static func apply(_ edits: [Edit], to text: String) -> String? {
        guard !edits.isEmpty else { return nil }
        var out = text
        for edit in edits {
            if let range = out.range(of: edit.search), !edit.search.isEmpty {
                out.replaceSubrange(range, with: edit.replace)
                continue
            }
            var lines = out.components(separatedBy: "\n")
            let want = edit.search.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
            guard !want.allSatisfy(\.isEmpty), want.count <= lines.count,
                  let start = (0...(lines.count - want.count)).first(where: { i in
                      (0..<want.count).allSatisfy { lines[i + $0].trimmingCharacters(in: .whitespaces) == want[$0] }
                  }) else { return nil }
            // Re-indent the replacement by the difference between the file's indent and the model's.
            let fileIndent = lines[start].prefix { $0 == " " || $0 == "\t" }
            let modelIndent = edit.search.components(separatedBy: "\n")[0].prefix { $0 == " " || $0 == "\t" }
            let replacement = edit.replace.components(separatedBy: "\n").map { line in
                line.hasPrefix(modelIndent) ? String(fileIndent) + line.dropFirst(modelIndent.count) : line
            }
            lines.replaceSubrange(start..<(start + want.count), with: replacement)
            out = lines.joined(separator: "\n")
        }
        return out == text ? nil : out
    }

    /// The code in the answer's first ``` block (for a fixed selection).
    public static func codeBlock(in answer: String) -> String? {
        guard let match = answer.firstMatch(of: #/```[^\n]*\n(?<code>[\s\S]*?)\n?```/#) else { return nil }
        return String(match.code)
    }

    /// Why there's nothing to fix, when the model says the code is already right: its "No fix:"
    /// line, or a "Why:" with no change (it sometimes echoes the code unchanged).
    public static func nothingToFix(in answer: String, changed: Bool) -> String? {
        if let line = answer.split(separator: "\n").first(where: { $0.lowercased().hasPrefix("no fix") }) {
            return line.drop { $0 != ":" }.dropFirst().trimmingCharacters(in: .whitespaces)
        }
        return changed ? nil : why(in: answer)
    }

    /// The model's "Why:" line, if it gave one.
    public static func why(in answer: String) -> String? {
        answer.split(separator: "\n").last { $0.hasPrefix("Why:") }
            .map { $0.dropFirst(4).trimmingCharacters(in: .whitespaces) }
    }

    /// The answer's code block when it's the whole file fixed: about as long as the file (not a
    /// snippet or "rest unchanged"), mostly the same lines, and different. Blank lines at the
    /// file's start and end are kept as they were.
    public static func wholeFile(in answer: String, replacing original: String) -> String? {
        guard let code = codeBlock(in: answer) else { return nil }
        let old = original.trimmingCharacters(in: .whitespacesAndNewlines), new = code.trimmingCharacters(in: .whitespacesAndNewlines)
        let oldLines = old.components(separatedBy: "\n"), newLines = new.components(separatedBy: "\n")
        guard !old.isEmpty, new != old, Double(newLines.count) >= Double(oldLines.count) * 0.8,
              Double(Set(newLines).intersection(oldLines).count) >= Double(Set(oldLines).count) * 0.5,
              let range = original.range(of: old) else { return nil }
        return original.replacingCharacters(in: range, with: new)
    }

    /// The lines that change, as − and + lines, for the wink's preview.
    /// "Paste it" with a function, block or line out of your file: the file with the old one swapped
    /// for it, or nil when Nova can't tell which part it replaces (then it's pasted at the cursor).
    public static func replaceBlock(_ snippet: String, in file: String) -> String? {
        let trim = { (s: String) in s.trimmingCharacters(in: .whitespaces) }
        let isComment = { (s: String) in ["//", "#", "/*", "*", "--"].contains { trim(s).hasPrefix($0) } }
        let lines = file.components(separatedBy: "\n")
        let new = Array(snippet.components(separatedBy: "\n").drop { trim($0).isEmpty }.reversed().drop { trim($0).isEmpty }.reversed())
        guard let a = new.firstIndex(where: { !trim($0).isEmpty && !isComment($0) }) else { return nil }
        let anchor: Int, end: Int
        if new[a...].filter({ !trim($0).isEmpty }).count == 1 {
            // One line: the file line most like it (same start or end), if only one is.
            let scores = lines.map { similarity(trim($0), trim(new[a])) }
            guard let best = scores.max(), best >= 0.6, scores.filter({ $0 == best }).count == 1 else { return nil }
            (anchor, end) = (scores.firstIndex(of: best)!, scores.firstIndex(of: best)!)
        } else {
            // A block: its first line, found once in the file, to where that block ends there.
            let hits = lines.indices.filter { trim(lines[$0]) == trim(new[a]) }
            guard hits.count == 1, blockEnd(new, from: a) == new.count - 1, let e = blockEnd(lines, from: hits[0]) else { return nil }
            (anchor, end) = (hits[0], e)
        }
        // Comment lines above the answer's code replace the same lines in the file, when they're there.
        let above = new[..<a]
        let start = anchor >= above.count && zip(lines[(anchor - above.count)..<anchor], above).allSatisfy { trim($0) == trim($1) } ? anchor - above.count : anchor
        // Indented like the code it replaces.
        let pad = String(lines[anchor].prefix { $0 == " " || $0 == "\t" }), had = String(new[a].prefix { $0 == " " || $0 == "\t" })
        let fitted = new.map { $0.hasPrefix(had) ? pad + $0.dropFirst(had.count) : $0 }
        return (lines[..<start] + fitted + lines[(end + 1)...]).joined(separator: "\n")
    }

    /// The answer's first line of code is already in the file: pasting it at the cursor would only add a copy.
    public static func isAlreadyIn(_ snippet: String, file: String) -> Bool {
        let trim = { (s: String) in s.trimmingCharacters(in: .whitespaces) }
        guard let first = snippet.components(separatedBy: "\n").map(trim).first(where: { !$0.isEmpty && !["//", "#", "/*", "*", "--"].contains(where: $0.hasPrefix) }) else { return false }
        return file.components(separatedBy: "\n").contains { trim($0) == first }
    }

    /// The last line of the block that starts at `start`: braces matched, else (Python, YAML) the
    /// lines indented deeper. shortcut: braces inside strings or comments count too; parse if that bites.
    static func blockEnd(_ lines: [String], from start: Int) -> Int? {
        if lines[start].contains("{") {
            var depth = 0
            for i in start..<lines.count {
                depth += lines[i].filter { $0 == "{" }.count - lines[i].filter { $0 == "}" }.count
                if depth <= 0 { return i }
            }
            return nil
        }
        let indent = { (s: String) in s.prefix { $0 == " " || $0 == "\t" }.count }
        var end = start
        for i in (start + 1)..<lines.count where !lines[i].trimmingCharacters(in: .whitespaces).isEmpty {
            guard indent(lines[i]) > indent(lines[start]) else { break }
            end = i
        }
        return end
    }

    /// How alike two lines are: 1 minus the characters you'd change (edit distance) over the longer one.
    static func similarity(_ a: String, _ b: String) -> Double {
        guard !a.isEmpty, !b.isEmpty else { return 0 }
        let (a, b) = (Array(a), Array(b))
        var row = Array(0...b.count)
        for i in 1...a.count {
            var diagonal = row[0]
            row[0] = i
            for j in 1...b.count {
                let above = row[j]
                row[j] = a[i - 1] == b[j - 1] ? diagonal : min(diagonal, above, row[j - 1]) + 1
                diagonal = above
            }
        }
        return 1 - Double(row[b.count]) / Double(max(a.count, b.count))
    }

    /// The model's answer when it ignores the SEARCH/REPLACE form and just gives the fixed lines in
    /// code blocks (it did, 2026-12-05): each block swapped in for the code it fixes, or nil if any can't be.
    public static func applyBlocks(_ reply: String, to text: String) -> String? {
        let blocks = reply.matches(of: #/```[^\n]*\n(?<code>[\s\S]*?)\n?```/#).map { String($0.code) }
        guard !blocks.isEmpty else { return nil }
        var result = text
        for block in blocks {
            // Notes it tacked on ("// line 4: < instead of <=") aren't code: dropped unless the file has them.
            let lines = block.components(separatedBy: "\n").map { line -> String in
                guard let note = line.firstMatch(of: #/\s+(?://|#)[^"'`]*$/#)?.range, !text.contains(line[note].trimmingCharacters(in: .whitespaces)) else { return line }
                return String(line[..<note.lowerBound])
            }
            guard let next = replaceBlock(lines.joined(separator: "\n"), in: result) else { return nil }
            result = next
        }
        return result
    }

    public static func diff(from old: String, to new: String) -> [String] {
        let change = new.components(separatedBy: "\n").difference(from: old.components(separatedBy: "\n"))
        return change.removals.map { if case let .remove(_, line, _) = $0 { "− " + line } else { "" } }
            + change.insertions.map { if case let .insert(_, line, _) = $0 { "+ " + line } else { "" } }
    }

    // MARK: Helpers

    /// Keeps the file's old version in ~/Library/Caches/Nova/fixes; returns where (with ~), or nil.
    static func backup(_ file: File) -> String? {
        let dir = FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Caches/Nova/fixes")
        let stamp = Date.now.formatted(.iso8601.year().month().day().time(includingFractionalSeconds: false)).replacingOccurrences(of: ":", with: "")
        let url = dir.appending(path: "\(stamp)-\(file.name)")
        guard (try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)) != nil,
              (try? file.text.write(to: url, atomically: true, encoding: .utf8)) != nil else { return nil }
        return "~/Library/Caches/Nova/fixes/\(url.lastPathComponent)"
    }

    static func numbered(_ text: String) -> String {
        text.prefix(fileLimit).components(separatedBy: "\n").enumerated().map { "\($0.offset + 1)  \($0.element)" }.joined(separator: "\n")
    }

    static func screen(_ lines: [String]) -> String {
        String(lines.joined(separator: "\n").suffix(screenLimit)) // the bottom: where errors print
    }
}
