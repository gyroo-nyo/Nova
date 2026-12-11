import Testing
@testable import NovaKit

@Suite("Command listener")
struct CommandListenerTests {
    func listener() -> CommandListener {
        CommandListener(config: .init(sources: ["en-IN", "hi-IN"]))
    }

    func event(_ source: String, _ text: String, final: Bool = false, conf: Double? = nil, at time: Double) -> TranscriptEvent {
        TranscriptEvent(source: source, text: text, isFinal: final, confidence: conf, time: time)
    }

    @Test("A held key keeps listening through pauses and ends when let go")
    func heldKey() {
        var l = listener()
        #expect(l.startHeld(now: 0) == .wake)
        _ = l.handle(event("en-IN", "reply to", final: true, conf: 0.9, at: 1))
        _ = l.handle(event("hi-IN", "reply to", final: true, conf: 0.5, at: 1))
        #expect(l.tick(now: 6) == nil) // long pause, key still down
        #expect(l.isCapturing)
        #expect(l.release(now: 6.5) == .command("reply to"))
        #expect(!l.isCapturing && l.release(now: 7) == nil)
    }

    @Test("Ignores speech without the wake word")
    func ignoresUnrelatedSpeech() {
        var l = listener()
        #expect(l.handle(event("en-IN", "run the tests", final: true, conf: 0.9, at: 0)) == nil)
        #expect(!l.isCapturing)
    }

    @Test("Picks the more confident recognizer for Hinglish")
    func picksMostConfident() {
        var l = listener()
        #expect(l.handle(event("hi-IN", "koi Nova kya", at: 0)) == .wake)
        #expect(l.handle(event("hi-IN", "koi Nova kya dikkat hai", at: 0.5)) == .partial("kya dikkat hai"))
        _ = l.handle(event("en-IN", "Oh, nova. Yeah, Dikat, he scold me.", final: true, conf: 0.26, at: 1.0))
        let out = l.handle(event("hi-IN", "koi Nova kya dikkat hai is code Mein?", final: true, conf: 0.61, at: 1.1))
        #expect(out == .command("kya dikkat hai is code Mein?"))
        #expect(!l.isCapturing)
    }

    @Test("Finishes after the merge window if one recognizer never reports")
    func mergeWindow() {
        var l = listener()
        _ = l.handle(event("en-IN", "Hey Nova", at: 0))
        _ = l.handle(event("en-IN", "Hey Nova, open zen", final: true, conf: 0.9, at: 1))
        #expect(l.tick(now: 1.3) == nil)
        #expect(l.tick(now: 1.7) == .command("open zen"))
    }

    @Test("Wake word, a pause, then the command in the next sentence")
    func wakeThenPause() {
        var l = listener()
        #expect(l.handle(event("en-IN", "Hey Nova.", final: true, conf: 0.9, at: 0)) == .wake)
        _ = l.handle(event("hi-IN", "Hey Nova.", final: true, conf: 0.8, at: 0.1))
        #expect(l.isCapturing)
        _ = l.handle(event("en-IN", "search swift testing", final: true, conf: 0.85, at: 2))
        #expect(l.handle(event("hi-IN", "search swift testing", final: true, conf: 0.7, at: 2.1)) == .command("search swift testing"))
    }

    @Test("Cancels when nothing is said after waking")
    func wakeTimeout() {
        var l = listener()
        _ = l.handle(event("en-IN", "Hey Nova", at: 0))
        #expect(l.tick(now: 3) == nil)
        #expect(l.tick(now: 6.1) == nil)
        #expect(l.tick(now: 8.1) == .cancelled)
        #expect(!l.isCapturing)
    }

    @Test("Push-to-talk captures without the wake word")
    func pushToTalk() {
        var l = listener()
        #expect(l.startManually(now: 0) == .wake)
        _ = l.handle(event("en-IN", "what is on port 3000", final: true, conf: 0.9, at: 1))
        #expect(l.handle(event("hi-IN", "what is on port 3000", final: true, conf: 0.7, at: 1.1)) == .command("what is on port 3000"))
    }
}

@Suite("Command listener: repeated use")
struct CommandListenerRepeatTests {
    func event(_ source: String, _ text: String, final: Bool = false, conf: Double? = nil, at time: Double) -> TranscriptEvent {
        TranscriptEvent(source: source, text: text, isFinal: final, confidence: conf, time: time)
    }

    @Test("A late copy of the same sentence doesn't trigger a second command")
    func lateDuplicateIgnored() {
        var l = CommandListener(config: .init(sources: ["en-IN", "hi-IN"]))
        _ = l.handle(event("en-IN", "Hey Nova, open zen", final: true, conf: 0.9, at: 1))
        #expect(l.tick(now: 1.7) == .command("open zen"))
        // hi-IN finishes the same sentence late.
        #expect(l.handle(event("hi-IN", "Hey Nova, open zen", final: true, conf: 0.7, at: 2.0)) == nil)
        #expect(!l.isCapturing)
    }

    @Test("Works again and again: three commands in a row")
    func threeInARow() {
        var l = CommandListener(config: .init(sources: ["en-IN", "hi-IN"]))
        for (i, phrase) in ["open zen", "kya dikkat hai", "play music"].enumerated() {
            let t = Double(i) * 10
            #expect(l.handle(event("hi-IN", "oye Nova \(phrase)", at: t)) == .wake)
            _ = l.handle(event("en-IN", "oye Nova \(phrase)", final: true, conf: 0.5, at: t + 1))
            #expect(l.handle(event("hi-IN", "oye Nova \(phrase)", final: true, conf: 0.8, at: t + 1.1)) == .command(phrase))
        }
    }
}
