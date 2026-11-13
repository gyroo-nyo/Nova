import Foundation
import Testing
@testable import NovaKit

@Suite("Sound effects")
struct SfxTests {
    @Test("Every cue is short, quiet and starts and ends in silence (no clicks)", arguments: Cue.allCases)
    func shape(cue: Cue) {
        let s = Sfx.samples(for: cue)
        let seconds = Double(s.count) / Sfx.sampleRate
        #expect(seconds > 0.1 && seconds < 0.8)
        #expect(abs(s.map(abs).max()! - Sfx.peak * Sfx.level(of: cue)) < 0.001)
        #expect(abs(s.first!) < 0.01 && abs(s.last!) < 0.01)
    }

    @Test("Every cue sounds different")
    func distinct() {
        let all = Cue.allCases.map { Sfx.samples(for: $0) }
        #expect(Set(all.map(\.count)).count == all.count)
    }

    @Test("The notes sit low: nothing above 1400 Hz, so it is never squeaky")
    func low() {
        for cue in Cue.allCases {
            let top = Sfx.notes(for: cue).map { Sfx.root * pow(2, ($0.semis + max(0, $0.slide)) / 12) }.max()!
            #expect(top <= 1_400, "\(cue)")
        }
    }

    @Test("Only the moments that matter make a sound")
    func mapping() {
        #expect(Cue.for(.success) == .done && Cue.for(.failure) == .oops && Cue.for(.confirm) == .ask)
        #expect(!FaceState.allCases.contains { Cue.for($0) == .onIt }) // played with the panic text, not by a state
        // Listening and working are shown (amber eyes, laptop), never sounded.
        #expect([FaceState.idle, .listening, .thinking, .speaking, .muted].allSatisfy { Cue.for($0) == nil })
    }
}
