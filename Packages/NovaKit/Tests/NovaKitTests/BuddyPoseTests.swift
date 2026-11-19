import Testing
@testable import NovaKit

@Suite("Buddy pose")
struct BuddyPoseTests {
    @Test("Hops never leave the notch")
    func hopsAreSmall() {
        for state in FaceState.allCases {
            if case let .hop(height, count) = BuddyPose.for(state).entrance {
                #expect(height > 0 && height <= BuddyPose.maxHop)
                #expect((1...2).contains(count))
            }
        }
        #expect(BuddyPose.bob(forLevel: 5) == BuddyPose.micBob)
        #expect(BuddyPose.bob(forLevel: -1) == 0)
    }

    @Test("Squash keeps his volume")
    func squashPreservesVolume() {
        let slumped = BuddyPose.for(.failure)
        #expect(slumped.squash < 1)
        #expect(slumped.stretch > 1)
        #expect(abs(slumped.squash + slumped.stretch - 2) < 0.0001)
    }

    @Test("Every state reads without color: pose, eyes or motion differ from idle")
    func statesAreDistinct() {
        let idle = BuddyPose.for(.idle)
        for state in FaceState.allCases where state != .idle {
            let pose = BuddyPose.for(state)
            let differs = pose != idle || state.eyes != FaceState.idle.eyes
            #expect(differs, "\(state) looks the same as idle")
        }
    }

    @Test("Wake is a hop and listening follows the mic")
    func wakeHops() {
        let pose = BuddyPose.for(.listening)
        #expect(pose.entrance == .hop(height: BuddyPose.maxHop, count: 1))
        #expect(pose.loop == .followMic)
        #expect(pose.tilt < 0) // leans toward the waveform
    }

    @Test("Waking up from sleep is a hop; other arrivals keep their own entrance")
    func wakeUpHops() {
        #expect(BuddyPose.arrival(from: .muted, to: .idle) == .hop(height: BuddyPose.maxHop, count: 1))
        #expect(BuddyPose.arrival(from: .idle, to: .idle) == .none)
        #expect(BuddyPose.arrival(from: .speaking, to: .idle) == .none)
        #expect(BuddyPose.arrival(from: .muted, to: .listening) == BuddyPose.for(.listening).entrance)
        #expect(BuddyPose.macWakeNap > 0)
    }

    @Test("Success is the happy double-hop")
    func successDoubleHop() {
        // One hop, then straight into the thumbs up: no standing around before it.
        #expect(BuddyPose.for(.success).entrance == .hop(height: BuddyPose.maxHop, count: 1))
    }

    @Test("Headphones come off whenever he's paying attention to you")
    func headphones() {
        #expect(BuddyPose.for(.idle).headphones == .onHead)
        #expect(BuddyPose.for(.idle).loop == .vibe)
        #expect(BuddyPose.for(.muted).headphones == .onHead)
        for state in [FaceState.listening, .thinking, .speaking, .success, .failure, .confirm] {
            #expect(BuddyPose.for(state).headphones == .aroundNeck, "\(state)")
        }
        #expect((0.4...0.7).contains(BuddyPose.beat))
    }
}
