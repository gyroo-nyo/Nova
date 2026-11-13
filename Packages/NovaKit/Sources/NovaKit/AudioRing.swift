import Synchronization

/// The last few seconds of mic audio (16 kHz mono floats), so a command's clip can be
/// handed to Whisper after you finish speaking. Written from the real-time audio thread,
/// read from the main actor; a lock keeps that safe, and writes never allocate much.
public final class AudioRing: Sendable {
    public static let sampleRate = 16_000.0

    private struct Chunk {
        var samples: [Float]
        /// Clock time (seconds) of the chunk's last sample.
        var end: Double
        /// Position of the chunk's first sample in the recognizer's audio stream (seconds
        /// since the stream started). The recognizer gets exactly the same audio, so this is
        /// how its word timestamps map onto clock time.
        var streamStart: Double
        var duration: Double { Double(samples.count) / AudioRing.sampleRate }
        var start: Double { end - duration }
    }

    private struct State {
        var chunks: [Chunk] = []
        var streamPosition = 0.0
    }

    private let keep: Double
    private let state = Mutex(State())

    /// - Parameter seconds: how much audio to keep.
    public init(seconds: Double = 30) {
        keep = seconds
    }

    /// Adds samples that ended at `time` (seconds, same clock as transcript events).
    public func append(_ samples: [Float], endingAt time: Double) {
        guard !samples.isEmpty else { return }
        let horizon = time - keep
        state.withLock { s in
            let chunk = Chunk(samples: samples, end: time, streamStart: s.streamPosition)
            s.streamPosition += chunk.duration
            s.chunks.append(chunk)
            // Drop whole chunks that are entirely too old.
            let stale = s.chunks.prefix { $0.end < horizon }.count
            if stale > 0 { s.chunks.removeFirst(stale) }
        }
    }

    /// Audio between two clock times, trimmed to the sample. Empty if none was recorded.
    public func clip(from start: Double, to end: Double) -> [Float] {
        guard end > start else { return [] }
        return state.withLock { s in
            var out: [Float] = []
            for chunk in s.chunks where chunk.end > start && chunk.start < end {
                let from = max(0, Int(((start - chunk.start) * Self.sampleRate).rounded()))
                let to = min(chunk.samples.count, Int(((end - chunk.start) * Self.sampleRate).rounded()))
                if from < to { out.append(contentsOf: chunk.samples[from..<to]) }
            }
            return out
        }
    }

    /// Clock time of a moment in the recognizer's audio stream (e.g. where a word started).
    /// Nil if that audio is no longer (or not yet) held.
    public func clockTime(atStreamTime t: Double) -> Double? {
        state.withLock { s in
            guard let chunk = s.chunks.last(where: { $0.streamStart <= t }),
                  t <= chunk.streamStart + chunk.duration + 0.01
            else { return nil }
            return chunk.start + (t - chunk.streamStart)
        }
    }

    /// Seconds of audio held right now.
    public var duration: Double {
        state.withLock { $0.chunks.reduce(0) { $0 + $1.duration } }
    }

    /// Call when the recognizer starts a fresh stream (its timestamps restart at zero).
    public func restartStream() {
        state.withLock { $0 = State() }
    }
}
