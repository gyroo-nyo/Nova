import Foundation

/// The robot's talking choreography. While a reply is up he strolls left to right along a
/// walkway under the notch at about reading pace, arms crossed, as if he's saying the sentence.
/// At each important bit (a `code` span or a number) he stops, points at it, and it lights up.
public enum Talk {
    /// Words he points at per reply, so it stays a gesture and doesn't become a dance.
    public static let maxPoints = 3

    /// A run of reply text. Code spans use the mono cut; `emphasis` numbers the bits he points at.
    public struct Segment: Equatable, Sendable {
        public var text: String
        public var code: Bool
        public var emphasis: Int?
    }

    /// The reply split into plain text, `code` spans and numbers, backticks removed.
    public static func segments(_ reply: String) -> [Segment] {
        var out: [Segment] = []
        var count = 0
        func next() -> Int? {
            defer { count += 1 }
            return count < maxPoints ? count : nil
        }
        for (i, part) in reply.split(separator: "`", omittingEmptySubsequences: false).enumerated() {
            if i.isMultiple(of: 2) == false {
                if !part.isEmpty { out.append(Segment(text: String(part), code: true, emphasis: next())) }
                continue
            }
            var rest = part[...]
            while let number = rest.firstMatch(of: /\d+(?:[,.:]\d+)*/) {
                if number.range.lowerBound > rest.startIndex {
                    out.append(Segment(text: String(rest[..<number.range.lowerBound]), code: false, emphasis: nil))
                }
                out.append(Segment(text: String(number.output), code: false, emphasis: next()))
                rest = rest[number.range.upperBound...]
            }
            if !rest.isEmpty { out.append(Segment(text: String(rest), code: false, emphasis: nil)) }
        }
        return out
    }

    /// Where each pointed-at bit starts, as a fraction 0..<1 of the reply, left to right.
    public static func emphasis(in reply: String) -> [Double] {
        let parts = segments(reply)
        let total = Double(parts.reduce(0) { $0 + $1.text.count })
        var offset = 0
        var points: [Double] = []
        for part in parts {
            if part.emphasis != nil { points.append(Double(offset) / total) }
            offset += part.text.count
        }
        return points
    }

    /// Height of the walkway under the band. The notch is a physical cutout, so beside it
    /// he'd be hidden; below it he can walk the whole width of the pill.
    public static let walkway = 26.0

    /// Where to stand to point at a spot `fraction` along the reply, as an x offset from his seat
    /// (the middle of the right shoulder). Negative is left. Keeps clear of the rounded corners.
    public static func standX(at fraction: Double, pillWidth: Double, shoulder: Double) -> Double {
        let left = 28.0
        let seat = pillWidth - shoulder / 2
        let spot = left + min(max(fraction, 0), 1) * max(0, seat - left)
        return spot - seat
    }

    /// About how long skimming the reply takes (330 words a minute), clamped. He doesn't make you wait for slow readers.
    public static func readingTime(of reply: String) -> Double {
        let words = Double(reply.split(whereSeparator: \.isWhitespace).count)
        return min(max(words / 5.5, 1.6), 6)
    }

    /// How long a reply stays before anything replaces it: his whole stroll back to his seat, or
    /// the reading time if that's longer. The follow-up listening waits this long too: it takes
    /// the walkway away, so starting it mid-stroll left him walking over the reply text.
    public static func holdTime(reply: String, pillWidth: Double, shoulder: Double) -> Double {
        guard walks(reply) else { return readingTime(of: reply) }
        return max(plan(reply: reply, pillWidth: pillWidth, shoulder: shoulder).duration, readingTime(of: reply))
    }

    /// Short replies are read before he could cross the notch, so he speaks them from his seat.
    public static let shortReplyWords = 8
    public static func walks(_ reply: String) -> Bool {
        reply.split(whereSeparator: \.isWhitespace).count > shortReplyWords
    }

    /// Kept for the HUD's hold time on replies without a walk (Reduce Motion, compact pill).
    public static func duration(of reply: String) -> Double { readingTime(of: reply) }

    /// Points per second.
    /// Quick enough not to keep you waiting, slow enough that he walks rather than dashes.
    public static let briskSpeed = 130.0
    public static let maxStrollSpeed = 95.0
    /// Seconds for a jump down to the walkway or back up to his seat.
    public static let jumpTime = 0.6
    /// Seconds he stops at each word to point.
    public static let pointTime = 0.7

    public struct Plan: Equatable, Sendable {
        /// Left end of the stroll (x offset from his seat).
        public var start: Double
        /// Where he stops to point, left to right.
        public var stops: [Double]
        public var strollSpeed: Double
        /// Worst case, from his seat: jump down, walk to the start, stroll, point, jump up.
        public var duration: Double
    }

    public static func plan(reply: String, pillWidth: Double, shoulder: Double) -> Plan {
        let start = standX(at: 0, pillWidth: pillWidth, shoulder: shoulder)
        let stops = emphasis(in: reply).map { standX(at: $0, pillWidth: pillWidth, shoulder: shoulder) }
        let distance = -start
        let stroll = max(readingTime(of: reply), distance / maxStrollSpeed)
        let duration = 2 * jumpTime + distance / briskSpeed + stroll + pointTime * Double(stops.count)
        return Plan(start: start, stops: stops, strollSpeed: distance > 0 ? distance / stroll : maxStrollSpeed, duration: duration)
    }
}

/// One walk cycle as a function of phase (cycles), so the view can sample it every frame.
/// Legs swing opposite each other, the body dips while the legs are spread and rises as
/// they pass, and he rolls a little side to side. At every half cycle the legs are together
/// and everything is at rest, so a walk that lasts a whole number of half cycles stops clean.
public struct Gait: Equatable, Sendable {
    /// Leg angle in degrees (the other leg mirrors it).
    public var leg: Double
    /// How far the body dips, in points.
    public var dip: Double
    /// Body roll in degrees.
    public var roll: Double

    public static let rest = Gait(leg: 0, dip: 0, roll: 0)

    /// `stride` scales the whole cycle: about 0.7 for a stroll, 1 for a brisk walk.
    public static func at(phase: Double, stride: Double) -> Gait {
        let s = sin(2 * .pi * phase)
        return Gait(leg: 24 * stride * s, dip: 1.4 * stride * s * s, roll: 2 * stride * s)
    }

    /// Cycles per second near `base` such that `seconds` holds a whole number of half cycles.
    public static func cadence(for seconds: Double, base: Double) -> Double {
        guard seconds > 0 else { return base }
        return max(1, (seconds * base * 2).rounded()) / 2 / seconds
    }
}
