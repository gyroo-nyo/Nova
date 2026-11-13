import Foundation

/// The listening waveform drawn as a little graphic EQ: center bars run taller, each bar
/// jitters on its own, rises fast and falls slower, and a peak cap holds briefly over each bar
/// before dropping. All of it is amber and only shown while the mic is open.
public struct EQMeter: Equatable, Sendable {
    public let bars: Int
    /// Current bar heights, 0...1.
    public private(set) var levels: [Double]
    /// Peak cap heights, 0...1. Always at or above the bar.
    public private(set) var peaks: [Double]
    private var holds: [Double]

    /// Seconds a peak cap stays put before it starts to fall.
    public static let peakHold = 0.35
    /// Peak fall speed in full heights per second.
    public static let peakFall = 1.4
    /// How fast bars rise and fall toward their target, per second.
    public static let attack = 30.0
    public static let release = 8.0

    public init(bars: Int) {
        self.bars = bars
        levels = Array(repeating: 0, count: bars)
        peaks = Array(repeating: 0, count: bars)
        holds = Array(repeating: 0, count: bars)
    }

    /// Center-weighted shape: middle bars reach full height, the outer ones about 55%.
    public static func envelope(bar: Int, of bars: Int) -> Double {
        guard bars > 1 else { return 1 }
        let x = (Double(bar) + 0.5) / Double(bars)
        return 0.55 + 0.45 * sin(.pi * x)
    }

    /// Per-bar wobble in 0.35...1, so the bars don't move in lockstep.
    public static func jitter(bar: Int, time: Double) -> Double {
        let b = Double(bar)
        let a = sin(time * (9 + b * 1.7) + b * 2.1)
        let c = sin(time * (5.3 + b * 0.9) + b * 0.7)
        return 0.35 + 0.65 * ((a + c) / 4 + 0.5)
    }

    /// The height a bar is heading for at this mic level and time.
    public static func target(bar: Int, of bars: Int, level: Double, time: Double) -> Double {
        let level = min(max(level, 0), 1)
        return level * envelope(bar: bar, of: bars) * jitter(bar: bar, time: time)
    }

    /// Advances the meter by `dt` seconds toward the mic `level` (0...1).
    public mutating func update(level: Double, time: Double, dt: Double) {
        let dt = min(max(dt, 0), 0.1)
        for i in 0..<bars {
            let goal = Self.target(bar: i, of: bars, level: level, time: time)
            let rate = goal > levels[i] ? Self.attack : Self.release
            levels[i] += (goal - levels[i]) * min(1, rate * dt)

            if levels[i] >= peaks[i] {
                peaks[i] = levels[i]
                holds[i] = Self.peakHold
            } else if holds[i] > 0 {
                holds[i] -= dt
            } else {
                peaks[i] = max(levels[i], peaks[i] - Self.peakFall * dt)
            }
        }
    }
}
