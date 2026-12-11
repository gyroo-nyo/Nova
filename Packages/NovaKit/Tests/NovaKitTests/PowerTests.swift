import Testing
@testable import NovaKit

@Suite("Power")
struct PowerTests {
    @Test("He calms down only when idle, with no leisure scene, after a quiet minute")
    func calm() {
        #expect(Power.isCalm(state: .idle, leisure: nil, quietFor: 60))
        #expect(!Power.isCalm(state: .idle, leisure: nil, quietFor: 59.9))
        #expect(!Power.isCalm(state: .idle, leisure: .gaming, quietFor: 600))
        #expect(!Power.isCalm(state: .listening, leisure: nil, quietFor: 600))
        #expect(!Power.isCalm(state: .muted, leisure: nil, quietFor: 600))
    }

    @Test("Mic retries back off from 3 s to a 60 s cap")
    func micBackoff() {
        #expect([0, 1, 2, 3, 4, 5, 6, 50].map { Power.micRetryDelay(afterFailedRestarts: $0) } == [3, 6, 12, 24, 48, 60, 60, 60])
        #expect(Power.micRetryDelay(afterFailedRestarts: -1) == 3)
    }

    @Test("The leisure poll runs only while he's visible and idle")
    func leisurePoll() {
        #expect(Power.pollsLeisure(visible: true, state: .idle))
        #expect(!Power.pollsLeisure(visible: false, state: .idle))
        #expect(!Power.pollsLeisure(visible: true, state: .speaking))
        #expect(!Power.pollsLeisure(visible: true, state: .muted))
    }
}
