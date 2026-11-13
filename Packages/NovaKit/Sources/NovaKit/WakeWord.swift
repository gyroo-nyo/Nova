/// Finds "Nova" near the start of an utterance, forgivingly.
///
/// Speech recognizers mishear a made-up name. Real outputs from testing with a real voice:
/// "koi Nova", "Nurva", "nava", and, when "oye"/"hey" runs into the name, single merged
/// words like "Oinava", "Vainova", "Hainova", "Vnova". So a word counts as the wake word when
/// its sound skeleton is "n…v…vowel" (starts with n, v or w is its only other consonant,
/// ends in a vowel), optionally after a short merged-in prefix of up to 3 letters.
/// That accepts nova, nurva, nowa, oinava, vainova; it rejects never, novel, navy,
/// supernova and casanova.
public struct WakeWordMatcher: Sendable {
    /// How many words may come before the wake word ("hey", "oye", "ok").
    public var maxLeadingWords = 2

    public init() {}

    /// If `text` starts with the wake word, returns what was said after it (possibly empty).
    /// Repeated wake words ("Nova, oye Nova, kya…") are stripped from the command too.
    public func match(_ text: String) -> WakeMatch? {
        guard var command = firstMatch(in: text) else { return nil }
        for _ in 0..<4 {
            guard let again = firstMatch(in: command) else { break }
            command = again
        }
        return WakeMatch(command: command)
    }

    /// "…hey Jemina, hey Nova, ask Claude": a wake word in the middle of talk, said with a
    /// greeting right before it (so "I'm building Nova" doesn't count). Returns what follows
    /// the last one. `within`: it must be among the last that many words, i.e. just said.
    public func matchMidway(_ text: String, within: Int? = nil) -> WakeMatch? {
        let words = Self.words(in: text)
        guard words.count >= 2 else { return nil }
        let earliest = within.map { max(1, words.count - $0) } ?? 1
        guard earliest < words.count else { return nil }
        for i in stride(from: words.count - 1, through: earliest, by: -1)
        where Self.soundsLikeNova(words[i].text) && Self.greetings.contains(words[i - 1].text.lowercased()) {
            let rest = Self.trimLeading(String(text[words[i].range.upperBound...]))
            return WakeMatch(command: match(rest)?.command ?? rest)
        }
        return nil
    }

    /// Words said right before "Nova" when calling him, as recognizers write them.
    static let greetings: Set<String> = ["hey", "he", "hay", "hai", "hi", "ok", "okay", "oye", "oi", "hello", "yo", "ae", "ay", "aye", "a"]

    /// Finds the wake word anywhere in `text` (not just near the start) and returns what
    /// follows it, with repeats stripped. For a whole recorded clip, which may begin with a
    /// second or two of earlier talk before "oye Nova".
    public func commandAfterWake(in text: String) -> String? {
        let words = Self.words(in: text)
        guard let wake = words.first(where: { Self.soundsLikeNova($0.text) }) else { return nil }
        let rest = Self.trimLeading(String(text[wake.range.upperBound...]))
        return match(rest)?.command ?? rest
    }

    /// Whether a single word sounds like "Nova".
    public static func soundsLikeNova(_ word: String) -> Bool {
        let w = word.lowercased()
        // Devanagari output. Compare scalars: "वा" is one Character, so String.hasPrefix("नोव") fails.
        for prefix in ["नोव", "नव"] where w.unicodeScalars.starts(with: prefix.unicodeScalars) {
            return true
        }

        var letters = Array(w.filter(\.isLetter))
        if letters.last == "h" { letters.removeLast() } // "novah"
        if isNovaCore(letters) { return true }

        // "Oinava", "Vainova": a filler of up to three letters merged in front of the name.
        for prefixLength in 1...3 where letters.count - prefixLength >= 4 {
            if isNovaCore(Array(letters[prefixLength...])) { return true }
        }
        // "Heyova", "Oyava": a greeting run into the name, swallowing its n.
        for greeting in ["hey", "hay", "hai", "oye", "oy"] where w.hasPrefix(greeting) {
            let rest = String(letters.dropFirst(greeting.count))
            if ["ova", "ava", "owa", "awa", "ovah", "avah"].contains(rest) { return true }
        }
        return false
    }

    // MARK: - Private

    private func firstMatch(in text: String) -> String? {
        let words = Self.words(in: text)
        for word in words.prefix(maxLeadingWords + 1) where Self.soundsLikeNova(word.text) {
            return Self.trimLeading(String(text[word.range.upperBound...]))
        }
        return nil
    }

    /// n + vowels + exactly one v/w (+ a non-rhotic r) + ending vowel, 4 to 6 letters.
    private static func isNovaCore(_ letters: [Character]) -> Bool {
        guard letters.first == "n", (4...6).contains(letters.count),
              let last = letters.last, vowels.contains(last), vowels.contains(letters[1])
        else { return false }

        var consonants: [Character] = []
        for i in 1..<letters.count {
            let c = letters[i]
            if vowels.contains(c) { continue }
            // Ignore an r between a vowel and a consonant: non-rhotic "nurva" ≈ "nuva".
            let afterVowel = vowels.contains(letters[i - 1])
            let beforeConsonant = i + 1 < letters.count && !vowels.contains(letters[i + 1])
            if c == "r", afterVowel, beforeConsonant { continue }
            consonants.append(c == "w" ? "v" : c)
        }
        return consonants == ["v"]
    }

    private static let vowels: Set<Character> = ["a", "e", "i", "o", "u"]

    private struct Word {
        let text: String
        let range: Range<String.Index>
    }

    private static func words(in text: String) -> [Word] {
        var result: [Word] = []
        var start: String.Index?
        for index in text.indices {
            let isWordChar = text[index].isLetter || text[index].isNumber
            if isWordChar, start == nil { start = index }
            if !isWordChar, let s = start {
                result.append(Word(text: String(text[s..<index]), range: s..<index))
                start = nil
            }
        }
        if let s = start { result.append(Word(text: String(text[s...]), range: s..<text.endIndex)) }
        return result
    }

    private static func trimLeading(_ s: String) -> String {
        String(s.drop { !$0.isLetter && !$0.isNumber }).trimmingTrailingSpace()
    }
}

public struct WakeMatch: Equatable, Sendable {
    /// What followed the wake word, e.g. "kya dikkat hai is code mein". Empty if the user paused.
    public let command: String
}

extension String {
    func trimmingTrailingSpace() -> String {
        var s = self
        while let last = s.last, last.isWhitespace { s.removeLast() }
        return s
    }

    func trimmingLeadingAndTrailingSpace() -> String {
        String(drop(while: \.isWhitespace)).trimmingTrailingSpace()
    }
}
