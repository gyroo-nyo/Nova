@preconcurrency import AVFoundation
import Foundation
import NovaKit
import Observation

/// Connects the microphone to the face: "hey/oye Nova" or ⌥Space wakes it, it captures
/// the command, and shows what it heard. Phase 3 replaces `handle(command:)` with the brain.
///
/// English mode (the default): Apple's English recognizer spots the wake word and shows live
/// words; the mic level decides when you've finished; then Apple is told to finalize at once
/// and its final text is the command.
///
/// Hinglish mode (`NOVA_HINGLISH=1`, parked for now): a Hindi recognizer runs too, and
/// Whisper transcribes the whole clip for the final text.
///
/// Every wait has a deadline, so Nova can't get stuck.
@MainActor
@Observable
final class VoiceController {
    private(set) var isWakeWordOn = false
    private(set) var lastError: String?
    /// The latest thing either recognizer heard, wake word or not. Shown in the menu for debugging.
    private(set) var lastHeard: String?
    /// Shown in the menu: whether Whisper is loading, ready or off.
    private(set) var whisperStatus = "not loaded"

    /// Hinglish mode: Hindi recognizer + Whisper (more accurate, ~600 MB in memory). Set from the
    /// menu; takes effect on the next launch.
    static let hinglish = ProcessInfo.processInfo.environment["NOVA_HINGLISH"] == "1" || UserDefaults.standard.bool(forKey: "hinglish")

    private let model: HUDModel
    /// Set by the app delegate; does the work for each command.
    var assistant: Assistant?
    private let engine = SpeechEngine(locales: hinglish ? ["en-IN", "hi-IN"] : ["en-IN"])
    private var listener = CommandListener(config: .init(
        sources: hinglish ? ["en-IN", "hi-IN"] : ["en-IN"],
        preferredSource: hinglish ? "hi-IN" : "en-IN" // Hindi handles Hinglish far better
    ))
    /// Apple's recent final results, so a command's finals can be collected when it ends.
    private var recentFinals: [RecognizedFinal] = []
    private var ticker: Task<Void, Never>?
    private var resetTask: Task<Void, Never>?
    private let whisper = WhisperTranscriber()
    /// Bumped on every wake and command; a transcription for an older one is dropped.
    private var generation = 0
    /// Where the previous command's audio ended, so a clip never re-reads it.
    private var lastClipEnd = -Double.infinity

    /// When the recognizer gave no timestamp for the wake word: how far back from the moment
    /// it was noticed to start the clip. It can be noticed only after the whole sentence.
    static let preRoll = 4.0
    static let whisperDeadline = 8.0
    /// English mode: how long to wait for Apple to finalize after you stop talking.
    static let finalizeDeadline = 1.5

    init(model: HUDModel) {
        self.model = model
        engine.onTranscript = { [weak self] event in self?.receive(event) }
        engine.onLevel = { [weak self] level in
            guard let self else { return }
            self.listener.hear(level: level, at: self.now)
            if self.listener.isCapturing { self.model.micLevel = level }
        }
    }

    /// Capturing a command or transcribing one. False means back to waiting for the wake word.
    var isBusy: Bool { listener.isCapturing || transcribing }
    private var transcribing = false

    /// Whisper started early, at the first short pause, on the clip up to `clipEnd`.
    private struct Early {
        let wokeAt: Double
        let clipEnd: Double
        let task: Task<String?, Never>
    }
    private var early: Early?

    /// When he asked you something, his question stays on screen while he listens for your answer.
    private var followUp: String?
    /// Follow-ups in a row (0 = this capture started with the wake word or ⌥Space).
    private var followUpTurn = 0

    /// When you stopped talking (uptime), for the request's "hearing" time in History.
    private var speechEndedAt: Double?

    /// Self-test hooks: called with each final command, or "" when a wake was cancelled.
    var onOutcome: (@MainActor (String) -> Void)?

    /// Starts listening for the wake word. With `replaying`, a file stands in for the mic.
    func turnOn(replaying file: URL? = nil) async {
        do {
            model.show(.thinking, HUDContent(reply: "Getting my ears ready…", meta: "first run downloads speech models"))
            try await engine.start(replaying: file)
            listener.audioClockRestarted()
            isWakeWordOn = true
            lastError = nil
            model.show(.idle)
            startTicker()
            if Self.hinglish, file == nil { Task { await loadWhisper() } }
            if !Self.hinglish { whisperStatus = "off (English mode)" }
        } catch {
            isWakeWordOn = false
            lastError = error.localizedDescription
            show(.failure, HUDContent(reply: "I can't hear you yet.", output: [error.localizedDescription]), for: 8)
        }
    }

    func turnOff() async {
        ticker?.cancel()
        listener.cancel()
        await engine.stop()
        isWakeWordOn = false
        model.micLevel = nil
        model.show(.muted)
    }

    /// ⌥Space: listen now, no wake word needed.
    func listenNow() {
        guard isWakeWordOn else {
            Task { await turnOn(); if isWakeWordOn { listenNow() } }
            return
        }
        followUpTurn = 0
        apply(listener.startManually(now: now))
    }

    /// Loads Whisper in the background (downloads ~600 MB on first run). Until it's ready,
    /// commands use Apple's text.
    func loadWhisper() async {
        whisperStatus = "loading…"
        await whisper.load()
        whisperStatus = await whisper.status.label
    }

    // MARK: - Private

    private var now: Double { ProcessInfo.processInfo.systemUptime }

    /// `NOVA_TRACE=1`: log every recognizer result as it arrives (for wake-latency debugging).
    private static let trace = ProcessInfo.processInfo.environment["NOVA_TRACE"] != nil

    private func receive(_ event: TranscriptEvent) {
        if Self.trace {
            novaLog.info("trace [\(event.source, privacy: .public)] \(event.isFinal ? "final" : "live", privacy: .public) lag \(event.lag ?? -1, format: .fixed(precision: 1), privacy: .public)s: \(String(event.text.suffix(60)), privacy: .public)")
        }
        if !event.text.isEmpty { lastHeard = "\(event.source): \(event.text)" }
        if event.isFinal, !event.text.isEmpty {
            recentFinals.append(RecognizedFinal(event.text, audioEnd: event.time - (event.lag ?? 0)))
            recentFinals.removeAll { $0.audioEnd < event.time - 30 }
        }
        let wasCapturing = listener.isCapturing
        let output = listener.handle(event)
        if !wasCapturing, output != nil { followUpTurn = 0 } // "hey Nova" starts fresh
        if !wasCapturing, output == nil, WakeWordMatcher().match(event.text) != nil {
            novaLog.info("wake word ignored (\(event.isFinal ? "final" : "live", privacy: .public), lag \(event.lag ?? -1, format: .fixed(precision: 1), privacy: .public)s, \(self.listener.lastWakeRejection ?? "?", privacy: .public)): \(event.text, privacy: .public)")
        }
        if let output { apply(output) }
    }

    private func startTicker() {
        ticker?.cancel()
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                guard let self else { return }
                if let output = self.listener.tick(now: self.now) { self.apply(output) }
                if Self.hinglish { self.startEarlyTranscriptionIfPausing() }
            }
        }
    }

    private func apply(_ output: ListenerOutput) {
        novaLog.info("listener: \(String(describing: output), privacy: .public)")
        resetTask?.cancel()
        switch output {
        case .wake:
            generation += 1 // a newer request wins over one still being transcribed
            dropEarly()
            model.show(.listening, followUp.map { HUDContent(reply: $0) } ?? .empty)
            followUp = nil
        case let .partial(text):
            // Show the words live, so you can see what Nova is hearing as you talk.
            model.show(.listening, HUDContent(transcript: text))
        case let .command(text):
            model.micLevel = nil
            finish(appleText: text)
        case .cancelled:
            dropEarly()
            model.micLevel = nil
            model.show(.idle)
            onOutcome?("")
        }
    }

    /// Where a capture's clip starts: where the wake utterance began (from the recognizer's
    /// word timestamps) with a little margin, else a fixed look-back; never before the
    /// previous command's audio.
    private func clipStart(for capture: CommandListener.Capture) -> Double {
        let wakeAt = capture.streamStart.flatMap { engine.ring.clockTime(atStreamTime: $0) }
        let guess = capture.manual ? capture.start - 0.3 : (wakeAt.map { $0 - 0.4 } ?? capture.start - Self.preRoll)
        return max(guess, lastClipEnd)
    }

    private func transcribe(_ samples: [Float]) -> Task<String?, Never> {
        Task { [whisper] in
            let heard = await withDeadline(seconds: Self.whisperDeadline) {
                try await whisper.transcribe(samples)
            } ?? nil
            if heard == nil { Self.saveForDebugging(samples) }
            return heard
        }
    }

    /// When Whisper hears nothing, the clip it got goes to ~/Library/Caches/Nova/empty-clip.wav
    /// (overwritten each time) so it can be listened to.
    nonisolated static func saveForDebugging(_ samples: [Float]) {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appending(path: "Nova")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        guard let format = AVAudioFormat(standardFormatWithSampleRate: 16000, channels: 1),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)),
              let file = try? AVAudioFile(forWriting: dir.appending(path: "empty-clip.wav"), settings: format.settings) else { return }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        samples.withUnsafeBufferPointer { buffer.floatChannelData![0].update(from: $0.baseAddress!, count: samples.count) }
        try? file.write(from: buffer)
        let peak = samples.map(abs).max() ?? 0
        novaLog.error("whisper heard nothing: \(Double(samples.count) / 16000, format: .fixed(precision: 2), privacy: .public)s clip, peak \(peak, format: .fixed(precision: 3), privacy: .public), saved to empty-clip.wav")
    }

    /// At the first short pause, start Whisper on the clip so far. If you stay quiet, the
    /// command ends 0.45s later and this result is (nearly) ready; if you keep talking, it's
    /// thrown away and a new one starts at the next pause.
    private func startEarlyTranscriptionIfPausing() {
        let now = self.now
        if let early, listener.lastVoiceTime > early.clipEnd {
            early.task.cancel() // you kept talking
            self.early = nil
        }
        guard early == nil, listener.isPausing(now: now), let capture = listener.pendingCapture(now: now) else { return }
        let samples = engine.ring.clip(from: clipStart(for: capture), to: now)
        early = Early(wokeAt: capture.start, clipEnd: now, task: transcribe(samples))
    }

    private func dropEarly() {
        early?.task.cancel()
        early = nil
    }

    /// You've stopped talking: get the final text (Apple's finals in English mode, Whisper in
    /// Hinglish mode), each with a deadline, then act on it.
    private func finish(appleText: String) {
        guard let capture = listener.lastCapture else { return handle(command: appleText) }
        generation += 1
        let generation = generation
        let start = clipStart(for: capture)
        lastClipEnd = capture.end
        speechEndedAt = now
        model.show(.thinking, appleText.isEmpty ? .empty : HUDContent(transcript: appleText))

        if !Self.hinglish {
            transcribing = true
            let finishedAt = now
            Task { [engine] in
                defer { if generation == self.generation { transcribing = false } }
                // Make Apple finish its result now instead of 1–3s later.
                _ = await withDeadline(seconds: Self.finalizeDeadline) { await engine.finalizeNow() }
                try? await Task.sleep(for: .milliseconds(60)) // let the results arrive
                guard generation == self.generation else { return }
                let finals = FinalTranscript.joinFinals(recentFinals, after: start)
                let waited = ProcessInfo.processInfo.systemUptime - finishedAt
                novaLog.info("apple final ready \(waited, format: .fixed(precision: 2), privacy: .public)s after end of speech: \(finals, privacy: .public)")
                conclude(heard: finals.isEmpty ? nil : finals, appleText: appleText, capture: capture)
            }
            return
        }

        // Reuse the early transcription if nothing was said after its clip ended.
        let job: Task<String?, Never>
        let reused: Bool
        if let early, early.wokeAt == capture.start, listener.lastVoiceTime <= early.clipEnd {
            job = early.task
            reused = true
        } else {
            dropEarly()
            job = transcribe(engine.ring.clip(from: start, to: capture.end))
            reused = false
        }
        early = nil
        let finishedAt = now

        transcribing = true
        Task {
            defer { if generation == self.generation { transcribing = false } }
            let heard = await job.value
            let waited = ProcessInfo.processInfo.systemUptime - finishedAt
            novaLog.info("whisper \(reused ? "(started early)" : "", privacy: .public) ready \(waited, format: .fixed(precision: 2), privacy: .public)s after end of speech: \(heard ?? "<none>", privacy: .public)")

            guard generation == self.generation else {
                novaLog.info("dropped a stale transcription")
                return
            }
            conclude(heard: heard, appleText: appleText, capture: capture)
        }
    }

    /// Picks the command from the whole-utterance text (`heard`) and the live text, and acts.
    private func conclude(heard: String?, appleText: String, capture: CommandListener.Capture) {
        if followUpTurn > 0, !FollowUp.accepts(heard: heard, turn: followUpTurn) {
            novaLog.notice("follow-up ignored (turn \(self.followUpTurn, privacy: .public), clip heard: \(heard ?? "<none>", privacy: .public)): \(appleText, privacy: .public)")
            followUpTurn = 0
            model.show(isWakeWordOn ? .idle : .muted)
            onOutcome?("")
            return
        }
        let command = VocabularyFixer.fix(FinalTranscript.choose(whisper: heard, apple: appleText, wakeTriggered: !capture.manual))
        lastHeard = "final: \(command)"
        novaLog.notice("final command: \(command, privacy: .public) (live: \(appleText, privacy: .public))")

        if command.isEmpty {
            // No command (only the wake word, or noise). The listener already waited for you
            // after the wake word, so this was most likely a false wake.
            if !listener.isCapturing { model.show(isWakeWordOn ? .idle : .muted) }
            onOutcome?("")
            return
        }
        handle(command: command)
        onOutcome?(command)
    }

    /// Runs a typed command as if it was heard (`-runCommand "fix this"`, to record him).
    func run(_ command: String) { handle(command: command) }

    private func handle(command: String) {
        guard let assistant else { return }
        let generation = generation
        model.show(.thinking, HUDContent(transcript: command))
        model.working = Router.route(command).isSlow
        let startedAt = now
        let hearing = speechEndedAt.map { startedAt - $0 }.flatMap { $0 < 15 ? $0 : nil } // stale: a wake with no command
        speechEndedAt = nil
        Task {
            var (state, content) = await assistant.handle(command)
            HistoryStore.shared.add(HistoryEntry(
                heard: command, reply: content.reply ?? content.output.first,
                outcome: String(describing: state), hearing: hearing, doing: now - startedAt))
            // Keep what he heard above the reply, so a mishearing is obvious.
            if content.transcript == nil { content.transcript = command }
            guard generation == self.generation else { return } // you started a new request
            // Long enough for him to stroll the whole reply and hop back up.
            let layout = PillLayout(state: state, content: content, notch: model.notch)
            let stay = Talk.holdTime(reply: content.reply ?? "", pillWidth: layout.width, shoulder: layout.shoulder)
            // A finished job (success) just needs the reply read; a spoken one waits for his whole stroll.
            let hold = state == .failure ? 10 : state == .success ? Talk.readingTime(of: content.reply ?? "") + 0.6 : stay + 0.4
            var chatting = false
            if case .chat = Router.route(command) { chatting = !Router.endsChat(command) }
            if state == .speaking, let reply = content.reply, chatting || reply.hasSuffix("?") {
                // A conversation: once you've had time to read his reply, he listens for yours, no
                // wake word needed. It ends after 8s of silence or when you say bye.
                let wait = stay + 0.4 // he is back on his seat by then
                model.show(state, content)
                resetTask = Task { [weak self] in
                    try? await Task.sleep(for: .seconds(wait))
                    guard !Task.isCancelled, let self, self.isWakeWordOn, !self.isBusy else { return }
                    self.followUp = reply
                    self.followUpTurn += 1
                    self.apply(self.listener.startManually(now: self.now))
                }
            } else {
                show(state, content, for: hold)
            }
        }
    }

    private func show(_ state: FaceState, _ content: HUDContent, for seconds: Double) {
        model.show(state, content)
        resetTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled, let self else { return }
            self.model.show(self.isWakeWordOn ? .idle : .muted)
        }
    }
}
