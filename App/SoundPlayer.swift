import AVFoundation
import NovaKit

/// Plays Nova's sounds (made in `Sfx`) when his face changes state. Off with the menu's
/// "Sound effects" toggle. Only plays when the state really changes.
@MainActor
final class SoundPlayer {
    static let shared = SoundPlayer()
    static var isOn: Bool { !UserDefaults.standard.bool(forKey: "soundsOff") }

    private let engine = AVAudioEngine()
    private let node = AVAudioPlayerNode()
    private var buffers: [Cue: AVAudioPCMBuffer] = [:]
    private var last: FaceState?
    /// Counts cues, so only the latest one's end stops the engine.
    private var plays = 0

    private init() {
        let format = AVAudioFormat(standardFormatWithSampleRate: Sfx.sampleRate, channels: 1)!
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)
        for cue in Cue.allCases {
            let samples = Sfx.samples(for: cue)
            let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count))!
            buffer.frameLength = buffer.frameCapacity
            samples.withUnsafeBufferPointer { buffer.floatChannelData![0].update(from: $0.baseAddress!, count: samples.count) }
            buffers[cue] = buffer
        }
    }

    func stateChanged(to state: FaceState) {
        defer { last = state }
        guard state != last, let cue = Cue.for(state) else { return }
        play(cue)
    }

    func play(_ cue: Cue) {
        guard Self.isOn, let buffer = buffers[cue] else { return }
        // macOS stops the engine when the output changes (earphones in or out); start it again.
        if !engine.isRunning {
            do { try engine.start() } catch { novaLog.error("sound effects: engine didn't start: \(error.localizedDescription, privacy: .public)") }
        }
        guard engine.isRunning else { return }
        novaLog.info("sound: \(String(describing: cue), privacy: .public)")
        plays += 1
        let play = plays
        // A running output engine keeps the audio hardware awake: stop it soon after the cue ends.
        node.scheduleBuffer(buffer, at: nil, options: .interrupts, completionCallbackType: .dataPlayedBack) { _ in
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(2))
                guard self.plays == play else { return }
                self.node.stop()
                self.engine.stop()
            }
        }
        node.play()
    }
}
