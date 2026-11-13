/// The idle dance: an 8-beat phrase of small moves the robot loops while he vibes.
/// Every move uses his existing parts only (DESIGN.md → The robot): head tilt and dip,
/// a body pump on the beat, a lean, leg kicks and one small hop. No spins.
public struct GrooveStep: Equatable, Sendable {
    /// Head tilt in degrees.
    public var tilt: Double
    /// How far the head nods down on the beat, in points.
    public var dip: Double
    /// Body squash on the beat (1 = none). He keeps his volume, so this also widens him.
    public var pump: Double
    /// Whole-body lean in degrees, pivoting on his seat (a shoulder shimmy).
    public var lean: Double
    /// Leg swing in degrees; the sign says which leg kicks forward.
    public var kick: Double
    /// Jump height in points, 0 for most beats.
    public var hop: Double
    /// A ♪ floats off on this beat.
    public var note: Bool

    public init(tilt: Double, dip: Double, pump: Double, lean: Double = 0, kick: Double, hop: Double = 0, note: Bool = false) {
        self.tilt = tilt
        self.dip = dip
        self.pump = pump
        self.lean = lean
        self.kick = kick
        self.hop = hop
        self.note = note
    }
}

public enum Groove {
    /// Four nods side to side, a two-beat shoulder shimmy, a little jump, and a nod with a note.
    public static let phrase: [GrooveStep] = [
        GrooveStep(tilt: 5, dip: 1.2, pump: 0.94, kick: 12),
        GrooveStep(tilt: -5, dip: 1.2, pump: 0.94, kick: -12),
        GrooveStep(tilt: 5, dip: 1.2, pump: 0.94, kick: 12),
        GrooveStep(tilt: -5, dip: 1.2, pump: 0.94, kick: -12),
        GrooveStep(tilt: 2, dip: 2, pump: 0.9, lean: 5, kick: 18),
        GrooveStep(tilt: -2, dip: 2, pump: 0.9, lean: -5, kick: -18),
        GrooveStep(tilt: 0, dip: 0, pump: 1, kick: 22, hop: 2.5),
        GrooveStep(tilt: -5, dip: 1.2, pump: 0.94, kick: -12, note: true),
    ]

    /// The move for a beat counted from 0, looping every phrase.
    public static func step(beat: Int) -> GrooveStep {
        phrase[((beat % phrase.count) + phrase.count) % phrase.count]
    }


    /// How far the antenna lags behind the head, as a multiple of the head tilt.
    /// It swings the other way, which gives the antenna a bit of follow-through.
    public static let antennaLag = -1.6
}
