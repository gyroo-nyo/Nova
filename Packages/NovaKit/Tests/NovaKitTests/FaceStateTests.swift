import Testing
@testable import NovaKit

@Suite("Face state")
struct FaceStateTests {
    @Test("Only listening uses the amber accent")
    func accentIsExclusiveToListening() {
        let amber = FaceState.allCases.filter(\.usesAccent)
        #expect(amber == [.listening])
    }

    @Test("Result states are distinguishable by eye shape alone")
    func resultStatesHaveDistinctShapes() {
        let shapes: Set = [FaceState.success.eyes, FaceState.failure.eyes, FaceState.confirm.eyes]
        #expect(shapes.count == 3)
        #expect(FaceState.success.eyes != FaceState.idle.eyes)
    }
}
