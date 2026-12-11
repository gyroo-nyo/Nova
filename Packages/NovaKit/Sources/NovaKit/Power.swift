import Foundation

/// When Nova may rest, to save battery and memory. The app does the waiting; these are the rules.
public enum Power {
    /// After this long with no voice and no leisure scene, the idle robot only breathes and blinks.
    public static let calmAfter = 60.0

    public static func isCalm(state: FaceState, leisure: Leisure?, quietFor: Double) -> Bool {
        state == .idle && leisure == nil && quietFor >= calmAfter
    }

    /// Whisper (~600 MB) leaves memory after this long unused; the next push-to-talk loads it again.
    public static let whisperUnloadAfter = 600.0

    /// Mic watchdog: 3 s of silence before the first restart, doubling after each restart that
    /// brought no audio back (no mic with the lid closed), up to a minute.
    public static func micRetryDelay(afterFailedRestarts n: Int) -> Double {
        min(3 * pow(2, Double(min(max(n, 0), 5))), 60)
    }

    /// The leisure poll (`ps` and display holds) runs only while he can be seen sitting idle:
    /// that's the only time a scene shows.
    public static let leisurePollEvery = 3.0

    public static func pollsLeisure(visible: Bool, state: FaceState) -> Bool {
        visible && state == .idle
    }
}
