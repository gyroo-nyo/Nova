/// The vocabulary hint given to Whisper. Written in romanized Hinglish, so Whisper answers
/// in Latin letters ("kya kar raha hai") instead of Devanagari, and spells Nova's words right.
public enum WhisperPrompt {
    /// Kept short on purpose: Whisper reads every prompt token before each clip. This one
    /// tested as accurate as a 35-token prompt and ~0.3s faster.
    public static let hinglish = "Oye Nova, kya kar raha hai? Code me dikkat hai, Zen kholo."
}

/// Picks the command text once you've finished speaking.
///
/// Whisper hears the whole clip at once and is far better at Hinglish, so its text wins.
/// Apple's live text is the fallback when Whisper isn't ready, times out, returns nothing,
/// or "hears" one of its well-known phantom phrases in silence.
public enum FinalTranscript {
    /// - Parameters:
    ///   - whisper: Whisper's text for the clip, nil if it wasn't available.
    ///   - apple: Apple's best live text for the command (wake word already removed).
    ///   - wakeTriggered: True when the clip starts with "hey/oye Nova" (and may have a
    ///     second or two of earlier talk before it); false for push-to-talk.
    /// - Returns: The command. Empty means you only said the wake word.
    public static func choose(whisper: String?, apple: String, wakeTriggered: Bool) -> String {
        let apple = clean(apple)
        guard let heard = whisper.map(clean), !heard.isEmpty, !isPhantom(heard) else { return apple }

        let matcher = WakeWordMatcher()
        if !wakeTriggered {
            // Push-to-talk: you might still say "Nova, …" out of habit.
            return matcher.match(heard)?.command ?? heard
        }
        if let command = matcher.commandAfterWake(in: heard) {
            return clean(command)
        }
        // Whisper spelled the name in a way we don't recognize. The clip may begin with
        // unrelated talk, so Apple's text (which did find the wake word) is safer.
        return apple.isEmpty ? heard : apple
    }

    /// Whisper's known hallucinations on silence or noise, plus echoes of the prompt.
    public static func isPhantom(_ text: String) -> Bool {
        let letters = normalized(text)
        if letters.isEmpty { return true }
        let phantoms: Set<String> = [
            "you", "thank you", "thanks", "thanks for watching", "thank you for watching",
            "thank you so much for watching", "please subscribe", "subscribe", "bye", "okay",
            "music", "applause", "silence", "blank audio", "shukriya", "dhanyavaad",
        ]
        if phantoms.contains(letters) { return true }
        if isRepetitive(letters) { return true }
        // Silence sometimes makes Whisper read its prompt back.
        let prompt = normalized(WhisperPrompt.hinglish)
        return letters.count > 15 && prompt.contains(letters)
    }

    /// Whisper's other failure on noise: looping a phrase ("kya karo, is code me kya, kya
    /// karo, is code me kya, …"). Real commands don't repeat three-word runs like that.
    static func isRepetitive(_ normalized: String) -> Bool {
        let words = normalized.split(separator: " ")
        guard words.count >= 8 else { return false }
        let trigrams = (0..<(words.count - 2)).map { words[$0...($0 + 2)].joined(separator: " ") }
        return Double(Set(trigrams).count) <= Double(trigrams.count) * 0.6
    }

    static func clean(_ text: String) -> String {
        var s = text
        for tag in ["[BLANK_AUDIO]", "[Music]", "(music)", "[MUSIC]", "♪"] {
            s = s.replacing(tag, with: " ")
        }
        return s.trimmingLeadingAndTrailingSpace()
    }

    private static func normalized(_ text: String) -> String {
        let kept = text.lowercased().map { $0.isLetter || $0.isNumber ? $0 : " " }
        return String(kept).split(separator: " ").joined(separator: " ")
    }
}

/// A final result from Apple's recognizer and when its audio ended (clock seconds).
public struct RecognizedFinal: Equatable, Sendable {
    public var text: String
    public var audioEnd: Double

    public init(_ text: String, audioEnd: Double) {
        self.text = text
        self.audioEnd = audioEnd
    }
}

extension FinalTranscript {
    /// English mode: Apple's final results that cover this command's audio, in order, as one
    /// text. A command can be split over several finals ("Hey Nova." then "Open Zen."), and
    /// finals for earlier talk can still be arriving late; those are left out.
    public static func joinFinals(_ finals: [RecognizedFinal], after start: Double) -> String {
        finals
            .filter { $0.audioEnd > start + 0.1 }
            .map { clean($0.text) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }
}
