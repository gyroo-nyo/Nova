@preconcurrency import AVFoundation
import Foundation
import NovaKit

/// `Nova.app/Contents/MacOS/Nova -whisperSelfTest a.wav b.wav …` runs the app's own Whisper
/// path on audio files, prints what it heard, the final command and the timing, then quits.
/// No mic, no UI. Used to check Whisper end to end without talking to the Mac.
enum SelfTest {
    static var files: [String]? {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "-whisperSelfTest") else { return nil }
        return Array(args[(i + 1)...])
    }

    static var replayFiles: [String]? {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "-replayTest") else { return nil }
        return Array(args[(i + 1)...])
    }

    /// End to end: each file is played through the real pipeline (recognizers, wake word,
    /// end-of-speech, audio buffer, Whisper, final choice). Prints what Nova decided and
    /// how long after the audio ended it took.
    @MainActor
    static func replay(_ files: [String]) async {
        let voice = VoiceController(model: HUDModel())
        if VoiceController.hinglish { await voice.loadWhisper() }
        say("mode: \(VoiceController.hinglish ? "Hinglish (Whisper \(voice.whisperStatus))" : "English")")
        final class Box { var outcomes: [String] = [] }
        let box = Box()
        voice.onOutcome = { box.outcomes.append($0) }

        for path in files {
            box.outcomes = []
            let began = ProcessInfo.processInfo.systemUptime
            let length = (try? AVAudioFile(forReading: URL(fileURLWithPath: path))).map { Double($0.length) / $0.processingFormat.sampleRate } ?? 0
            let audioEnd = began + 1.5 + length
            await voice.turnOn(replaying: URL(fileURLWithPath: path))
            // Collect everything Nova decides until 20s after the audio ends (it should be done
            // well before). A wake with no outcome by then means something got stuck.
            var lastCount = 0
            var quietSince = ProcessInfo.processInfo.systemUptime
            while ProcessInfo.processInfo.systemUptime < audioEnd + 20 {
                try? await Task.sleep(for: .milliseconds(100))
                let now = ProcessInfo.processInfo.systemUptime
                if box.outcomes.count != lastCount { lastCount = box.outcomes.count; quietSince = now }
                if now > audioEnd + 2, now - quietSince > 9, !voice.isBusy { break }
            }
            let name = (path as NSString).lastPathComponent
            let list = box.outcomes.map { $0.isEmpty ? "<cancelled>" : $0 }
            say("\(name): \(list.isEmpty ? "<nothing>" : list.joined(separator: "  |  "))\(voice.isBusy ? "  STUCK: still busy" : "")")
            await voice.turnOff()
            try? await Task.sleep(for: .milliseconds(500))
        }
        exit(0)
    }

    @MainActor
    static func run(_ files: [String]) async {
        let whisper = WhisperTranscriber()
        let began = ProcessInfo.processInfo.systemUptime
        await whisper.load()
        say("load: \(await whisper.status.label) in \(seconds(since: began))")

        for path in files {
            guard let samples = load(path) else {
                say("\(path): can't read")
                continue
            }
            let start = ProcessInfo.processInfo.systemUptime
            let heard = await withDeadline(seconds: VoiceController.whisperDeadline) {
                try await whisper.transcribe(samples)
            } ?? nil
            let command = FinalTranscript.choose(whisper: heard, apple: "", wakeTriggered: true)
            let audio = String(format: "%.1fs", Double(samples.count) / AudioRing.sampleRate)
            say("\((path as NSString).lastPathComponent) [\(audio) audio, \(seconds(since: start))]: \(heard ?? "<nothing>")  →  command: \(command.isEmpty ? "<empty>" : command)")
        }
        exit(0)
    }

    /// Reads a file as 16 kHz mono floats.
    private static func load(_ path: String) -> [Float]? {
        guard let file = try? AVAudioFile(forReading: URL(fileURLWithPath: path)),
              let target = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: AudioRing.sampleRate, channels: 1, interleaved: false),
              let converter = AVAudioConverter(from: file.processingFormat, to: target),
              let input = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)),
              (try? file.read(into: input)) != nil
        else { return nil }
        let capacity = AVAudioFrameCount(Double(input.frameLength) * target.sampleRate / file.processingFormat.sampleRate) + 1024
        guard let output = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else { return nil }
        var fed = false
        var error: NSError?
        converter.convert(to: output, error: &error) { _, status in
            if fed { status.pointee = .endOfStream; return nil }
            fed = true
            status.pointee = .haveData
            return input
        }
        guard error == nil, let data = output.floatChannelData?[0] else { return nil }
        return Array(UnsafeBufferPointer(start: data, count: Int(output.frameLength)))
    }

    private static func seconds(since start: Double) -> String {
        String(format: "%.2fs", ProcessInfo.processInfo.systemUptime - start)
    }

    private static func say(_ line: String) {
        print(line)
        fflush(stdout)
    }
}
