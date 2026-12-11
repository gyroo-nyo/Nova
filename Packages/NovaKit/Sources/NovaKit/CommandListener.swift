/// A stretch of recognized text and the seconds of audio it covers.
public struct TimedText: Equatable, Sendable {
    public var text: String
    public var start: Double
    public var end: Double

    public init(_ text: String, start: Double, end: Double) {
        self.text = text
        self.start = start
        self.end = end
    }
}

/// One update from a speech recognizer. Several recognizers (e.g. en-IN and hi-IN)
/// run on the same audio; each sends its own events.
public struct TranscriptEvent: Equatable, Sendable {
    public var source: String
    public var text: String
    public var isFinal: Bool
    /// 0...1, only on final results.
    public var confidence: Double?
    /// Seconds, from a monotonic clock.
    public var time: Double
    /// The same text split into pieces with audio timestamps, when the recognizer provides them.
    /// Lets the listener drop words from audio it has already acted on.
    public var pieces: [TimedText]?
    /// How long ago (seconds) the end of this result's audio was spoken, when known.
    /// Final results can describe audio from 10+ seconds ago.
    public var lag: Double?

    public init(
        source: String,
        text: String,
        isFinal: Bool,
        confidence: Double? = nil,
        time: Double,
        pieces: [TimedText]? = nil,
        lag: Double? = nil
    ) {
        self.source = source
        self.text = text
        self.isFinal = isFinal
        self.confidence = confidence
        self.time = time
        self.pieces = pieces
        self.lag = lag
    }
}

public enum ListenerOutput: Equatable, Sendable {
    /// Wake word heard (or push-to-talk pressed): show the listening face.
    case wake
    /// Live text of the command so far.
    case partial(String)
    /// The finished command: Apple's best live text (may be empty when only the mic level
    /// noticed you talking). The audio window is in `CommandListener.lastCapture`, so a
    /// better recognizer (Whisper) can transcribe the whole clip.
    case command(String)
    /// Woke up but nothing was said in time.
    case cancelled
}

/// Turns a stream of transcripts into commands: waits for "Nova", captures what follows,
/// and decides when you've finished speaking.
///
/// When mic levels are being fed in (`hear(level:at:)`), the end of a command is decided by
/// voice activity: you've said something after the wake word, then gone quiet for
/// `voiceEndSilence`. Without levels it falls back to text timing.
///
/// Lessons from real use, each covered by a test:
/// - Live text can freeze mid-sentence ("kya" for over a second while "kar raha tu" was still
///   being said), so in voice mode a frozen transcript never ends the command.
/// - People say "oye Nova", pause, then speak. The wake word's own tail is not the command,
///   so the pause doesn't end it; a one-word scrap like "Ova" isn't a command either.
/// - Final results can arrive 7–11 seconds late (the Hindi recognizer especially), but live
///   ("volatile") text streams instantly. So the command ends when the live text stops
///   changing for `endSilence`, not when a final arrives.
/// - The Hindi recognizer handles Hinglish and is close on English, so its text is preferred.
/// - A late result for audio already acted on must never trigger a second command, so words
///   are filtered by audio timestamp.
public struct CommandListener: Sendable {
    public struct Config: Sendable {
        /// Recognizer names expected to report each sentence.
        public var sources: Set<String>
        /// Whose text wins when recognizers disagree and confidence isn't available yet.
        public var preferredSource: String?
        /// The command ends when the live text hasn't changed for this long.
        public var endSilence: Double = 1.0
        /// When every recognizer has sent a final result, finish immediately.
        /// After the first final, wait at most this long for the others.
        public var mergeWindow: Double = 0.6
        /// Give up if nothing is said this long after waking.
        public var wakeTimeout: Double = 8
        /// Hard cap on one command (background talk could otherwise keep it open forever).
        public var maxCommandDuration: Double = 20
        /// Voice mode: the command ends after this much quiet once you've spoken.
        public var voiceEndSilence: Double = 0.8
        /// A wake word in a result about audio older than this is stale: ignore it.
        /// (Real log: a final "Vainuva" arrived 11s late and woke Nova out of nowhere.)
        public var maxWakeLag: Double = 3
        /// A "hey Nova" in the middle of talk counts while it's among the last this many words
        /// of the live text (just said, not something from a while back).
        public var midwayWakeWords: Int = 6
        /// With mic levels: a wake word only counts if the mic heard a voice this recently.
        public var wakeNeedsVoiceWithin: Double = 3
        /// Voice mode: this much talking after the wake word counts as a command on its own.
        public var minSpeech: Double = 0.5
        /// Voice mode: right after the wake word the mic still hears "…va"; ignore that long.
        public var wakeTail: Double = 0.3
        /// Voice mode: if the live text hasn't changed for this long, end even if the mic still
        /// hears something (steady background noise must not keep Nova listening).
        public var stalledTextLimit: Double = 4
        /// Levels older than this mean the mic level isn't being fed; use text timing.
        public var levelStaleAfter: Double = 0.5
        /// When results carry no timestamps, ignore new wake-ups this long after a command.
        public var cooldown: Double = 1.0

        public init(sources: Set<String>, preferredSource: String? = nil) {
            self.sources = sources
            self.preferredSource = preferredSource
        }
    }

    private struct Candidate {
        var text: String
        var confidence: Double
    }

    /// The audio a finished command came from, in the same clock as event times.
    public struct Capture: Equatable, Sendable {
        public var start: Double
        public var end: Double
        /// True for push-to-talk, false when "hey/oye Nova" started it.
        public var manual: Bool
        /// Where the utterance with the wake word began in the recognizer's audio stream
        /// (seconds), when the recognizer gave timestamps. Far more precise than `start`,
        /// which is when the wake word was *noticed*, often after the whole sentence.
        public var streamStart: Double?
    }

    public let config: Config
    private let matcher = WakeWordMatcher()
    private var wokeAt: Double?
    private var manual = false
    private var wakeStreamStart: Double?
    private var activity = VoiceActivity()
    private var lastLevelAt = -Double.infinity
    private var lastVoiceAt = -Double.infinity
    /// Seconds of voice heard after the wake word (minus its tail).
    private var voicedSinceWake = 0.0
    /// Where the last finished command's audio was.
    public private(set) var lastCapture: Capture?
    private var finals: [String: Candidate] = [:]
    private var partials: [String: String] = [:]
    private var firstFinalAt: Double?
    private var lastChangeAt: Double = 0
    private var captureAudioEnd = -Double.infinity
    /// Audio before this point (seconds) has been used for a command; its words are ignored.
    private var consumedAudioUntil = -Double.infinity
    private var ignoreUntil = -Double.infinity
    /// Each recognizer's full text when the last command finished. Live results come as one
    /// run whose time range starts back at the previous sentence, so their already-used
    /// words are removed by matching this text instead of by timestamp.
    private var consumedText: [String: String] = [:]
    /// Each recognizer's latest full text during the current capture.
    private var rawText: [String: String] = [:]

    public init(config: Config) { self.config = config }

    public var isCapturing: Bool { wokeAt != nil }

    /// Push-to-talk: start capturing without needing the wake word.
    public mutating func startManually(now: Double) -> ListenerOutput {
        reset()
        wokeAt = now
        manual = true
        lastChangeAt = now
        return .wake
    }

    /// Push-to-talk on a held key: silence doesn't end it, letting go (`release`) does.
    public private(set) var held = false

    public mutating func startHeld(now: Double) -> ListenerOutput {
        let output = startManually(now: now)
        held = true
        return output
    }

    /// The key came up: the command ends here, whatever was said.
    public mutating func release(now: Double) -> ListenerOutput? {
        guard held, wokeAt != nil else { return nil }
        return finish(at: now, allowEmpty: true)
    }

    /// Feed the mic level (0...1) every time it's measured. Enables voice-mode endings.
    public mutating func hear(level: Double, at time: Double) {
        let step = lastLevelAt > -Double.infinity ? min(max(time - lastLevelAt, 0), 0.25) : 0
        lastLevelAt = time
        guard activity.update(level) else { return }
        lastVoiceAt = time
        if let wokeAt, time >= wokeAt + (manual ? 0 : config.wakeTail) {
            voicedSinceWake += step
        }
    }

    public mutating func cancel() { reset() }

    /// The recognizer restarted, so its audio timestamps begin at zero again. Without this,
    /// "already used up to 50s" would silently drop every new word (Nova goes deaf).
    public mutating func audioClockRestarted() {
        reset()
        consumedAudioUntil = -Double.infinity
        ignoreUntil = -Double.infinity
        consumedText = [:]
    }

    public mutating func handle(_ event: TranscriptEvent) -> ListenerOutput? {
        let text = freshText(of: event)
        guard !text.isEmpty else {
            if !event.text.isEmpty, wokeAt == nil {
                let spans = (event.pieces ?? []).map { "\($0.start)-\($0.end)" }.joined(separator: ",")
                lastWakeRejection = "audio already used (before \(consumedAudioUntil); pieces \(spans))"
            }
            return nil
        }

        guard wokeAt != nil else {
            // Dormant: only the wake word matters: at the start of what was heard, or just
            // said in the middle of talking ("…hey Jemina, hey Nova, ask Claude").
            let midway = matcher.match(text) == nil
            guard let match = matcher.match(text) ?? matcher.matchMidway(text, within: config.midwayWakeWords) else {
                if matcher.match(event.text) != nil { lastWakeRejection = "already used that audio (text left: \(text))" }
                return nil
            }
            if event.time < ignoreUntil { lastWakeRejection = "cooldown"; return nil }
            if let lag = event.lag, lag > config.maxWakeLag { lastWakeRejection = "stale result"; return nil }
            if usesLevels(at: event.time), event.time - lastVoiceAt > config.wakeNeedsVoiceWithin {
                lastWakeRejection = "no voice for \(Int(event.time - lastVoiceAt))s"
                return nil
            }
            wokeAt = event.time
            manual = false
            wakeStreamStart = midway ? Self.wakeStart(in: freshPieces(of: event)) : freshPieces(of: event)?.first?.start
            lastChangeAt = event.time
            noteAudio(of: event)
            let output = store(event, command: match.command)
            if case .command = output { return output }
            return .wake
        }

        noteAudio(of: event)
        // Earlier talk stays in the recognizer's text: keep only what follows the wake word.
        return store(event, command: matcher.match(text)?.command ?? matcher.matchMidway(text)?.command ?? text)
    }

    /// Where "hey Nova" starts in the audio (the greeting's piece, or Nova's), so the clip for
    /// Whisper leaves out the talk before it.
    static func wakeStart(in pieces: [TimedText]?) -> Double? {
        guard let pieces, let i = pieces.lastIndex(where: { piece in
            piece.text.split { !$0.isLetter && !$0.isNumber }.contains { WakeWordMatcher.soundsLikeNova(String($0)) }
        }) else { return pieces?.first?.start }
        let before = i > 0 ? pieces[i - 1].text.lowercased().filter(\.isLetter) : ""
        return WakeWordMatcher.greetings.contains(before) ? pieces[i - 1].start : pieces[i].start
    }

    /// Call regularly (e.g. every 0.2s) so the end of speech and timeouts are noticed.
    public mutating func tick(now: Double) -> ListenerOutput? {
        guard let wokeAt else { return nil }

        if now - wokeAt >= config.maxCommandDuration {
            return finish(at: now, allowEmpty: hasSpoken) ?? cancelled()
        }
        if held { return nil }
        if usesLevels(at: now) {
            if hasSpoken {
                if now - lastVoiceAt >= config.voiceEndSilence { return finish(at: now, allowEmpty: true) }
                if hasRealText, now - lastChangeAt >= config.stalledTextLimit { return finish(at: now, allowEmpty: true) }
                return nil
            }
            return now - wokeAt >= config.wakeTimeout ? cancelled() : nil
        }

        // Text timing (no mic levels).
        let hasText = !bestText.isEmpty
        if let first = firstFinalAt, now - first >= config.mergeWindow, hasText {
            return finish(at: now)
        }
        if hasText, now - lastChangeAt >= config.endSilence {
            return finish(at: now)
        }
        if !hasText, now - wokeAt >= config.wakeTimeout {
            return cancelled()
        }
        return nil
    }

    /// Why the last wake word was ignored, for the log.
    public private(set) var lastWakeRejection: String?

    /// When the mic last heard a voice.
    public var lastVoiceTime: Double { lastVoiceAt }

    /// Voice mode: you've spoken after the wake word and have now been quiet for `after`
    /// seconds, but not long enough to end the command. A good moment to start transcribing
    /// early; if you stay quiet, the result is ready sooner.
    public func isPausing(now: Double, after: Double = 0.35) -> Bool {
        wokeAt != nil && usesLevels(at: now) && hasSpoken && now - lastVoiceAt >= after
    }

    /// The capture so far, as it would be if it ended now.
    public func pendingCapture(now: Double) -> Capture? {
        wokeAt.map { Capture(start: $0, end: now, manual: manual, streamStart: wakeStreamStart) }
    }

    /// Voice mode: has the user said something after the wake word? Either the mic heard
    /// enough talking, or the recognizer heard a real word (which can arrive after you've
    /// already stopped, when the wake word and the command come in one late update).
    private var hasSpoken: Bool {
        voicedSinceWake >= config.minSpeech || hasRealText
    }

    /// Live text with at least one actual word, not just fillers and scraps of the wake
    /// word ("Oi, Ova", "Novauva", "a").
    private var hasRealText: Bool {
        bestText
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .contains { !Self.isScrap($0.lowercased()) }
    }

    static func isScrap(_ word: String) -> Bool {
        let fillers: Set<String> = ["oi", "oye", "hey", "hi", "ok", "okay", "arre", "haan", "ji", "hmm", "uh", "um"]
        if word.count <= 2 || fillers.contains(word) || WakeWordMatcher.soundsLikeNova(word) { return true }
        // Bits of "Nova" the recognizer splits off: "Ova", "nava", "Novauva".
        return word.contains("nov") || word.contains("nav") || (word.hasSuffix("va") && word.count <= 5)
    }

    private func usesLevels(at now: Double) -> Bool {
        now - lastLevelAt <= config.levelStaleAfter
    }

    private mutating func cancelled() -> ListenerOutput {
        reset()
        return .cancelled
    }

    // MARK: - Private

    /// Pieces that contain any audio after what was already used.
    private func freshPieces(of event: TranscriptEvent) -> [TimedText]? {
        event.pieces?.filter { $0.end > consumedAudioUntil + 0.05 }
    }

    /// The event's text, minus words from audio that was already used for a command.
    private func freshText(of event: TranscriptEvent) -> String {
        guard let pieces = freshPieces(of: event), consumedAudioUntil > -Double.infinity else {
            return event.text.trimmingTrailingSpace()
        }
        guard let first = pieces.first else { return "" }
        let text = pieces.map(\.text).joined().trimmingLeadingAndTrailingSpace()
        // A piece that started before the used audio (a live result's coarse range) may
        // repeat the last command's words at its start: strip them by text.
        guard first.start < consumedAudioUntil - 0.05, let old = consumedText[event.source] else { return text }
        return Self.removingPrefix(old, from: text)
    }

    /// Drops the words of `old` from the start of `text`, tolerating the small revisions live
    /// results make ("karo" → "karu"). If `text` doesn't start like `old`, it's all new.
    static func removingPrefix(_ old: String, from text: String) -> String {
        func norm(_ w: Substring) -> String { String(w.lowercased().filter { $0.isLetter || $0.isNumber }) }
        let oldWords = old.split(whereSeparator: \.isWhitespace).map(norm).filter { !$0.isEmpty }
        let tokens = text.split(whereSeparator: \.isWhitespace)
        guard !oldWords.isEmpty else { return text }
        func similar(_ a: String, _ b: String) -> Bool {
            a == b || (a.count >= 3 && b.count >= 3 && a.prefix(3) == b.prefix(3))
        }
        var i = 0, j = 0, matched = 0
        while i < tokens.count, j < oldWords.count {
            let word = norm(tokens[i])
            if word.isEmpty { i += 1; continue }
            if j == 0, !similar(word, oldWords[0]) { return text } // starts differently: all new
            if similar(word, oldWords[j]) { matched += 1 }
            i += 1
            j += 1
        }
        // Mostly the same words, in the same order: that's the old sentence (or the start of it).
        guard j > 0, matched * 4 >= j * 3 else { return text }
        return tokens[i...].joined(separator: " ")
    }

    private mutating func noteAudio(of event: TranscriptEvent) {
        rawText[event.source] = event.text
        if let end = event.pieces?.map(\.end).max() { captureAudioEnd = max(captureAudioEnd, end) }
    }

    private mutating func store(_ event: TranscriptEvent, command: String) -> ListenerOutput? {
        if event.isFinal {
            // "Hey Nova" alone, then a pause: keep listening for the next sentence.
            guard !command.isEmpty else { return nil }
            finals[event.source] = Candidate(text: command, confidence: event.confidence ?? 0)
            if firstFinalAt == nil { firstFinalAt = event.time }
            lastChangeAt = event.time
            // In voice mode the mic decides when you're done; a final can come mid-sentence.
            if !held, config.sources.isSubset(of: Set(finals.keys)), !usesLevels(at: event.time) {
                return finish(at: event.time)
            }
            return .partial(bestText)
        }
        if partials[event.source] != command {
            partials[event.source] = command
            lastChangeAt = event.time
        }
        return bestText.isEmpty ? nil : .partial(bestText)
    }

    /// The best current guess: all finals in → most confident; otherwise the preferred
    /// recognizer's latest text; otherwise whatever we have.
    private var bestText: String {
        if config.sources.isSubset(of: Set(finals.keys)),
           let best = finals.values.max(by: { $0.confidence < $1.confidence }) {
            return best.text
        }
        if let preferred = config.preferredSource {
            let text = finals[preferred]?.text ?? partials[preferred] ?? ""
            if !text.isEmpty { return text }
        }
        if let best = finals.values.max(by: { $0.confidence < $1.confidence }) { return best.text }
        return partials.values.max { $0.count < $1.count } ?? ""
    }

    private mutating func finish(at time: Double, allowEmpty: Bool = false) -> ListenerOutput? {
        let best = bestText
        let audioEnd = captureAudioEnd
        let capture = wokeAt.map { Capture(start: $0, end: time, manual: manual, streamStart: wakeStreamStart) }
        let rawTextAtFinish = rawText
        reset()
        guard !best.isEmpty || allowEmpty else { return nil }
        lastCapture = capture
        if audioEnd > -Double.infinity {
            consumedAudioUntil = max(consumedAudioUntil, audioEnd)
            consumedText = rawTextAtFinish
        } else {
            ignoreUntil = time + config.cooldown
        }
        return .command(best)
    }

    private mutating func reset() {
        wokeAt = nil
        rawText = [:]
        manual = false
        held = false
        wakeStreamStart = nil
        voicedSinceWake = 0
        finals = [:]
        partials = [:]
        firstFinalAt = nil
        captureAudioEnd = -Double.infinity
    }
}
