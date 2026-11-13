import Testing
@testable import NovaKit

@Suite("Pill layout")
struct PillLayoutTests {
    let notch = NotchGeometry(width: 200, height: 32)
    let reply = HUDContent(reply: "Tests passed in auth.")

    @Test("Idle pill is the notch plus two compact shoulders")
    func idleIsCompact() {
        let layout = PillLayout(state: .idle, content: .empty, notch: notch)
        #expect(!layout.isExpanded)
        #expect(layout.width == 200 + 2 * PillLayout.compactShoulder)
        #expect(layout.bottomRadius == 16)
    }

    @Test("Listening widens sideways but stays compact")
    func listeningWidens() {
        let idle = PillLayout(state: .idle, content: .empty, notch: notch)
        let listening = PillLayout(state: .listening, content: .empty, notch: notch)
        #expect(!listening.isExpanded)
        #expect(listening.width > idle.width)
        #expect(listening.grows(from: idle))
        #expect(!idle.grows(from: listening))
    }

    @Test("Content expands the pill to the fixed expanded width")
    func contentExpands() {
        let layout = PillLayout(state: .success, content: reply, notch: notch)
        #expect(layout.isExpanded)
        #expect(layout.width == PillLayout.expandedWidth)
        #expect(layout.bottomRadius == PillLayout.expandedRadius)
        #expect(layout.shoulder == (420 - 200) / 2)
    }

    @Test("Collapsing back to idle shrinks")
    func collapsingShrinks() {
        let expanded = PillLayout(state: .success, content: reply, notch: notch)
        let idle = PillLayout(state: .idle, content: .empty, notch: notch)
        #expect(expanded.grows(from: idle))
        #expect(!idle.grows(from: expanded))
    }

    @Test("A very wide notch is never clipped by the expanded width")
    func wideNotch() {
        let wide = NotchGeometry(width: 400, height: 38)
        let layout = PillLayout(state: .listening, content: reply, notch: wide)
        #expect(layout.width == 400 + 2 * PillLayout.listeningShoulder)
    }
}

@Suite("HUD content")
struct HUDContentTests {
    @Test("Empty content is empty")
    func empty() {
        #expect(HUDContent.empty.isEmpty)
        #expect(!HUDContent(meta: "3.2s").isEmpty)
    }

    @Test("Output is capped at six lines and reports truncation")
    func outputCap() {
        let content = HUDContent(output: (1...9).map { "line \($0)" })
        #expect(content.visibleOutput.count == HUDContent.maxOutputLines)
        #expect(content.isOutputTruncated)
        #expect(!HUDContent(output: ["one"]).isOutputTruncated)
    }

    @Test("Result chips always carry a glyph and a number")
    func chipText() {
        #expect(ResultChip(.ok, 142, "ok").text == "✓ 142 ok")
        #expect(ResultChip(.fail, 3, "fail").text == "✕ 3 fail")
    }
}
