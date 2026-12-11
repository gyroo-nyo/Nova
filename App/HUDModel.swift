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
    /// Bumped when the screen wakes: the robot is rebuilt, because after a wake his head could stop
    /// redrawing while his legs kept dancing (3 Dec: no blinks, head stuck tilted, code still running).
    var buddyEpoch = 0
    /// You're playing a game or watching a movie, so while idle he joins in on his sofa (AppDelegate watches for it).
    var leisure: Leisure? {
        didSet { if (oldValue == nil) != (leisure == nil) { restartCalm() } }
    }
    /// A quiet minute while idle, with no leisure scene: he only breathes and blinks (Power.calmAfter).
    private(set) var calm = false
    @ObservationIgnored private var calmTimer: Task<Void, Never>?
    /// False while the display sleeps, the screen is locked, the session is switched away, or the
    /// panel is covered: nobody can see him, so he isn't drawn (AppDelegate keeps it up to date).
    var visible = true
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
        restartCalm()
        onShow?(state)
    }

    /// Lively again at once; while idle, the quiet minute starts over.
    private func restartCalm() {
        if calm { calm = false }
        calmTimer?.cancel()
        calmTimer = nil
        guard state == .idle else { return }
        // The same clock as the sleep (it counts time the Mac sleeps), so a nap can't skip calming.
        let since = ContinuousClock.now
        calmTimer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Power.calmAfter))
            guard !Task.isCancelled, let self else { return }
            calm = Power.isCalm(state: state, leisure: leisure, quietFor: (ContinuousClock.now - since) / .seconds(1))
        }
    }
}
