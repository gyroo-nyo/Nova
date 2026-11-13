/// Fixes the recognizer's usual mishearings of the names Nova cares about (apps, dev words).
/// Kept small and specific: each entry comes from a real misrecognition. General meaning
/// ("Earth module" → auth module) is left to the model in phase 3.
public enum VocabularyFixer {
    /// Whole-command fixes, for commands that are nothing but a mangled app name.
    static let wholeCommands: [String: String] = [
        "opens in": "open Zen", "open sin": "open Zen", "open zen": "open Zen", "opens zen": "open Zen",
        // Hinglish mode hears "play some Kanye" as these (2026-11-13).
        "please i m kanye": "play some Kanye",
    ]

    /// Word fixes anywhere in a command.
    static let words: [String: String] = [
        "ghosti": "Ghostty", "ghosty": "Ghostty", "ghostie": "Ghostty", "ghost tea": "Ghostty",
        "vs cold": "VS Code", "visual studio code": "VS Code",
        "local host": "localhost",
        "lead code": "LeetCode", "leet code": "LeetCode", "lit code": "LeetCode",
        // Music controls said quickly come out glued together.
        "playmore": "play more", "playagain": "play again",
        // The Hindi recognizer writes Kanye as "kanya" (a Hindi word), so only after "some".
        "some kanya": "some Kanye",
    ]

    public static func fix(_ command: String) -> String {
        let trimmed = command.trimmingLeadingAndTrailingSpace()
        let bare = normalized(trimmed)
        if let whole = wholeCommands[bare] { return whole }
        // The tail of a split "No-va" left in front of the command ("va what time is it").
        if let tail = trimmed.firstMatch(of: /^(?i:va|vah|wa)[,.]?\s+(.+)$/)?.1 { return fix(String(tail)) }

        var words = trimmed.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        var i = 0
        while i < words.count {
            // Try two-word phrases first, then single words; keep trailing punctuation.
            if i + 1 < words.count {
                let pair = normalized(words[i] + " " + words[i + 1])
                if let fix = Self.words[pair] {
                    words.replaceSubrange(i...(i + 1), with: [fix + trailingPunctuation(words[i + 1])])
                    i += 1
                    continue
                }
            }
            if let fix = Self.words[normalized(words[i])] {
                words[i] = fix + trailingPunctuation(words[i])
            }
            i += 1
        }
        return words.joined(separator: " ")
    }

    private static func normalized(_ s: String) -> String {
        String(s.lowercased().map { $0.isLetter || $0.isNumber ? $0 : " " })
            .split(separator: " ").joined(separator: " ")
    }

    private static func trailingPunctuation(_ word: String) -> String {
        String(word.reversed().prefix { !$0.isLetter && !$0.isNumber }.reversed())
    }
}
