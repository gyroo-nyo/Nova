/// Decides, from the mic level alone, whether you're talking right now.
///
/// Why: Apple's live transcript sometimes freezes for a second while you're still talking
/// (real log: "kya" froze, the final "kya kar raha tu" came 6.6s later), so "the text stopped
/// changing" is not "you stopped talking". The mic level is.
///
/// The threshold sits a margin above a running estimate of the background noise, so a
/// fan or a quiet room both work. The estimate follows quiet levels quickly and loud ones
/// very slowly, so steady noise (music, a loud fan) is eventually treated as background.
public struct VoiceActivity: Sendable {
    /// Estimated background level, 0...1 on the mic meter's scale.
    public private(set) var noiseFloor: Double
    /// How far above the noise floor counts as voice.
    public var margin = 0.15
    /// Voice is never below this, however quiet the room (≈ -45 dB on the meter).
    public var minimumThreshold = 0.25

    public init(noiseFloor: Double = 0.1) {
        self.noiseFloor = noiseFloor
    }

    public var threshold: Double { max(minimumThreshold, noiseFloor + margin) }

    /// Feeds one level reading (about 12 a second) and says whether it's voice.
    public mutating func update(_ level: Double) -> Bool {
        let level = min(max(level, 0), 1)
        let voiced = level > threshold
        let rate: Double
        if level < noiseFloor {
            rate = 0.3 // the room got quieter: follow quickly
        } else if voiced {
            rate = 0.002 // talking, or noise that's here to stay: follow over ~40s
        } else {
            rate = 0.03
        }
        noiseFloor += (level - noiseFloor) * rate
        return voiced
    }
}
