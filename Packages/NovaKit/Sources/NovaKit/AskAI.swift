import AppKit

/// "Ask Claude / ChatGPT / Gemini about this": your own desktop apps and accounts, no API keys.
public enum AskAI {
    public struct App: Equatable, Sendable {
        public var name: String, bundleID: String
    }

    public static let apps: [String: App] = [
        "claude": App(name: "Claude", bundleID: "com.anthropic.claudefordesktop"),
        // The newer ChatGPT app is com.openai.codex; the older one is com.openai.chat.
        "chatgpt": App(name: "ChatGPT", bundleID: installed("com.openai.codex", "com.openai.chat")),
        "gemini": App(name: "Gemini", bundleID: "com.google.GeminiMacOS"),
    ]

    /// The first of these apps that's installed (else the first).
    static func installed(_ ids: String...) -> String {
        ids.first { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) != nil } ?? ids[0]
    }

    /// What you actually want to ask, with the "send this to Claude" part taken off both ends.
    /// "ask chatgpt what a monad is" → "what a monad is"; "send this error to Claude" → "";
    /// "tell him to use a vector instead" → "use a vector instead".
    public static func question(from text: String) -> String {
        let either: Set = ["ask", "send", "tell", "show", "bhejo", "bhej", "pucho", "poocho", "puchho", "se", "ko", "to",
                           "about", "this", "error", "screenshot", "screen", "ss", "ye", "yeh", "isko", "the", "my", "a", "please",
                           "nova", "hey", "claude", "chatgpt", "chat", "gpt", "gemini", "and", "karo", "kar", "do",
                           "new", "naya", "nayi", "naye", "fresh", "in", "mein", "me"]
        let leading: Set = ["now", "ok", "okay", "so", "sand", "sent", "scent", "him", "her", "them", "it", "usko", "usse", "unko", "bolo", "bol", "kaho", "that"]
        let text = text.replacingOccurrences(of: #"(?i)\b(send|bhejo|bhej do|bhej)\s+(it|this|that|ye|isko)\b,?"#, with: "", options: .regularExpression)
        var words = text.split(separator: " ").map(String.init)
        func plain(_ w: String) -> String { w.lowercased().trimmingCharacters(in: .punctuationCharacters) }
        // "use bolo" is Hinglish for "tell him"; "use a vector" is English.
        func isLeading(_ i: Int) -> Bool {
            let w = plain(words[i])
            if w == "use" { return words.indices.contains(i + 1) && ["bolo", "bol", "kaho", "pucho"].contains(plain(words[i + 1])) }
            return either.contains(w) || leading.contains(w)
        }
        while !words.isEmpty, isLeading(0) { words.removeFirst() }
        while let last = words.last, either.contains(plain(last)) || ["bolo", "bol", "kaho"].contains(plain(last)) { words.removeLast() }
        return words.joined(separator: " ")
    }

    /// Which Copy button holds the latest answer: its last code block (if `code`), else the
    /// whole answer. Only buttons after your last message count, so an old answer isn't used.
    public static func copyButton(_ labels: [String], code: Bool) -> Int? {
        let start = (labels.lastIndex { $0.contains("edit message") || $0.contains("copy message") || $0 == "user attachment" } ?? -1) + 1
        let answer = Array(labels.indices).filter { $0 >= start }
        if code, let block = answer.last(where: { labels[$0] == "copy code" }) { return block }
        // Nothing after your last message means the answer isn't there yet.
        return answer.last { labels[$0] == "copy" || labels[$0] == "copy response" }
    }

    /// "…in a new chat" / "naya chat": start fresh even if Nova was mid-conversation.
    public static func wantsNewChat(_ text: String) -> Bool {
        let t = text.lowercased()
        return ["new chat", "naya chat", "nayi chat", "fresh chat", "new conversation", "start over", "naye chat"].contains { t.contains($0) }
    }

    /// Of an answer's code blocks, the fixed program: a whole file if there is one, else the
    /// longest. Not the last one, which is often just the program's output ("Hello, World!").
    public static func bestCode(_ blocks: [String]) -> String? {
        blocks.first(where: looksLikeWholeFile) ?? blocks.max { $0.count < $1.count }
    }

    /// A whole program rather than a snippet: it replaces the file instead of going in at the cursor.
    public static func looksLikeWholeFile(_ code: String) -> Bool {
        let first = code.drop { $0.isWhitespace }.prefix(30).lowercased()
        let starts = ["#include", "import ", "package ", "using ", "from ", "<!doctype", "<?php", "#!/", "// swift-tools"]
        let mains = ["int main(", "func main(", "def main(", "static void main(", "fn main("]
        return starts.contains { first.hasPrefix($0) } || mains.contains { code.contains($0) }
    }

    /// Terminals run what you paste, so code never gets pasted into one.
    public static let terminals: Set = ["com.mitchellh.ghostty", "com.apple.Terminal", "com.googlecode.iterm2", "dev.warp.Warp-Stable", "net.kovidgoyal.kitty"]

    /// Lines on screen that look like an error, so the message says what's wrong even before
    /// the model reads the screenshot.
    public static func errorLines(_ lines: [String]) -> [String] {
        let marks = ["error", "exception", "failed", "fatal", "traceback", "panic", "cannot", "undefined", "not found", "warning:"]
        return Array(lines.filter { line in marks.contains { line.lowercased().contains($0) } }.prefix(4))
    }

    /// With a screenshot, a word or two left over is a mishearing ("send this, Sarah to ChatGPT"
    /// was "send this error"), not a question, so it's dropped.
    /// `followUp`: the same chat already has the earlier errors, so it's "now this one".
    public static func prompt(question: String, screen: [String], followUp: Bool = false) -> String {
        let question = question.split(separator: " ").count < 3 ? "" : question
        let ask = followUp ? "Now I get this one. What's wrong, and how do I fix it?" : "What's wrong here, and how do I fix it?"
        var prompt = question.isEmpty ? ask : question.prefix(1).uppercased() + question.dropFirst()
        let errors = errorLines(screen)
        if !errors.isEmpty { prompt += "\n\nThe error on my screen:\n" + errors.joined(separator: "\n") }
        return prompt
    }
}
