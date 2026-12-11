import Accelerate
@preconcurrency import AVFoundation
import CoreAudio
import CoreMedia
import NovaKit
import OSLog
import Speech

/// `log stream --predicate 'subsystem == "dev.nova.Nova"'` shows these live.
let novaLog = Logger(subsystem: "dev.nova.Nova", category: "voice")

/// Continuous on-device speech recognition from the microphone.
/// English mode runs one English (India) recognizer. Hinglish mode adds a Hindi one, which
/// writes Hinglish in Latin letters ("kya dikkat hai").
@MainActor
final class SpeechEngine {
    let locales: [String]

    /// Words Apple's recognizer should expect: Nova's name and the apps you'll mention.
    static let vocabulary = [
        "Nova", "Hey Nova", "Zen", "Zen browser", "Ghostty", "VS Code", "Apple Music",
        "Discord", "localhost", "port", "PR", "repo", "branch", "npm", "Xcode",
        "ChatGPT", "Claude", "Gemini", "Stremio", "send this error to ChatGPT", "send this error to Claude",
        "send this error to Gemini", "what's wrong here", "kya dikkat hai", "fix this", "fix the code", "fix it", "tell him", "paste it", "I want to watch",
        "play some", "Kanye West", "Kanye", "Michael Jackson", "Travis Scott", "Frank Ocean", "Drake", "The Weeknd",
        "Daft Punk", "Gorillaz", "Tyler, The Creator", "Tame Impala", "Kendrick Lamar", "play more",
        "BLACKPINK", "play BLACKPINK",
    ]

    init(locales: [String]) {
        self.locales = locales
    }

    enum Failure: LocalizedError {
        case micDenied, noInput, unsupported(String)

        var errorDescription: String? {
            switch self {
            case .micDenied: "Microphone access is off. Turn it on in System Settings → Privacy & Security → Microphone."
            case .noInput: "No microphone found."
            case let .unsupported(locale): "On-device speech recognition isn't available for \(locale)."
            }
        }
    }

    /// Called on the main actor for every recognizer update.
    var onTranscript: @MainActor (TranscriptEvent) -> Void = { _ in }
    /// Mic level 0...1, about 12 times a second.
    var onLevel: @MainActor (Double) -> Void = { _ in }
    /// The last 30s of mic audio at 16 kHz, for Whisper. Times are `systemUptime`.
    let ring = AudioRing(seconds: 30)

    /// Replaced at every stop: an engine kept through sleep holds the old device ID, and on wake
    /// Apple's input unit spins on it forever while `inputFormat` waits on it (froze Nova 11 Dec).
    private var audioEngine = AVAudioEngine()
    private var analyzer: SpeechAnalyzer?
    private var input: AsyncStream<AnalyzerInput>.Continuation?
    private var resultTasks: [Task<Void, Never>] = []
    private var targetFormat: AVAudioFormat?
    private var configObserver: (any NSObjectProtocol)?
    private var watchdog: Task<Void, Never>?
    /// Last time the mic delivered audio. If it goes quiet, the engine has stopped.
    private var lastAudioAt = ProcessInfo.processInfo.systemUptime
    /// Watchdog restarts since audio last arrived; each next one waits longer (Power.micRetryDelay).
    private var failedRestarts = 0
    private(set) var isRunning = false
    /// Set when a file is played through the pipeline instead of the mic (self-test).
    private var replayTask: Task<Void, Never>?

    /// Listens to the microphone.
    func start() async throws {
        try await start(replaying: nil)
    }

    /// With a file, plays it through exactly the same path as mic audio (same tap, levels,
    /// recognizers and audio buffer) in real time, framed by silence, then keeps feeding
    /// silence. Used by the end-to-end self-test.
    func start(replaying file: URL?) async throws {
        guard !isRunning else { return }
        if file == nil {
            guard await AVAudioApplication.requestRecordPermission() else { throw Failure.micDenied }
        }

        var transcribers: [SpeechTranscriber] = []
        for id in locales {
            let locale = Locale(identifier: id)
            guard await SpeechTranscriber.supportedLocales.contains(where: { $0.identifier(.bcp47) == id }) else {
                throw Failure.unsupported(id)
            }
            transcribers.append(SpeechTranscriber(
                locale: locale,
                transcriptionOptions: [],
                reportingOptions: [.volatileResults, .fastResults],
                attributeOptions: [.transcriptionConfidence, .audioTimeRange]
            ))
        }

        // First run downloads the on-device models (Hindi is ~100 MB); later runs are instant.
        if let request = try await AssetInventory.assetInstallationRequest(supporting: transcribers) {
            try await request.downloadAndInstall()
        }

        guard let targetFormat = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: transcribers) else {
            throw Failure.unsupported(locales.joined(separator: ", "))
        }

        // The recognizer's timestamps start at zero for this new stream; so does the buffer's map.
        ring.restartStream()
        let analyzer = SpeechAnalyzer(modules: transcribers)
        let context = AnalysisContext()
        // Your Stremio titles and games too, so "Steel Ball Run" isn't heard as "steel golden". Read off the main thread.
        let names = await Task.detached { Stremio.library().map(\.name) + Games.installed().filter(\.isGame).map(\.title) }.value
        context.contextualStrings[.general] = Self.vocabulary + names
        try? await analyzer.setContext(context)
        let (stream, continuation) = AsyncStream.makeStream(of: AnalyzerInput.self)
        self.analyzer = analyzer
        self.input = continuation

        for (id, transcriber) in zip(locales, transcribers) {
            resultTasks.append(Task { [weak self] in
                do {
                    for try await result in transcriber.results {
                        let now = ProcessInfo.processInfo.systemUptime
                        let pieces = Self.timedPieces(result.text)
                        // How long ago this result's audio ended: finals can be 10s+ late.
                        let lag = pieces?.map(\.end).max()
                            .flatMap { self?.ring.clockTime(atStreamTime: $0) }
                            .map { now - $0 }
                        let event = TranscriptEvent(
                            source: id,
                            text: String(result.text.characters),
                            isFinal: result.isFinal,
                            confidence: Self.meanConfidence(result.text),
                            time: now,
                            pieces: pieces,
                            lag: lag
                        )
                        if result.isFinal {
                            novaLog.info("[\(id, privacy: .public)] final \(event.confidence ?? -1, privacy: .public): \(event.text, privacy: .public)")
                        }
                        self?.onTranscript(event)
                    }
                    novaLog.error("[\(id, privacy: .public)] recognizer finished")
                } catch {
                    novaLog.error("[\(id, privacy: .public)] recognizer stopped: \(error.localizedDescription, privacy: .public)")
                }
            })
        }

        self.targetFormat = targetFormat
        do {
            try await analyzer.start(inputSequence: stream)
            if let file { try startReplay(file) }
        } catch {
            await tearDown() // half-built state would make every later start fail
            throw error
        }
        isRunning = true
        if file != nil { return }
        do {
            try startMicrophone()
            novaLog.info("listening started")
        } catch {
            // No mic right now (lid closed, tap refused): stay running, and the watchdog below retries.
            novaLog.error("mic didn't start: \(error.localizedDescription, privacy: .public); retrying")
            lastAudioAt = ProcessInfo.processInfo.systemUptime
        }

        // macOS stops AVAudioEngine whenever the audio setup changes (a call starts,
        // headphones connect, another app grabs the mic). Restart it when that happens.
        configObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange,
            object: audioEngine,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                novaLog.info("audio configuration changed; restarting mic")
                self?.restartMicrophone()
            }
        }
        failedRestarts = 0
        // Belt and braces: if no audio has arrived for 3 seconds, restart anyway; with no mic at
        // all (lid closed), try less and less often, up to once a minute. `stop()` cancels this.
        watchdog = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, let self, self.isRunning else { continue }
                if ProcessInfo.processInfo.systemUptime - self.lastAudioAt > Power.micRetryDelay(afterFailedRestarts: self.failedRestarts) {
                    novaLog.error("mic went silent; restarting (try \(self.failedRestarts + 1, privacy: .public))")
                    self.failedRestarts += 1
                    self.restartMicrophone()
                }
            }
        }
    }

    /// Asks the recognizers to finish their results for all audio so far, right now, instead
    /// of 1–3s later. Returns when they have.
    func finalizeNow() async {
        try? await analyzer?.finalize(through: nil)
    }

    func stop() async {
        guard isRunning else { return }
        isRunning = false // before any await, so the watchdog can't restart the mic mid-stop
        await tearDown()
    }

    private func tearDown() async {
        watchdog?.cancel()
        if let configObserver { NotificationCenter.default.removeObserver(configObserver) }
        configObserver = nil
        if let replayTask {
            replayTask.cancel()
            self.replayTask = nil
        } else {
            audioEngine.inputNode.removeTap(onBus: 0)
            audioEngine.stop()
        }
        audioEngine = AVAudioEngine() // binds to a device only when start() touches inputNode
        input?.finish()
        // Bounded: a stalled finalize would block every later turn-on/off and screen change queued behind it.
        if let analyzer { _ = await withDeadline(seconds: 2) { try await analyzer.finalizeAndFinishThroughEndOfInput() } }
        resultTasks.forEach { $0.cancel() }
        resultTasks = []
        analyzer = nil
        input = nil
    }

    /// The mic Nova listens through: the system input by default (your earphones when they're
    /// in). To pin one mic: `defaults write dev.nova.Nova micUID <uid>`, e.g. BuiltInMicrophoneDevice.
    static var preferredMicUID: String {
        UserDefaults.standard.string(forKey: "micUID") ?? ""
    }

    /// Points the engine's input at the device with this UID, if it's there (it isn't with the
    /// lid closed); otherwise the system default stays.
    private static func useMic(_ uid: String, on node: AVAudioInputNode) {
        guard !uid.isEmpty, let unit = node.audioUnit else { return }
        var cfUID = uid as CFString
        var device = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyTranslateUIDToDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        let found = withUnsafeMutablePointer(to: &cfUID) { uidPointer in
            AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address,
                                       UInt32(MemoryLayout<CFString>.size), uidPointer, &size, &device)
        }
        guard found == noErr, device != kAudioObjectUnknown else {
            novaLog.notice("mic \(uid, privacy: .public) not available; using the system input")
            return
        }
        let set = AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0,
                                       &device, UInt32(MemoryLayout<AudioDeviceID>.size))
        novaLog.notice("mic: \(uid, privacy: .public) \(set == noErr ? "in use" : "couldn't be selected (\(set))", privacy: .public)")
    }

    /// Installs the mic tap for the input device's *current* format and starts the engine.
    private func startMicrophone() throws {
        guard let target = targetFormat, let continuation = input else { throw Failure.noInput }
        let node = audioEngine.inputNode
        Self.useMic(Self.preferredMicUID, on: node)
        // Hardware format: outputFormat stays stale after the mic switches rate (44.1k -> 48k) and installTap then throws.
        let source = node.inputFormat(forBus: 0)
        guard source.channelCount > 0, source.sampleRate > 0,
              let converter = AVAudioConverter(from: source, to: target),
              let whisperFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: AudioRing.sampleRate, channels: 1, interleaved: false),
              let whisperConverter = AVAudioConverter(from: source, to: whisperFormat)
        else { throw Failure.noInput }

        // installTap throws an ObjC exception if the mic changed rate under us (AirPods connecting);
        // catch it and let the watchdog retry instead of corrupting memory.
        let tapError = NovaCatchException {
        node.installTap(onBus: 0, bufferSize: 4096, format: source, block: MicTap.make(
            converter: converter,
            target: target,
            continuation: continuation,
            whisperConverter: whisperConverter,
            whisperFormat: whisperFormat,
            ring: ring,
            onLevel: { [weak self] level in
                Task { @MainActor in
                    guard let self else { return }
                    self.lastAudioAt = ProcessInfo.processInfo.systemUptime
                    self.failedRestarts = 0
                    self.onLevel(level)
                }
            }
        ))
        }
        if let tapError {
            novaLog.error("mic tap refused: \(tapError.reason ?? tapError.name.rawValue, privacy: .public)")
            throw Failure.noInput
        }
        audioEngine.prepare()
        try audioEngine.start()
        lastAudioAt = ProcessInfo.processInfo.systemUptime
        novaLog.info("mic started: \(source.sampleRate, privacy: .public) Hz, \(source.channelCount, privacy: .public) ch; recognizer takes \(target.sampleRate, privacy: .public) Hz \(target.commonFormat == .pcmFormatFloat32 ? "float" : "int", privacy: .public)\(target == whisperFormat ? " (one conversion)" : "", privacy: .public)")
    }

    private func startReplay(_ url: URL) throws {
        guard let target = targetFormat, let continuation = input else { throw Failure.noInput }
        let file = try AVAudioFile(forReading: url)
        let source = file.processingFormat
        guard let converter = AVAudioConverter(from: source, to: target),
              let whisperFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: AudioRing.sampleRate, channels: 1, interleaved: false),
              let whisperConverter = AVAudioConverter(from: source, to: whisperFormat)
        else { throw Failure.noInput }

        let tap = MicTap.make(
            converter: converter, target: target, continuation: continuation,
            whisperConverter: whisperConverter, whisperFormat: whisperFormat, ring: ring,
            onLevel: { [weak self] level in
                Task { @MainActor in self?.onLevel(level) }
            }
        )
        let chunk: AVAudioFrameCount = 4096
        let seconds = Double(chunk) / source.sampleRate
        replayTask = Task { [weak self] in
            func silence() -> AVAudioPCMBuffer? {
                guard let b = AVAudioPCMBuffer(pcmFormat: source, frameCapacity: chunk) else { return nil }
                b.frameLength = chunk
                for c in 0..<Int(source.channelCount) { b.floatChannelData?[c].update(repeating: 0, count: Int(chunk)) }
                return b
            }
            // 1.5s of silence, the file, then silence until stopped.
            var lead = Int(1.5 / seconds)
            while !Task.isCancelled {
                let buffer: AVAudioPCMBuffer?
                if lead > 0 {
                    lead -= 1
                    buffer = silence()
                } else if file.framePosition < file.length,
                          let b = AVAudioPCMBuffer(pcmFormat: source, frameCapacity: chunk),
                          (try? file.read(into: b, frameCount: chunk)) != nil {
                    buffer = b
                } else {
                    buffer = silence()
                }
                if let buffer { tap(buffer, AVAudioTime(hostTime: mach_absolute_time())) }
                self?.lastAudioAt = ProcessInfo.processInfo.systemUptime
                try? await Task.sleep(for: .seconds(seconds))
            }
        }
        novaLog.info("replaying \(url.lastPathComponent, privacy: .public)")
    }

    // shortcut: keeps the same engine so configObserver still hears it; a mic yanked mid-listen may hit the same Apple spin, swap the engine here too (and re-register the observer) if it does.
    private func restartMicrophone() {
        audioEngine.inputNode.removeTap(onBus: 0)
        audioEngine.stop()
        audioEngine.reset() // re-read the device format
        do {
            try startMicrophone()
        } catch {
            novaLog.error("mic restart failed: \(error.localizedDescription, privacy: .public)")
            lastAudioAt = ProcessInfo.processInfo.systemUptime // the watchdog tries again, after a longer wait
        }
    }

    /// Splits recognized text into runs with their audio timestamps.
    private nonisolated static func timedPieces(_ text: AttributedString) -> [TimedText]? {
        var pieces: [TimedText] = []
        for run in text.runs {
            guard let range = run.audioTimeRange else { return nil }
            pieces.append(TimedText(
                String(text[run.range].characters),
                start: range.start.seconds,
                end: range.end.seconds
            ))
        }
        return pieces.isEmpty ? nil : pieces
    }

    private nonisolated static func meanConfidence(_ text: AttributedString) -> Double? {
        let values = text.runs.compactMap(\.transcriptionConfidence)
        return values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
    }
}

/// The audio-thread side. Kept nonisolated: the tap block runs on a real-time audio thread,
/// and a main-actor closure there would trap under Swift 6.
private enum MicTap {
    static func make(
        converter: AVAudioConverter,
        target: AVAudioFormat,
        continuation: AsyncStream<AnalyzerInput>.Continuation,
        whisperConverter: AVAudioConverter,
        whisperFormat: AVAudioFormat,
        ring: AudioRing,
        onLevel: @escaping @Sendable (Double) -> Void
    ) -> AVAudioNodeTapBlock {
        // When the recognizer takes the ring's own format, one conversion feeds both.
        let shared = target == whisperFormat
        // The ring copies what it's given, so its conversion reuses one buffer (0.5 s; a bigger tap
        // gets a fresh one). The recognizer's can't be reused: it reads each buffer later.
        let ringBuffer = AVAudioPCMBuffer(pcmFormat: whisperFormat, frameCapacity: 8192)
        return { buffer, _ in
            let now = ProcessInfo.processInfo.systemUptime
            onLevel(level(of: buffer))

            let output = convert(buffer, with: converter, to: target)
            let mono = shared ? output : convert(buffer, with: whisperConverter, to: whisperFormat, reusing: ringBuffer)
            if let mono, let samples = mono.floatChannelData?[0] {
                ring.append(Array(UnsafeBufferPointer(start: samples, count: Int(mono.frameLength))), endingAt: now)
            }
            if let output {
                continuation.yield(AnalyzerInput(buffer: output))
            }
        }
    }

    private static func convert(_ buffer: AVAudioPCMBuffer, with converter: AVAudioConverter, to format: AVAudioFormat,
                                reusing spare: AVAudioPCMBuffer? = nil) -> AVAudioPCMBuffer? {
        let ratio = format.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 1
        let output: AVAudioPCMBuffer
        if let spare, spare.frameCapacity >= capacity {
            spare.frameLength = 0
            output = spare
        } else {
            guard let fresh = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return nil }
            output = fresh
        }
        var consumed = false
        var error: NSError?
        converter.convert(to: output, error: &error) { _, status in
            if consumed {
                status.pointee = .noDataNow
                return nil
            }
            consumed = true
            status.pointee = .haveData
            return buffer
        }
        return error == nil && output.frameLength > 0 ? output : nil
    }

    /// RMS of the first channel, mapped to 0...1 on a rough speech scale.
    private static func level(of buffer: AVAudioPCMBuffer) -> Double {
        guard let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return 0 }
        let rms = vDSP.rootMeanSquare(UnsafeBufferPointer(start: samples, count: Int(buffer.frameLength)))
        let db = 20 * log10(max(rms, 1e-6))
        return Double(min(max((db + 55) / 40, 0), 1)) // -55 dB → 0, -15 dB → 1
    }
}
