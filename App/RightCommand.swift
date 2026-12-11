import AppKit

/// Right ⌘ on its own: hold it to talk, let go to send.
/// A ⌘ shortcut (⌘C, ⌘Tab) or a click while it's down cancels, so right ⌘ still works as ⌘.
/// Global key monitors need Accessibility, which Nova already asks for to paste.
@MainActor
final class RightCommand {
    static let holdAfter = 0.25
    /// NX_DEVICERCMDKEYMASK: the right ⌘ key's bit in an event's raw modifier flags.
    private static let rightBit: UInt = 0x10

    private var monitors: [Any] = []
    /// Key and click monitors, only while right ⌘ is down: every keystroke and click otherwise wakes Nova.
    private var otherMonitors: [Any] = []
    private var downAt: Double?
    private var holding = false
    private var holdTimer: Task<Void, Never>?

    private let hold: () -> Void, release: () -> Void, cancel: () -> Void

    init(hold: @escaping () -> Void, release: @escaping () -> Void, cancel: @escaping () -> Void) {
        (self.hold, self.release, self.cancel) = (hold, release, cancel)
        let flags: (NSEvent) -> Void = { [weak self] event in MainActor.assumeIsolated { self?.flagsChanged(event) } }
        monitors = [
            NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged, handler: flags),
            NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { flags($0); return $0 },
        ].compactMap { $0 }
    }

    isolated deinit { (monitors + otherMonitors).forEach(NSEvent.removeMonitor) }

    private func watchOthers(_ on: Bool) {
        // Removed on the next turn of the run loop: this often runs inside one of their own handlers.
        let old = otherMonitors
        otherMonitors = []
        if !old.isEmpty { DispatchQueue.main.async { old.forEach(NSEvent.removeMonitor) } }
        guard on else { return }
        let other: (NSEvent) -> Void = { [weak self] _ in MainActor.assumeIsolated { self?.interrupt() } }
        let others: NSEvent.EventTypeMask = [.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown]
        otherMonitors = [
            NSEvent.addGlobalMonitorForEvents(matching: others, handler: other),
            NSEvent.addLocalMonitorForEvents(matching: others) { other($0); return $0 },
        ].compactMap { $0 }
    }

    /// Whether right ⌘ was down at the last flags change. Edges come from its bit, not the key
    /// code: on macOS 27 a modifier's release arrives with key code 0.
    private var rightWasDown = false

    private func flagsChanged(_ event: NSEvent) {
        let now = ProcessInfo.processInfo.systemUptime
        let raw = event.modifierFlags.rawValue
        let rightDown = raw & Self.rightBit != 0
        defer { rightWasDown = rightDown }
        let othersDown = !event.modifierFlags.intersection([.shift, .control, .option, .function]).isEmpty
            || raw & 0x08 != 0 // NX_DEVICELCMDKEYMASK: left ⌘ too means a shortcut
        switch (rightWasDown, rightDown) {
        case (false, true):
            guard !othersDown else { return interrupt() }
            downAt = now
            watchOthers(true)
            holdTimer = Task { [weak self] in
                try? await Task.sleep(for: .seconds(Self.holdAfter))
                guard !Task.isCancelled, let self, self.downAt != nil else { return }
                self.holding = true
                self.hold()
            }
        case (true, false):
            holdTimer?.cancel()
            watchOthers(false)
            defer { downAt = nil; holding = false }
            if holding { release() }
        default:
            interrupt() // another modifier joined in or let go
        }
    }

    private func interrupt() {
        holdTimer?.cancel()
        watchOthers(false)
        if holding { cancel() }
        downAt = nil
        holding = false
    }
}
