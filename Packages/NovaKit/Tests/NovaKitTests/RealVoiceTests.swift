import Testing
@testable import NovaKit

/// Cases taken from Nova's log of a real voice (headset, during a Discord call).
@Suite("Real voice")
struct RealVoiceTests {
    let matcher = WakeWordMatcher()

    @Test("'Oye/hey' merged into the name still wakes", arguments: [
        "Oinava", "Vainova", "Hainova", "Oainova", "Vnova", "koi nava", "Heynova", "Heyova", "Oyava",
    ])
    func mergedWakeWords(input: String) {
        #expect(matcher.match("\(input) open zen") == WakeMatch(command: "open zen"))
    }

    @Test("Names that merely contain 'nova' don't wake", arguments: ["supernova", "casanova", "innovation", "novelist"])
    func lookalikes(input: String) {
        #expect(matcher.match("\(input) is great") == nil)
    }

    @Test("Repeated wake words are stripped from the command")
    func repeatedWakeWords() {
        #expect(matcher.match("Nova, Hainova, Oainova, Kyan, Kar, Ray")?.command == "Kyan, Kar, Ray")
        #expect(matcher.match("Nova he Nova O Nova kya kar raha hai yaar")?.command == "kya kar raha hai yaar")
    }

    func listener() -> CommandListener {
        CommandListener(config: .init(sources: ["en-IN", "hi-IN"], preferredSource: "hi-IN"))
    }

    func live(_ source: String, _ text: String, at time: Double, audio: (Double, Double)? = nil) -> TranscriptEvent {
        TranscriptEvent(source: source, text: text, isFinal: false, time: time,
                        pieces: audio.map { [TimedText(text, start: $0.0, end: $0.1)] })
    }

    @Test("Ends ~1s after you stop talking, without waiting for slow final results")
    func endsOnSilence() {
        var l = listener()
        #expect(l.handle(live("hi-IN", "oye Nova", at: 0)) == .wake)
        _ = l.handle(live("hi-IN", "oye Nova kya kar raha hai", at: 0.8))
        #expect(l.tick(now: 1.5) == nil)
        #expect(l.tick(now: 1.9) == .command("kya kar raha hai"))
    }

    @Test("Prefers the Hindi recognizer's text for Hinglish")
    func prefersHindi() {
        var l = listener()
        _ = l.handle(live("en-IN", "Nova, Kyan, Kar, Ray, Adu", at: 0))
        _ = l.handle(live("hi-IN", "Nova kya kar raha hai", at: 0.1))
        #expect(l.tick(now: 1.2) == .command("kya kar raha hai"))
    }

    @Test("A final result 7 seconds late, for audio already used, is ignored")
    func lateFinalIgnored() {
        var l = listener()
        _ = l.handle(live("hi-IN", "Nova open zen", at: 0, audio: (10, 12)))
        #expect(l.tick(now: 1.1) == .command("open zen"))
        let late = TranscriptEvent(source: "hi-IN", text: "Nova open zen", isFinal: true, confidence: 0.6,
                                   time: 8, pieces: [TimedText("Nova open zen", start: 10, end: 12)])
        #expect(l.handle(late) == nil)
        #expect(!l.isCapturing)
    }

    @Test("A long segment that includes the previous command only uses the new words")
    func growingSegmentKeepsNewWordsOnly() {
        var l = listener()
        _ = l.handle(live("hi-IN", "Nova open zen", at: 0, audio: (10, 12)))
        #expect(l.tick(now: 1.1) == .command("open zen"))
        let grown = TranscriptEvent(source: "hi-IN", text: "Nova open zen oye Nova play music", isFinal: false, time: 6, pieces: [
            TimedText("Nova open zen", start: 10, end: 12),
            TimedText(" oye Nova play music", start: 15, end: 17),
        ])
        #expect(l.handle(grown) == .wake)
        #expect(l.tick(now: 7.1) == .command("play music"))
    }
}
