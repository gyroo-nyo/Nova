/// Size of the hardware notch the pill grows out of, in points.
public struct NotchGeometry: Equatable, Sendable {
    public var width: Double
    public var height: Double

    public init(width: Double, height: Double) {
        self.width = width
        self.height = height
    }

    /// Used on screens without a notch: a small capsule at the top center.
    public static let none = NotchGeometry(width: 0, height: 32)
}

/// Geometry of the notch pill for a given face state and content.
/// The pill is the notch made wider (shoulders) and, when there is content, taller.
/// See DESIGN.md → Layout and Shapes.
public struct PillLayout: Equatable, Sendable {
    /// Width of the expanded pill. Content never makes it wider.
    public static let expandedWidth = 420.0
    /// Shoulder width at rest: just enough for the face.
    public static let compactShoulder = 40.0
    /// Shoulder width while listening: room for the waveform and LIVE tag.
    public static let listeningShoulder = 96.0
    /// Shoulder width at rest while you play a game or watch a movie: room for his TV and sofa.
    public static let leisureShoulder = 84.0
    /// Bottom corner radius of the expanded pill (`rounded.lg`).
    public static let expandedRadius = 20.0

    public let width: Double
    /// Height of the top band, which sits beside the notch. The expanded area hangs below it.
    public let bandHeight: Double
    /// Width of each shoulder beside the notch.
    public let shoulder: Double
    public let bottomRadius: Double
    public let isExpanded: Bool

    public init(state: FaceState, content: HUDContent, notch: NotchGeometry, leisure: Bool = false) {
        let shoulderAtRest = state == .listening ? Self.listeningShoulder
            : leisure && state == .idle ? Self.leisureShoulder : Self.compactShoulder
        let compactWidth = notch.width + 2 * shoulderAtRest

        isExpanded = !content.isEmpty
        width = isExpanded ? max(compactWidth, Self.expandedWidth) : compactWidth
        shoulder = (width - notch.width) / 2
        bandHeight = notch.height
        // Compact: a capsule whose bottom ends are fully round. Expanded: rounded.lg.
        bottomRadius = isExpanded ? Self.expandedRadius : notch.height / 2
    }

    /// Whether moving from `other` to `self` grows the pill. Growing eases out, shrinking eases in.
    public func grows(from other: PillLayout) -> Bool {
        if isExpanded != other.isExpanded { return isExpanded }
        return width > other.width
    }
}
