import Foundation

/// What you asked for. See PLAN.md → The commands.
public enum Intent: Equatable, Sendable {
    case music(vibe: String)
    case explain
    case fix
    /// A search in your browser. The query "this" means the selected text.
    case search(String, site: SearchSite = .google)
    /// "pause" or "next".
    case musicControl(String)
    case askAI(app: String, question: String, screenshot: Bool)
    case port(Int)
    /// "Paste it" / "apply the changes": the last AI answer, pasted back where you were.
    /// `replace`: you said to replace the whole file.
    case bringBack(code: Bool, replace: Bool = false)
    /// "Proofread this": the selected text, corrected in place.
    case proofread
    case tests
    case commit
    case time
    case gold
    /// "I want to watch X": opens X in Stremio where you left off.
    case watch(String)
    /// "Open Titanfall", "Zen kholo": a game or app on this Mac.
    case launch(String)
    /// A question for the web ("who is…", "price of…"): opens in Google AI Mode.
    case ask(String)
    /// "What's next?" (start: false) or "Start it" (start: true): Rook's next quest, from Questline.
    case quest(start: Bool)
    /// "What can you do?": the list of commands.
    case help
    case chat(String)
}

extension Intent {
    /// Jobs that take a while and are worth watching (music, a screenshot sent to an AI…):
    /// the robot works on his laptop. Chat and quick lookups just get the thinking wobble.
    public var isSlow: Bool {
        switch self {
        case .music, .askAI, .explain, .fix, .bringBack, .watch, .proofread: true
        default: false
        }
    }
}

public enum SearchSite: String, Sendable {
    case google, github, docs
}

/// Spoken command → intent. Fixed phrases (English and romanized Hinglish) for the commands;
/// everything else is a chat with the model.
/// shortcut: phrase rules, not model classification; move unmatched commands to Foundation Models
/// guided generation if people phrase commands in ways these miss.
public enum Router {
    /// "Paste it" as Apple's en-IN recognizer heard it (2026-12-05 log): "Beast It", "Pay state", "pay date", "pastast it".
    static func misheardPasteIt(_ t: String) -> Bool {
        let w = t.split(separator: " ")
        return w.count == 2 && ["pay", "pays", "beast", "best", "pace", "pest", "past", "pastast", "pasta", "based", "post", "paced", "paste"].contains(w[0])
            && ["it", "state", "date", "eat", "at"].contains(w[1])
    }

    public static func route(_ text: String) -> Intent {
        let text = fixAppNames(text)
        let t = text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))

        // "paste, Ettu" was "paste it": a command that starts with paste is always this one.
        if t.hasPrefix("paste") || t.hasPrefix("copy the") || ["past", "past it", "pest it", "paced it", "post it", "based it"].contains(t) || misheardPasteIt(t) || t.hasPrefix("replace it") || t.hasPrefix("replace the")
            || has(t, "paste it", "paste the", "paste that", "paste karo", "paste kar", "paste wo", "apply it", "apply the", "apply that",
                   "le aao", "le ao", "bring it back", "bring back", "get the answer", "get the code", "get the fix", "correct code") {
            return .bringBack(code: !has(t, "answer", "reply", "jawab", "response", "explanation"),
                              replace: has(t, "replace", "whole file", "poora", "pura", "sab hata"))
        }
        // "Tell him to use a vector instead": a follow-up in the chat Nova last sent to.
        if firstMatch(t, #"^(?:hey nova\s+|nova\s+)?((?:tell|ask) (?:him|her|it|them))\b"#) != nil
            || has(t, "usko bolo", "use bolo", "usse bolo", "usko bol", "usse pucho", "usko pucho", "unko bolo") {
            return .askAI(app: "last", question: text, screenshot: false)
        }
        // Before "search"/"error": "send this error to Claude" is an ask, not an explain.
        // Naming an AI app with little else is "send this error to it": speech mangles the rest
        // ("scientist, erratu, ChatGPT", "Sand is added to ChatGPT").
        if let app = ["claude", "chatgpt", "chat gpt", "gemini"].first(where: t.contains),
           has(t, "ask", "send", "bhej", "puch", "poocho", "tell", "show")
            || (t.split(separator: " ").count <= 6 && firstMatch(t, #"^(what|who|how|why|is|kya|kaun|open)\b"#) == nil) {
            let nothingToAsk = AskAI.question(from: text).split(separator: " ").count < 3
            let screenshot = nothingToAsk || has(t, "this", "error", "screen", "screenshot", " ss", "ye ", "yeh", "isko", "here", "wrong", "dikkat", "problem")
            return .askAI(app: app == "chat gpt" ? "chatgpt" : app, question: text, screenshot: screenshot)
        }
        if let port = firstMatch(t, #"port\s*(\d{2,5})"#).flatMap(Int.init) { return .port(port) }
        // "watch one piece" too, but not "watch out" / "watch this".
        if let title = firstMatch(t, #"(?:want to|wanna|let's|lets|going to|gonna)\s+watch\s+(.+)"#)
            ?? firstMatch(t, #"^(?:(?:hey )?nova,? )?(?:please )?watch\s+(?!out\b|this\b|that\b|it\b|me\b)(.+)"#)
            ?? firstMatch(t, #"^(.+?)\s+(?:dekhna hai|dekhni hai|dekhte hai|dekhte hain|dekhenge|dekhna h)$"#) {
            return .watch(title)
        }
        // Before "fix": "fix my grammar" is prose, not code.
        if has(t, "proofread", "proof read", "fix my grammar", "fix the grammar", "check the grammar", "check my grammar", "grammar check", "grammar theek",
                 "fix the spelling", "fix my spelling", "check the spelling", "check my spelling", "fix my english", "fix the english", "correct my english", "english theek", "english sahi") { return .proofread }
        // Any command that starts with "fix" ("fix", "fix these errors", "can you fix the loop").
        if t.firstMatch(of: /^(?:(?:hey )?nova,? )?(?:please |can you |could you |just |now )*fix\b/) != nil { return .fix }
        if has(t, "fix this", "fix it", "fix the code", "fix my code", "fix the error", "fix the bug", "fix kar", "theek kar", "thik kar") { return .fix }
        if has(t, "kya dikkat", "kya problem", "what's wrong", "whats wrong", "what is wrong", "explain this") { return .explain }
        if has(t, "run the tests", "run tests", "test chala", "tests chala") { return .tests }
        if has(t, "commit") { return .commit }
        // The on-device model has no clock, so it would make the time up.
        if has(t, "what time", "the time", "time kya", "kya time", "kitne baj", "what's the date", "whats the date", "what day is", "aaj kya date") { return .time }
        if t.contains("gold"), has(t, "rate", "price", "bhav", "kitna", "kya chal") { return .gold }
        // Rook (Questline) plans the day; Nova reads his pick and starts it. Before music: "what's next" isn't "next song".
        if ["start it", "start the quest", "start quest", "start my quest", "start studying", "let's start", "lets start", "shuru karo", "shuru karte hain"]
            .contains(t.replacingOccurrences(of: #"^(?:hey nova,?\s+|nova,?\s+)"#, with: "", options: .regularExpression)) { return .quest(start: true) }
        if has(t, "what's next", "whats next", "what next", "what should i do", "what do i do now", "what do i do next",
               "ab kya karu", "ab kya karun", "kya karna hai", "next quest", "next task", "ask rook") { return .quest(start: false) }
        if Commands.wanted(t) { return .help }
        if let control = Music.control(t) { return .musicControl(control) }
        // Live things (prices, weather, scores) change too fast for Wikipedia: search them.
        if has(t, "price of", " rate", "weather", "score", "stock price", "mausam") { return .ask(text) }
        if !has(t, "you", "your", "nova"),
           firstMatch(t, #"^(who is|who's|whos|what is|what's|whats|what are|tell me about)\s"#) != nil
            || firstMatch(t, #"(kaun hai|kya hai|kya hota hai)$"#) != nil {
            return .ask(text)
        }
        // After tests and music controls: "run the tests", "start the album from the top".
        if let name = firstMatch(t, #"^(?:hey nova\s+|nova\s+)?(?:open|launch|start|run)\s+(?:up\s+)?(.+)$"#)
            ?? firstMatch(t, #"^(.+?)\s+(?:kholo|khol do|khol de|khol|open karo|open kar do|chalu karo|chalu kar do|start karo|start kar do)$"#) {
            return .launch(name)
        }
        if has(t, "search", "google", "dhundo", "khojo") { return searchIntent(t) }
        if has(t, "play ", "chala do", "chalao", "gaana", "song", "music", "bajao") { return .music(vibe: text) }
        return .chat(text)
    }

    /// "GitHub pe search karo swift actors" → (swift actors, github); "search this" → (this, google).
    static func searchIntent(_ t: String) -> Intent {
        let site: SearchSite = t.contains("github") ? .github : has(t, "docs", "documentation") ? .docs : .google
        var q = t.replacingOccurrences(of: #"\b(?:(?:on|in|pe|par|mein|me)\s+)?(?:github|zen|docs|documentation)(?:\s+(?:pe|par|mein|me|on|for))?\b"#,
                                       with: " ", options: .regularExpression)
        let filler = #"^(?:(?:search|google|dhundo|khojo|karo|kar|do|for|the|please|nova)\s+)+|(?:\s+(?:search|google|dhundo|khojo|karo|kar|do|please))+$"#
        q = q.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
        var last = ""
        while q != last { last = q; q = q.replacingOccurrences(of: filler, with: "", options: .regularExpression).trimmingCharacters(in: .whitespaces) }
        if ["this", "ye", "yeh", "isko", "ise", "selected text", "selection", "this text", "search", ""].contains(q) { q = "this" }
        return .search(q, site: site)
    }

    /// Speech hears "ask Claude" as "ask cloud" and Gemini as "jemini". The name is fixed only
    /// after ask/tell/send … to, so "is it cloudy" stays a question about the weather.
    static func fixAppNames(_ text: String) -> String {
        text.replacingOccurrences(of: #"(?i)\b(ask|tell|send (?:this |it |that )?(?:\w+ )?to|pucho|bolo) (?:cloud|claud|clod|cloude|clawed)\b"#,
                                  with: "$1 Claude", options: .regularExpression)
            .replacingOccurrences(of: #"(?i)\b(?:jemini|gemeni|gemni|jiminy)\b"#, with: "Gemini", options: .regularExpression)
    }

    private static func has(_ t: String, _ words: String...) -> Bool { words.contains { t.contains($0) } }

    private static func firstMatch(_ t: String, _ pattern: String) -> String? {
        guard let match = t.firstMatch(of: try! Regex<(Substring, Substring)>(pattern)) else { return nil }
        return String(match.1)
    }
}

/// How sassy the next chat reply should be. A small model can't keep a ratio on its own, so
/// the code decides per message: always when you ask for a roast or a joke, otherwise now and
/// then, never twice in a row and never when you sound down.
public enum Banter {
    /// Chance of an unprompted joke.
    public static let chance = 0.25

    public static func wantsJoke(_ text: String) -> Bool {
        let t = text.lowercased()
        return ["roast", "joke", "funny", "make fun", "mazak", "mazaak", "chutkula", "insult", "trash talk", "diss"].contains { t.contains($0) }
    }

    public static func soundsDown(_ text: String) -> Bool {
        let t = text.lowercased()
        return ["sad", "tired", "stressed", "depressed", "lonely", "anxious", "cry", "upset", "dukhi", "thak gaya", "pareshan", "bura lag"].contains { t.contains($0) }
    }

    /// `roll` is a random number in 0..<1.
    public static func joke(for text: String, lastWasJoke: Bool, roll: Double) -> Bool {
        if wantsJoke(text) { return true }
        if lastWasJoke || soundsDown(text) { return false }
        return roll < chance
    }
}
