/// Namespace-level metadata.
public enum NovaInfo {
    public static let version = "0.1.0"
}

/// What the notch face is showing. See DESIGN.md → Components → The face.
public enum FaceState: CaseIterable, Sendable {
    case idle, listening, thinking, speaking, success, failure, confirm, muted

    /// Eye shape for this state. State must be readable from shape alone, without color.
    public var eyes: EyeShape {
        switch self {
        case .idle, .listening, .thinking, .speaking: .dot
        case .success: .arc
        case .failure, .muted: .dash
        case .confirm: .wink
        }
    }

    /// DESIGN.md rule: amber means "the mic is open". Only `.listening` may use it.
    public var usesAccent: Bool { self == .listening }
}

public enum EyeShape: Sendable {
    case dot, arc, dash, wink
}
