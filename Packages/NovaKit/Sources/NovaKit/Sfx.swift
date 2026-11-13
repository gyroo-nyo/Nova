import Foundation

/// Nova's sounds. No recordings and no voice: every sound is made here from sine waves, so it's
/// $0 and nothing to license. There are only four, on purpose: a sound means something happened
/// that you may have looked away from (an outcome, or a question waiting for ⏎), plus his panic.
/// Listening and working are shown, never sounded: the amber eyes say the mic is open.
/// They share one motif, a plucky chirp that scoops up into pitch, low and round (A pentatonic):
///   done "ta-da-ding"  a rising arpeggio with a shimmer on the top note
///   oops "aw…"         three bent beeps sagging down, the last one wobbling
///   ask  "sure?"       a note, then a long glide up (a question)
///   onIt "on-it, on-it" two quick low-high pairs, soft, with the "on it, on it!" text while he panics at his laptop
public enum Cue: CaseIterable, Hashable, Sendable {
    case done, oops, ask, onIt

    /// The sound for a face state, if it has one. Everything else is silent: he never makes
    /// noise just sitting there, listening, working or reading the reply to you.
    public static func `for`(_ state: FaceState) -> Cue? {
        switch state {
        case .success: .done
        case .failure: .oops
        case .confirm: .ask
        case .idle, .listening, .thinking, .speaking, .muted: nil // (.onIt has no state: BuddyView plays it with the text)
        }
    }
}

public enum Sfx {
    public static let sampleRate = 44_100.0
    /// Quiet on purpose: he's a notch robot, not an alarm. (The mic is open while he chirps.)
    public static let peak: Float = 0.3

    /// The motif's root: A4. (An octave up, at A5, was too squeaky.)
    static let root = 440.0

    /// One chirp: `semis` above `root`, starting `start` seconds in, `slide` more semitones
    /// glided over the note, `wobble` semitones of vibrato.
    struct Note {
        var semis: Double, start: Double, length: Double
        var gain = 1.0, slide = 0.0, wobble = 0.0
    }

    static func notes(for cue: Cue) -> [Note] {
        switch cue {
        case .done:
            [Note(semis: 0, start: 0, length: 0.08), Note(semis: 4, start: 0.07, length: 0.08),
             Note(semis: 7, start: 0.14, length: 0.08),
             Note(semis: 12, start: 0.21, length: 0.32), Note(semis: 19, start: 0.21, length: 0.22, gain: 0.3)]
        case .oops:
            [Note(semis: 7, start: 0, length: 0.12, slide: -2), Note(semis: 3, start: 0.11, length: 0.12, slide: -2),
             Note(semis: -2, start: 0.22, length: 0.34, slide: -5, wobble: 0.4)]
        case .onIt:
            // "on-it, on-it": a low note then a higher one that bends up, twice, the second pair a bit higher.
            [Note(semis: -5, start: 0, length: 0.06), Note(semis: 2, start: 0.07, length: 0.08, slide: 2),
             Note(semis: -4, start: 0.18, length: 0.06), Note(semis: 3, start: 0.25, length: 0.1, slide: 2.5)]
        case .ask:
            [Note(semis: 0, start: 0, length: 0.08), Note(semis: 5, start: 0.09, length: 0.22, slide: 3)]
        }
    }

    /// How loud a cue is next to the others. The babble is half as loud: he's muttering, and it can repeat.
    static func level(of cue: Cue) -> Float { cue == .onIt ? 0.5 : 1 }

    /// Mono samples at `sampleRate`, starting and ending at silence (no clicks).
    public static func samples(for cue: Cue) -> [Float] {
        let notes = notes(for: cue)
        let total = (notes.map { $0.start + $0.length }.max() ?? 0) + 0.05
        var out = [Float](repeating: 0, count: Int(total * sampleRate))
        for note in notes {
            var phase = 0.0
            let first = Int(note.start * sampleRate), count = Int(note.length * sampleRate)
            for i in 0..<count where first + i < out.count {
                let t = Double(i) / sampleRate, progress = Double(i) / Double(count)
                // The chirp: each note starts 1.5 semitones flat and scoops up into pitch in ~12ms.
                let semis = note.semis + note.slide * progress - 1.5 * exp(-t / 0.012)
                    + note.wobble * sin(2 * .pi * 9 * t) * min(1, t / 0.1)
                phase += 2 * .pi * root * pow(2, semis / 12) / sampleRate
                // Pluck: a 4ms attack, a quick decay, and the last 10ms faded to silence.
                let envelope = min(1, t / 0.004) * exp(-t / max(0.05, note.length * 0.45))
                    * min(1, Double(count - i) / (0.01 * sampleRate))
                // A sine with a softer octave above it: round and bubbly, not a buzzer.
                let wave = sin(phase) + 0.3 * sin(2 * phase) * exp(-t / 0.06)
                out[first + i] += Float(wave * envelope * note.gain)
            }
        }
        let loudest = out.map(abs).max() ?? 1
        return out.map { $0 / loudest * peak * level(of: cue) }
    }
}
