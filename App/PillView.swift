import NovaKit
import SwiftUI

/// The notch pill: a band beside the notch (waveform on the left shoulder, the robot on the right)
/// and, when there is content, an expanded area below. See DESIGN.md → Layout, Components.
struct PillView: View {
    let model: HUDModel

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var layout: PillLayout { model.layout }

    private var resize: Animation? {
        guard !reduceMotion else { return nil }
        return model.lastChangeGrew ? .easeOut(duration: 0.24) : .easeIn(duration: 0.24)
    }

    var body: some View {
        let shape = UnevenRoundedRectangle(
            bottomLeadingRadius: layout.bottomRadius,
            bottomTrailingRadius: layout.bottomRadius,
            style: .continuous
        )

        VStack(alignment: .leading, spacing: 0) {
            band
            if layout.isExpanded {
                // While he works and talks, a walkway under the notch where he can be seen walking.
                ExpandedContent(
                    content: model.content,
                    // Also while the thumbs up shows and during a follow-up: the row is his floor, and
                    // taking it away while he's on it put him on top of the reply text.
                    walkway: ([.thinking, .speaking, .success].contains(model.state)
                              || (model.state == .listening && model.content.reply != nil)) && !reduceMotion,
                    highlighted: reduceMotion ? .max : model.pointed
                )
                    .frame(width: layout.width, alignment: .leading)
                    // Text appears at once; only the pill's outline animates.
                    .transaction { $0.animation = nil }
            }
        }
        .frame(width: layout.width, alignment: .top)
        .background(Theme.hud)
        .clipShape(shape)
        .overlay(alignment: .topTrailing) {
            // He sits on the band's bottom edge on the right shoulder, legs hanging below it.
            // Not drawn while nobody can see him: that stops every loop, timer and animation at once.
            if model.visible {
                BuddyView(
                    state: model.state,
                    micLevel: model.micLevel,
                    reply: model.content.reply,
                    pillWidth: layout.width,
                    shoulder: layout.shoulder,
                    canWalk: layout.isExpanded,
                    working: model.working,
                    leisure: model.leisure,
                    calm: model.calm,
                    onPoint: { model.pointed = $0 }
                )
                    .id(model.buddyEpoch)
                    .frame(width: layout.shoulder, height: layout.bandHeight, alignment: .bottom)
            }
        }
        .animation(resize, value: layout)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var band: some View {
        HStack(spacing: 0) {
            Group {
                if model.state == .listening {
                    HStack(spacing: 6) {
                        LiveTag()
                        Waveform(level: model.micLevel)
                    }
                    .transaction { $0.animation = nil }
                }
            }
            .frame(width: layout.shoulder)

            Color.clear.frame(width: model.notch.width)

            // The robot's seat. He's drawn in an overlay outside the clip so his legs dangle over the edge.
            Color.clear.frame(width: layout.shoulder)
        }
        .frame(height: layout.bandHeight)
    }
}

/// Transcript, reply, output and footer. Flush-left, 16pt insets.
private struct ExpandedContent: View {
    let content: HUDContent
    var walkway = false
    var highlighted = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let transcript = content.transcript {
                Text(transcript)
                    .textStyle(.speechMd)
                    .foregroundStyle(Theme.onHudMuted)
                    .lineLimit(2)
            }
            if let reply = content.reply {
                ReplyText(reply: reply, highlighted: highlighted)
                    .foregroundStyle(Theme.onHud)
                    .lineLimit(HUDContent.maxSpeechLines)
            }
            if !content.visibleOutput.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(content.visibleOutput.enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .textStyle(.dataMd)
                            .foregroundStyle(Theme.onHud)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.hudRaised, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            if content.hasFooter {
                footer
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, walkway ? 8 + Talk.walkway : 8)
        .padding(.bottom, 16)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var footer: some View {
        HStack(spacing: 6) {
            ForEach(content.chips, id: \.self) { chip in
                Text(chip.text)
                    .textStyle(.dataSm)
                    .foregroundStyle(chip.kind == .ok ? Theme.success : Theme.error)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 2)
                    .background(Theme.hudRaised, in: RoundedRectangle(cornerRadius: 3))
            }
            if let meta = content.meta {
                Text(meta)
                    .textStyle(.dataSm)
                    .foregroundStyle(Theme.onHudMuted)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            ForEach(content.keys, id: \.self) { hint in
                HStack(spacing: 4) {
                    Text(hint.key)
                        .textStyle(.keycap)
                        .foregroundStyle(Theme.onHud)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 2)
                        .background(Theme.hudRaised, in: RoundedRectangle(cornerRadius: 3))
                    Text(hint.action)
                        .textStyle(.dataSm)
                        .foregroundStyle(Theme.onHudMuted)
                }
            }
        }
    }
}

/// Nova's reply in the casual cut, with `code` spans in the mono cut (DESIGN.md: the one
/// allowed mix within a line). The bits the robot has pointed at are inverted, like a label.
private struct ReplyText: View {
    let reply: String
    let highlighted: Int

    var body: some View {
        var text = AttributedString()
        for part in Talk.segments(reply) {
            var run = AttributedString(part.text)
            run.font = part.code ? Recursive.font(size: 17, weight: 400, casual: 0, mono: 1) : TextStyle.speechLg.font
            if let i = part.emphasis, i < highlighted {
                run.foregroundColor = Theme.hud
                run.backgroundColor = Theme.onHud
            }
            text += run
        }
        return Text(text).tracking(TextStyle.speechLg.tracking)
    }
}

/// The amber LIVE tag: the text form of "the mic is open".
private struct LiveTag: View {
    var body: some View {
        Text("LIVE")
            .textStyle(.labelCaps)
            .foregroundStyle(Theme.hud)
            .padding(.horizontal, 3)
            .padding(.vertical, 1)
            .background(Theme.amber, in: RoundedRectangle(cornerRadius: 3))
    }
}

/// Eight amber bars that follow the mic level like a little graphic EQ: center bars run taller,
/// each bar jitters on its own, and a peak cap hangs over each bar before it drops.
/// The motion lives in NovaKit (`EQMeter`). Without a mic (phase 1) it idles at a mid level.
private struct Waveform: View {
    let level: Double?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var meter = MeterBox()
    private static let bars = 8
    private static let maxHeight: CGFloat = 14

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: reduceMotion)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            let snapshot = reduceMotion ? nil : meter.advance(level: level ?? 0.55, time: t)
            HStack(alignment: .bottom, spacing: 2) {
                ForEach(0..<Self.bars, id: \.self) { i in
                    bar(level: snapshot?.levels[i] ?? staticLevel(i), peak: snapshot?.peaks[i])
                }
            }
            .frame(height: Self.maxHeight, alignment: .bottom)
        }
    }

    private func bar(level: Double, peak: Double?) -> some View {
        let height = 3 + (Self.maxHeight - 5) * CGFloat(level)
        return ZStack(alignment: .bottom) {
            Capsule()
                .fill(Theme.amber)
                .frame(width: 3, height: height)
            if let peak {
                Capsule()
                    .fill(Theme.amber)
                    .frame(width: 3, height: 1.5)
                    .offset(y: -(3.5 + (Self.maxHeight - 5) * CGFloat(peak)))
            }
        }
        .frame(width: 3, height: Self.maxHeight, alignment: .bottom)
    }

    /// Reduce Motion: a still EQ shape at the current level.
    private func staticLevel(_ bar: Int) -> Double {
        (level ?? 0.55) * EQMeter.envelope(bar: bar, of: Self.bars) * 0.7
    }
}

/// Holds the meter between frames without triggering view updates (the timeline drives redraws).
@MainActor
private final class MeterBox {
    private var meter = EQMeter(bars: 8)
    private var lastTime: Double?

    func advance(level: Double, time: Double) -> EQMeter {
        let dt = lastTime.map { time - $0 } ?? 0
        lastTime = time
        meter.update(level: level, time: time, dt: dt)
        return meter
    }
}
