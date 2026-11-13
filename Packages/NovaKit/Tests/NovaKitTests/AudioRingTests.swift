import Testing
@testable import NovaKit

@Suite("Audio ring")
struct AudioRingTests {
    /// 0.1s chunks whose samples hold the chunk index, ending at t = 0.1, 0.2, …
    func filled(chunks: Int, keep: Double = 30) -> AudioRing {
        let ring = AudioRing(seconds: keep)
        for i in 0..<chunks {
            ring.append([Float](repeating: Float(i), count: 1600), endingAt: Double(i + 1) * 0.1)
        }
        return ring
    }

    @Test("Clips the exact window across chunk edges")
    func clipWindow() {
        let ring = filled(chunks: 10)
        let clip = ring.clip(from: 0.25, to: 0.55)
        #expect(clip.count == 4800) // 0.3s at 16 kHz
        #expect(clip.first == 2)
        #expect(clip.last == 5)
    }

    @Test("Asking for more than was recorded returns what there is")
    func clipBeyondEdges() {
        let ring = filled(chunks: 5)
        #expect(ring.clip(from: -3, to: 99).count == 5 * 1600)
        #expect(ring.clip(from: 5, to: 6).isEmpty)
        #expect(ring.clip(from: 0.4, to: 0.2).isEmpty)
    }

    @Test("Keeps only the last N seconds")
    func dropsOld() {
        let ring = filled(chunks: 100, keep: 2) // 10s written, keep 2s
        #expect(ring.duration <= 2.11)
        #expect(ring.clip(from: 0, to: 5).isEmpty)
        #expect(!ring.clip(from: 9, to: 10).isEmpty)
    }

    @Test("Safe to write and read from different threads at once")
    func concurrent() async {
        let ring = AudioRing(seconds: 5)
        await withTaskGroup(of: Void.self) { group in
            group.addTask {
                for i in 0..<2000 { ring.append([Float](repeating: 1, count: 1365), endingAt: Double(i) * 0.085) }
            }
            group.addTask {
                for i in 0..<2000 { _ = ring.clip(from: Double(i) * 0.085 - 3, to: Double(i) * 0.085) }
            }
        }
        #expect(ring.duration <= 5.2)
    }
}

@Suite("Audio ring: recognizer timestamps")
struct AudioRingStreamTests {
    @Test("Maps recognizer audio time onto clock time, across a gap")
    func mapsStreamTime() {
        let ring = AudioRing()
        // 1s of audio at clock 100…101, then (after a 5s mic restart gap) 1s at 106…107.
        for i in 0..<10 { ring.append([Float](repeating: 0, count: 1600), endingAt: 100.1 + Double(i) * 0.1) }
        for i in 0..<10 { ring.append([Float](repeating: 0, count: 1600), endingAt: 106.1 + Double(i) * 0.1) }
        #expect(abs(ring.clockTime(atStreamTime: 0.55)! - 100.55) < 0.001)
        #expect(abs(ring.clockTime(atStreamTime: 1.25)! - 106.25) < 0.001) // the stream has no gap
        #expect(ring.clockTime(atStreamTime: 5) == nil)
    }

    @Test("A restarted stream starts at zero again")
    func restart() {
        let ring = AudioRing()
        ring.append([Float](repeating: 0, count: 16000), endingAt: 50)
        ring.restartStream()
        ring.append([Float](repeating: 0, count: 16000), endingAt: 60)
        #expect(abs(ring.clockTime(atStreamTime: 0.5)! - 59.5) < 0.001)
    }
}
