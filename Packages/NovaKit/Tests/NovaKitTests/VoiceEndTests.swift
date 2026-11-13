import Dispatch
import Testing
@testable import NovaKit

@Suite("Voice activity")
struct VoiceActivityTests {
    @Test("Quiet room: speech is voice, silence isn't")
    func quietRoom() {
        var v = VoiceActivity()
        for _ in 0..<20 { do { let voiced = v.update(0.05); #expect(!voiced) } }
        do { let voiced = v.update(0.6); #expect(voiced) }
        do { let voiced = v.update(0.1); #expect(!voiced) }
    }

    @Test("Steady loud noise is eventually treated as background")
    func adaptsToNoise() {
        var v = VoiceActivity()
        do { let voiced = v.update(0.45); #expect(voiced) }
        for _ in 0..<3000 { _ = v.update(0.45) } // ~4 minutes at 12 readings a second
        do { let voiced = v.update(0.45); #expect(!voiced) }
        do { let voiced = v.update(0.9); #expect(voiced) }
    }

    @Test("Follows a room getting quieter quickly")
    func followsDown() {
        var v = VoiceActivity(noiseFloor: 0.4)
        for _ in 0..<15 { _ = v.update(0.02) }
        #expect(v.noiseFloor < 0.05)
        #expect(v.threshold == v.minimumThreshold)
    }
}

/// Simulates the mic: level readings every 85ms (4096 samples at 48 kHz), like the real tap.
struct Mic {
    var listener = CommandListener(config: .init(sources: ["en-IN", "hi-IN"], preferredSource: "hi-IN"))
    var time = 0.0
    var outputs: [ListenerOutput] = []

    /// Advances to `until`, feeding `level` and ticking every 0.2s like VoiceController.
    mutating func run(level: Double, until end: Double) {
        var nextTick = (time / 0.2).rounded(.up) * 0.2
        while time < end - 0.0001 {
            time = min(time + 0.085, end)
            listener.hear(level: level, at: time)
            while nextTick <= time {
                if let out = listener.tick(now: nextTick) { outputs.append(out) }
                nextTick += 0.2
            }
        }
    }

    mutating func say(_ source: String, _ text: String, final: Bool = false) {
        let event = TranscriptEvent(source: source, text: text, isFinal: final, time: time)
        if let out = listener.handle(event) { outputs.append(out) }
    }

    var commands: [String] { outputs.compactMap { if case let .command(t) = $0 { t } else { nil } } }
    var cancelled: Bool { outputs.contains(.cancelled) }
}

@Suite("Command listener: voice-mode endings")
struct VoiceEndTests {
    @Test("Real log: frozen live text ('kya') doesn't cut you off mid-sentence")
    func frozenTextKyaKarRahaTu() {
        var m = Mic()
        m.run(level: 0.05, until: 1)
        m.run(level: 0.6, until: 1.5)
        m.say("hi-IN", "agar Nova")            // wake, 02:06:33
        m.run(level: 0.6, until: 2.2)
        m.say("hi-IN", "agar Nova kya")        // the live text then froze on "kya"
        m.run(level: 0.6, until: 4.0)          // …while "kar raha tu" was still being said
        #expect(m.commands.isEmpty, "ended while still talking")
        m.run(level: 0.05, until: 4.6)
        #expect(m.commands.isEmpty, "ended before 0.8s of quiet")
        m.run(level: 0.05, until: 5.4)
        #expect(m.commands == ["kya"]) // Whisper then transcribes the whole clip
        let capture = try! #require(m.listener.lastCapture)
        #expect(capture.start == 1.5)
        #expect(capture.end >= 4.8)
        #expect(!capture.manual)
    }

    @Test("'Oye Nova', a pause, then the command: the pause doesn't end it")
    func wakePauseCommand() {
        var m = Mic()
        m.run(level: 0.6, until: 0.4)
        m.say("hi-IN", "Oye Nova")
        m.run(level: 0.6, until: 0.6)          // the tail of "Nova"
        m.say("en-IN", "Oi, Ova", final: true) // scrap from the wake word
        m.run(level: 0.05, until: 3.0)         // a 2.4s pause
        #expect(m.commands.isEmpty)
        #expect(!m.cancelled)
        #expect(m.listener.isCapturing)
        m.run(level: 0.6, until: 4.5)
        m.say("hi-IN", "kya kar raha hai")
        m.run(level: 0.05, until: 5.8)
        #expect(m.commands == ["kya kar raha hai"])
    }

    @Test("Only the wake word: gives up after the wake timeout, not before")
    func onlyWakeWord() {
        var m = Mic()
        m.run(level: 0.6, until: 0.4)
        m.say("hi-IN", "Oye Nova")
        m.run(level: 0.05, until: 8.0)
        #expect(!m.cancelled)
        m.run(level: 0.05, until: 8.8)
        #expect(m.cancelled)
        #expect(m.commands.isEmpty)
        #expect(!m.listener.isCapturing)
    }

    @Test("A final result mid-sentence doesn't end the command")
    func earlyFinal() {
        var m = Mic()
        m.say("hi-IN", "Oye Nova")
        m.run(level: 0.6, until: 1.0)
        m.say("en-IN", "Oye Nova open", final: true)
        m.say("hi-IN", "Oye Nova open", final: true)
        m.run(level: 0.6, until: 2.0)
        #expect(m.commands.isEmpty)
        m.say("hi-IN", "Oye Nova open zen and play music")
        m.run(level: 0.05, until: 3.4)
        #expect(m.commands.count == 1)
    }

    @Test("Background noise can't keep Nova listening: stalled text ends it")
    func noiseWithStalledText() {
        var m = Mic()
        m.say("hi-IN", "Oye Nova")
        m.run(level: 0.6, until: 1.0)
        m.say("hi-IN", "Oye Nova open zen")
        m.run(level: 0.6, until: 4.8)
        #expect(m.commands.isEmpty)
        m.run(level: 0.6, until: 5.4)
        #expect(m.commands == ["open zen"])
    }

    @Test("Noise and no words at all: the hard cap ends it")
    func noiseWithoutText() {
        var m = Mic()
        m.say("hi-IN", "Oye Nova")
        m.run(level: 0.7, until: 19.8)
        #expect(m.outputs == [.wake])
        m.run(level: 0.7, until: 20.4)
        #expect(m.commands == [""]) // empty: Whisper gets the clip and decides
    }

    @Test("A short command ('stop') still counts")
    func shortCommand() {
        var m = Mic()
        m.run(level: 0.6, until: 0.4)
        m.say("hi-IN", "Oye Nova")
        m.run(level: 0.05, until: 1.2)
        m.run(level: 0.6, until: 1.45)
        m.say("en-IN", "Oye Nova stop")
        m.run(level: 0.05, until: 2.8)
        #expect(m.commands == ["stop"])
    }

    @Test("Push-to-talk: speech counts immediately; silence then ends it")
    func pushToTalk() {
        var m = Mic()
        m.outputs.append(m.listener.startManually(now: 0))
        m.run(level: 0.6, until: 0.7)
        m.run(level: 0.05, until: 2.0)
        #expect(m.commands == [""])
        #expect(m.listener.lastCapture?.manual == true)
    }

    @Test("Many commands in a row never get stuck")
    func manyInARow() {
        var m = Mic()
        for i in 0..<20 {
            m.run(level: 0.6, until: m.time + 0.4)
            m.say("hi-IN", "Oye Nova")
            m.run(level: 0.6, until: m.time + 1.0)
            m.say("hi-IN", "Oye Nova command \(i)")
            m.run(level: 0.05, until: m.time + 1.5)
            #expect(!m.listener.isCapturing, "stuck capturing after command \(i)")
        }
        #expect(m.commands.count == 20)
    }
}

@Suite("Final transcript")
struct FinalTranscriptTests {
    @Test("Whisper's text wins and the wake word is stripped")
    func whisperWins() {
        #expect(FinalTranscript.choose(whisper: " Oye Nova, kya kar raha hai tu?", apple: "kya", wakeTriggered: true)
                == "kya kar raha hai tu?")
    }

    @Test("Earlier talk in the pre-roll is dropped")
    func preRoll() {
        #expect(FinalTranscript.choose(whisper: "haan bhai sun. Oye Nova, open Zen.", apple: "open", wakeTriggered: true)
                == "open Zen.")
    }

    @Test("Only the wake word gives an empty command")
    func onlyWake() {
        #expect(FinalTranscript.choose(whisper: "Oye Nova.", apple: "Ova", wakeTriggered: true) == "")
    }

    @Test("Phantom phrases and prompt echoes fall back to Apple", arguments: [
        "Thank you.", "Thanks for watching!", " you", "[BLANK_AUDIO]", "Tests chala do, music band karo, Zen kholo",
        "Oye Nova, kya karo, is code me kya, kya karo, is code me kya, kya karo, is code me kya, kye karo, is code me kya, kya karong.",
    ])
    func phantoms(text: String) {
        #expect(FinalTranscript.choose(whisper: text, apple: "open zen", wakeTriggered: true) == "open zen")
    }

    @Test("A long real command isn't mistaken for a loop")
    func longCommandOK() {
        let text = "Oye Nova, Zen browser kholo, aur phir music me koi aachha gana chala do."
        #expect(FinalTranscript.choose(whisper: text, apple: "", wakeTriggered: true)
                == "Zen browser kholo, aur phir music me koi aachha gana chala do.")
    }

    @Test("No Whisper result falls back to Apple")
    func noWhisper() {
        #expect(FinalTranscript.choose(whisper: nil, apple: " play music ", wakeTriggered: true) == "play music")
    }

    @Test("Whisper without a recognizable wake word: Apple's text is safer")
    func noWakeInWhisper() {
        #expect(FinalTranscript.choose(whisper: "Hey Noah, open Zen", apple: "open zen", wakeTriggered: true) == "open zen")
    }

    @Test("Push-to-talk takes Whisper's text as is, minus a habitual 'Nova'")
    func pushToTalk() {
        #expect(FinalTranscript.choose(whisper: "open Zen", apple: "", wakeTriggered: false) == "open Zen")
        #expect(FinalTranscript.choose(whisper: "Nova, open Zen", apple: "", wakeTriggered: false) == "open Zen")
    }
}

@Suite("Deadline")
struct DeadlineTests {
    @Test("Returns the value when the work is quick")
    func quick() async {
        #expect(await withDeadline(seconds: 1) { 42 } == 42)
    }

    @Test("Gives up on time even if the work ignores cancellation")
    func hangs() async {
        let clock = ContinuousClock()
        let start = clock.now
        let result: Int? = await withDeadline(seconds: 0.2) {
            await withCheckedContinuation { c in
                DispatchQueue.global().asyncAfter(deadline: .now() + 3) { c.resume() }
            }
            return 1
        }
        #expect(result == nil)
        #expect(clock.now - start < .seconds(1))
    }

    @Test("A failing operation gives nil")
    func throwsGivesNil() async {
        struct Boom: Error {}
        let result: Int? = await withDeadline(seconds: 1) { throw Boom() }
        #expect(result == nil)
    }
}

@Suite("Command listener: late text")
struct LateTextTests {
    @Test("Wake word and command arrive together after you've stopped talking")
    func lateCombinedUpdate() {
        var m = Mic()
        m.run(level: 0.6, until: 1.5)   // "oye nova open zen", said quickly
        m.run(level: 0.05, until: 2.0)
        m.say("hi-IN", "Oye Nova open zen") // the live text catches up late
        m.run(level: 0.05, until: 2.8)
        #expect(m.commands == ["open zen"])
    }
}

@Suite("Command listener: restarts")
struct RestartTests {
    func timed(_ text: String, _ start: Double, _ end: Double, at time: Double, final: Bool = false) -> TranscriptEvent {
        TranscriptEvent(source: "hi-IN", text: text, isFinal: final, confidence: 0.8, time: time,
                        pieces: [TimedText(text, start: start, end: end)])
    }

    @Test("Replay found it: after the recognizer restarts, Nova must not go deaf")
    func notDeafAfterRestart() {
        var l = CommandListener(config: .init(sources: ["hi-IN"]))
        #expect(l.handle(timed("Oye Nova open zen", 40, 50, at: 100, final: true)) == .command("open zen"))
        // Stop and start listening: the new recognizer's timestamps begin at 0.
        l.audioClockRestarted()
        #expect(l.handle(timed("Oye Nova play music", 0.5, 2, at: 200)) == .wake)
    }

    @Test("The capture remembers where the wake utterance began in the audio")
    func captureStreamStart() {
        var l = CommandListener(config: .init(sources: ["hi-IN"]))
        _ = l.handle(timed("Oye Nova kya kar raha hai", 12.4, 14.0, at: 30))
        _ = l.tick(now: 31.5)
        #expect(l.lastCapture?.streamStart == 12.4)
        #expect(l.lastCapture?.start == 30)
    }
}

@Suite("Command listener: false wakes")
struct FalseWakeTests {
    @Test("Real log: a final result 11s late doesn't wake Nova")
    func lateFinal() {
        var l = CommandListener(config: .init(sources: ["en-IN", "hi-IN"]))
        let late = TranscriptEvent(source: "en-IN", text: "Vainuva.", isFinal: true, confidence: 0.39, time: 100, lag: 11)
        #expect(l.handle(late) == nil)
        let live = TranscriptEvent(source: "hi-IN", text: "Oye Nova", isFinal: false, time: 101, lag: 0.4)
        #expect(l.handle(live) == .wake)
    }

    @Test("With mic levels, a wake word with no voice heard recently is ignored")
    func needsVoice() {
        var m = Mic()
        m.run(level: 0.6, until: 1)
        m.run(level: 0.05, until: 6)
        m.say("en-IN", "Vainuva", final: true)
        #expect(m.outputs.isEmpty)
        m.run(level: 0.6, until: 6.5)
        m.say("hi-IN", "Oye Nova")
        #expect(m.outputs == [.wake])
    }
}

@Suite("Command listener: early transcription")
struct PausingTests {
    @Test("Signals a pause before the command ends, and not before you've spoken")
    func pausing() {
        var m = Mic()
        m.run(level: 0.6, until: 0.4)
        m.say("hi-IN", "Oye Nova")
        m.run(level: 0.05, until: 1.5)
        #expect(!m.listener.isPausing(now: m.time)) // only the wake word so far
        m.run(level: 0.6, until: 2.5)
        m.say("hi-IN", "Oye Nova open zen")
        #expect(!m.listener.isPausing(now: m.time)) // still talking
        m.run(level: 0.05, until: 2.95)
        #expect(m.listener.isPausing(now: m.time))
        #expect(m.commands.isEmpty)
        #expect(m.listener.pendingCapture(now: m.time)?.start == 0.4)
        m.run(level: 0.05, until: 3.6)
        #expect(m.commands == ["open zen"])
    }
}

/// Live (volatile) results carry one coarse time range that starts back at the previous
/// sentence (real log: pieces 3.6–11.8 for a "Hey Nova" said at ~10s, after a command that
/// used audio up to 4.1). Found by the two-commands replay.
@Suite("Command listener: live results after a command")
struct CoarseLiveTests {
    func live(_ source: String, _ text: String, _ start: Double, _ end: Double, at time: Double) -> TranscriptEvent {
        TranscriptEvent(source: source, text: text, isFinal: false, time: time,
                        pieces: [TimedText(text, start: start, end: end)], lag: 0.1)
    }

    func afterFirstCommand() -> Mic {
        var m = Mic()
        m.run(level: 0.6, until: 2)
        if let o = m.listener.handle(live("hi-IN", "oynova music band karu", 0.2, 1.9, at: m.time)) { m.outputs.append(o) }
        if let o = m.listener.handle(live("en-IN", "Oi Nova music band karo", 0.2, 1.9, at: m.time)) { m.outputs.append(o) }
        m.run(level: 0.05, until: 3.2)
        #expect(m.commands.count == 1)
        m.run(level: 0.05, until: 8)
        m.run(level: 0.6, until: 9)
        return m
    }

    @Test("A new live segment whose range starts early still wakes")
    func newSegmentWakes() {
        var m = afterFirstCommand()
        #expect(m.listener.handle(live("en-IN", " Hey Nova", 1.5, 9.0, at: m.time)) == .wake)
    }

    @Test("A live segment that continues the old sentence wakes on the new words only")
    func continuedSegment() {
        var m = afterFirstCommand()
        #expect(m.listener.handle(live("hi-IN", "oynova music band karo. he Nova open zen", 0.2, 9.0, at: m.time)) == .wake)
        m.run(level: 0.05, until: 10.2)
        #expect(m.commands.last == "open zen")
    }

    @Test("The old sentence repeated in a live result doesn't trigger again")
    func noDuplicate() {
        var m = afterFirstCommand()
        #expect(m.listener.handle(live("hi-IN", "oynova music band karu.", 0.2, 2.4, at: m.time)) == nil)
        #expect(!m.listener.isCapturing)
    }

    @Test("Prefix removal tolerates revised words", arguments: [
        ("oynova music band karu", "oynova music band karo. he Nova open zen", "he Nova open zen"),
        ("Oi Nova music band karo", "Hey Nova", "Hey Nova"),
        ("oynova music band karu", "oynova music band karu", ""),
    ])
    func prefix(old: String, text: String, expected: String) {
        #expect(CommandListener.removingPrefix(old, from: text) == expected)
    }
}

@Suite("English mode: Apple finals")
struct EnglishFinalsTests {
    @Test("Joins a command split over two finals, skipping late finals for earlier talk")
    func joins() {
        let finals = [
            RecognizedFinal("so I was saying", audioEnd: 9.0),   // earlier talk, arrived late
            RecognizedFinal("Hey, Nova.", audioEnd: 11.2),
            RecognizedFinal(" Open Zen. ", audioEnd: 12.5),
        ]
        let text = FinalTranscript.joinFinals(finals, after: 10.4)
        #expect(text == "Hey, Nova. Open Zen.")
        #expect(FinalTranscript.choose(whisper: text, apple: "open", wakeTriggered: true) == "Open Zen.")
    }

    @Test("No finals in time: fall back to the live text")
    func noFinals() {
        let text = FinalTranscript.joinFinals([RecognizedFinal("old", audioEnd: 1)], after: 10)
        #expect(text.isEmpty)
        #expect(FinalTranscript.choose(whisper: text, apple: "what is running on port", wakeTriggered: true)
                == "what is running on port")
    }
}

@Suite("Vocabulary fixer")
struct VocabularyFixerTests {
    @Test("Fixes real mishearings of app names", arguments: [
        ("opens in.", "open Zen"),
        ("play some kanya.", "play some Kanye."),
        ("va what time is it", "what time is it"),
        ("please I'm Kanye.", "play some Kanye"),
        ("open a new terminal in Ghosti.", "open a new terminal in Ghostty."),
        ("open the auth module in VS cold", "open the auth module in VS Code"),
        ("what's on local host 3000?", "what's on localhost 3000?"),
        ("Playmore", "play more"),
        ("playmore.", "play more."),
    ])
    func fixes(input: String, expected: String) {
        #expect(VocabularyFixer.fix(input) == expected)
    }

    @Test("Leaves ordinary commands alone", arguments: [
        "what's running on port 3000?", "pause the music.", "the meeting opens in five minutes",
    ])
    func leavesAlone(input: String) {
        #expect(VocabularyFixer.fix(input) == input)
    }
}
