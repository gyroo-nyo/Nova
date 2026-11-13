import Testing
@testable import NovaKit

@Suite("Groove and EQ")
struct GrooveTests {
    @Test("The dance stays small: hops within the notch, gentle tilts, volume kept")
    func movesAreSmall() {
        #expect(Groove.phrase.count == 8)
        for step in Groove.phrase {
            #expect(step.hop >= 0 && step.hop <= BuddyPose.maxHop)
            #expect(abs(step.tilt) <= 6 && abs(step.lean) <= 6)
            #expect((0.85...1).contains(step.pump))
            #expect(abs(step.kick) <= 25)
        }
        #expect(Groove.phrase.filter(\.note).count == 1)
    }

    @Test("The phrase loops, including negative beats")
    func loops() {
        #expect(Groove.step(beat: 8) == Groove.phrase[0])
        #expect(Groove.step(beat: 15) == Groove.phrase[7])
        #expect(Groove.step(beat: -1) == Groove.phrase[7])
    }

    @Test("Center bars run taller than the edges")
    func envelope() {
        let edge = EQMeter.envelope(bar: 0, of: 8)
        let mid = EQMeter.envelope(bar: 4, of: 8)
        #expect(mid > edge)
        #expect(edge > 0.5 && mid <= 1)
    }

    @Test("Silence settles to zero; level is clamped")
    func silence() {
        var meter = EQMeter(bars: 8)
        for i in 0..<200 { meter.update(level: 0, time: Double(i) / 60, dt: 1.0 / 60) }
        #expect(meter.levels.allSatisfy { $0 < 0.001 })
        for i in 0..<10 {
            #expect(EQMeter.target(bar: i % 8, of: 8, level: 9, time: Double(i)) <= 1)
        }
    }

    @Test("Peak caps hold above the bar, then fall back to it")
    func peaks() {
        var meter = EQMeter(bars: 8)
        for i in 0..<30 { meter.update(level: 1, time: Double(i) / 60, dt: 1.0 / 60) }
        let loud = meter.peaks
        #expect(loud.allSatisfy { $0 > 0.3 })

        // Just after going quiet, the caps are still up while the bars have dropped.
        for i in 0..<6 { meter.update(level: 0, time: 1 + Double(i) / 60, dt: 1.0 / 60) }
        for i in 0..<8 {
            #expect(meter.peaks[i] >= meter.levels[i])
            #expect(meter.peaks[i] > meter.levels[i] + 0.1)
        }

        // A couple of seconds later they've come down with them.
        for i in 0..<180 { meter.update(level: 0, time: 2 + Double(i) / 60, dt: 1.0 / 60) }
        #expect(meter.peaks.allSatisfy { $0 < 0.01 })
    }
}
