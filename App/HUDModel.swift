import NovaKit
import Observation

/// Everything the notch pill shows. Later phases drive it from the mic and the model;
/// in phase 1 the debug menu drives it.
@MainActor
@Observable
final class HUDModel {
    private(set) var state: FaceState = .idle
    private(set) var content: HUDContent = .empty
    var notch: NotchGeometry = .none
    /// Live mic level, 0...1. Nil until phase 2 wires up the microphone.
    var micLevel: Double?
    /// Whether the last change grew the pill. Growing eases out, shrinking eases in.
    private(set) var lastChangeGrew = true
    /// How many of the reply's important bits the robot has pointed at; those are highlighted.
    var pointed = 0
    /// A slow job is running (Intent.isSlow), so he works on his laptop while thinking.
    var working = false
    /// You're playing a game or watching a movie, so while idle he joins in on his sofa (AppDelegate watches for it).
    var leisure: Leisure?
    /// Called after every change of state, e.g. to take Esc while there's something to dismiss.
    var onShow: (@MainActor (FaceState) -> Void)?

    var layout: PillLayout { PillLayout(state: state, content: content, notch: notch, leisure: leisure != nil) }

    func show(_ state: FaceState, _ content: HUDContent = .empty) {
        let before = layout
        self.state = state
        self.content = content
        pointed = 0
        working = false
        lastChangeGrew = layout.grows(from: before)
        onShow?(state)
    }
}
