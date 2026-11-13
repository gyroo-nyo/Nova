/// What the expanded notch pill shows below the notch. Empty content means the pill stays compact.
/// See DESIGN.md → Components → Notch HUD parts.
public struct HUDContent: Equatable, Sendable {
    /// Max lines of speech (transcript or reply) in the notch. Anything longer goes to the clipboard.
    public static let maxSpeechLines = 4
    /// Max lines of command output in the notch.
    public static let maxOutputLines = 6

    public var transcript: String?
    public var reply: String?
    public var output: [String]
    public var chips: [ResultChip]
    public var meta: String?
    public var keys: [KeyHint]

    public init(
        transcript: String? = nil,
        reply: String? = nil,
        output: [String] = [],
        chips: [ResultChip] = [],
        meta: String? = nil,
        keys: [KeyHint] = []
    ) {
        self.transcript = transcript
        self.reply = reply
        self.output = output
        self.chips = chips
        self.meta = meta
        self.keys = keys
    }

    public static let empty = HUDContent()

    public var isEmpty: Bool { self == .empty }

    /// Output trimmed to what fits in the notch.
    public var visibleOutput: [String] { Array(output.prefix(Self.maxOutputLines)) }

    /// True when some output didn't fit and must be sent elsewhere.
    public var isOutputTruncated: Bool { output.count > Self.maxOutputLines }

    /// Whether the bottom row (chips, meta, key hints) has anything in it.
    public var hasFooter: Bool { !chips.isEmpty || meta != nil || !keys.isEmpty }
}

/// A pass/fail count chip. Always carries a glyph and a number, never color alone.
public struct ResultChip: Hashable, Sendable {
    public enum Kind: Sendable { case ok, fail }

    public var kind: Kind
    public var count: Int
    public var label: String

    public init(_ kind: Kind, _ count: Int, _ label: String) {
        self.kind = kind
        self.count = count
        self.label = label
    }

    public var glyph: String { kind == .ok ? "✓" : "✕" }
    public var text: String { "\(glyph) \(count) \(label)" }
}

/// A keyboard hint such as `⏎ open`. Every action in the notch has a key; there are no buttons.
public struct KeyHint: Hashable, Sendable {
    public var key: String
    public var action: String

    public init(_ key: String, _ action: String) {
        self.key = key
        self.action = action
    }
}
