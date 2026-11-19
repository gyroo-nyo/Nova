/// How the lil robot holds himself in each state. See DESIGN.md → Components → The buddy.
/// The view springs between these resting poses and plays `entrance` on arrival.
public struct BuddyPose: Equatable, Sendable {
    /// Body height as a fraction of normal. Width follows so the volume stays the same.
    public var squash: Double
    /// Head tilt in degrees; negative leans toward the waveform on the left shoulder.
    public var tilt: Double
    public var opacity: Double
    /// Eye dot diameter in points.
    public var eyeSize: Double
    /// Horizontal eye offset in points (where he's looking).
    public var gaze: Double
    /// The one-off motion played when entering the state.
    public var entrance: Entrance
    /// The motion that loops while the state lasts.
    public var loop: Loop
    /// Where his headphones are. He pulls them down around his neck when you call him.
    public var headphones: Headphones

    public enum Headphones: Equatable, Sendable {
        case onHead, aroundNeck
    }

    public enum Entrance: Equatable, Sendable {
        case none
        /// Squash, jump, land. `count` 2 is the happy double-hop.
        case hop(height: Double, count: Int)
        /// Sink slowly into the resting pose.
        case slump
    }

    public enum Loop: Equatable, Sendable {
        case none
        /// Head-bobbing to music at `vibeBPM`, foot tapping, the odd blink and music note.
        case vibe
        /// Bob with the mic level.
        case followMic
        /// Tilt side to side, glance, bounce every 700ms.
        case wobble
        /// Walk along the shoulder, point the antenna at the reply's important bits (`Talk`).
        case talk
    }

    /// DESIGN.md: hops are 8px at most, so he stays around the notch.
    public static let maxHop = 8.0
    /// After the Mac wakes he's caught napping: asleep this long, then he wakes up.
    public static let macWakeNap = 1.5
    /// Mic bob height at full level.
    public static let micBob = 3.0
    /// Tempo of the idle head-bob.
    public static let vibeBPM = 112.0
    /// Seconds per beat of the idle head-bob.
    public static var beat: Double { 60 / vibeBPM }
    /// The one spring every body move uses.
    public static let springResponse = 0.35
    public static let springDamping = 0.55

    /// Width scale for the current squash: shorter means wider, about 1:1.
    public var stretch: Double { 2 - squash }

    public static func `for`(_ state: FaceState) -> BuddyPose {
        switch state {
        case .idle:
            BuddyPose(squash: 1, tilt: 0, opacity: 1, eyeSize: 2.5, gaze: 0, entrance: .none, loop: .vibe, headphones: .onHead)
        case .listening:
            BuddyPose(squash: 1, tilt: -4, opacity: 1, eyeSize: 3, gaze: -1, entrance: .hop(height: maxHop, count: 1), loop: .followMic, headphones: .aroundNeck)
        case .thinking:
            BuddyPose(squash: 1, tilt: 0, opacity: 1, eyeSize: 2.5, gaze: 0, entrance: .none, loop: .wobble, headphones: .aroundNeck)
        case .speaking:
            BuddyPose(squash: 1, tilt: 0, opacity: 1, eyeSize: 2.5, gaze: 0, entrance: .hop(height: 3, count: 1), loop: .talk, headphones: .aroundNeck)
        case .success:
            BuddyPose(squash: 1, tilt: 0, opacity: 1, eyeSize: 2.5, gaze: 0, entrance: .hop(height: maxHop, count: 1), loop: .none, headphones: .aroundNeck)
        case .failure:
            BuddyPose(squash: 0.9, tilt: 0, opacity: 1, eyeSize: 2.5, gaze: 0, entrance: .slump, loop: .none, headphones: .aroundNeck)
        case .confirm:
            BuddyPose(squash: 1, tilt: 10, opacity: 1, eyeSize: 2.5, gaze: 0, entrance: .none, loop: .none, headphones: .aroundNeck)
        case .muted:
            BuddyPose(squash: 0.85, tilt: 0, opacity: 0.4, eyeSize: 2.5, gaze: 0, entrance: .none, loop: .none, headphones: .onHead)
        }
    }

    /// The motion played arriving in `new` from `old`. Waking up (muted → idle) is a hop.
    public static func arrival(from old: FaceState, to new: FaceState) -> Entrance {
        old == .muted && new == .idle ? .hop(height: maxHop, count: 1) : BuddyPose.for(new).entrance
    }

    /// Bob offset (points, upward) for a mic level 0...1.
    public static func bob(forLevel level: Double) -> Double {
        micBob * min(max(level, 0), 1)
    }
}
