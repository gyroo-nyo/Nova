import AppKit
import NovaKit
import SwiftUI

/// A borderless, click-through panel pinned over the notch, above the menu bar.
/// The SwiftUI pill draws inside it; everything outside the pill is transparent.
final class NotchPanel: NSPanel {
    /// Big enough for the widest, tallest expanded pill.
    static let canvas = NSSize(width: 640, height: 320)

    init(model: HUDModel) {
        super.init(
            contentRect: NSRect(origin: .zero, size: Self.canvas),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false // DESIGN.md: hardware doesn't cast a shadow
        ignoresMouseEvents = true
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.mainMenuWindow)) + 3)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        isReleasedWhenClosed = false

        let host = NSHostingView(rootView: PillView(model: model))
        host.sizingOptions = []
        contentView = host
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// Allow sitting over the menu bar, which AppKit normally prevents.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    /// Centers the canvas on the notch of `screen`, flush with the top edge.
    func pin(to screen: NSScreen) {
        let frame = screen.frame
        setFrameOrigin(NSPoint(x: frame.midX - Self.canvas.width / 2, y: frame.maxY - Self.canvas.height))
    }
}

extension NSScreen {
    /// The built-in display with a notch, if any.
    static var notched: NSScreen? { screens.first { $0.safeAreaInsets.top > 0 } }

    /// Real notch size from the screen's safe area and the menu bar areas either side of it.
    var notchGeometry: NotchGeometry {
        guard safeAreaInsets.top > 0,
              let left = auxiliaryTopLeftArea,
              let right = auxiliaryTopRightArea
        else { return .none }
        return NotchGeometry(
            width: Double(frame.width - left.width - right.width),
            height: Double(safeAreaInsets.top)
        )
    }
}
