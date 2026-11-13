import AppKit
import CoreText
import SwiftUI

/// Color and type tokens from DESIGN.md. Use these, never literal colors or system fonts, in Nova's UI.
enum Theme {
    // Notch HUD: always dark, because it is part of the bezel.
    static let hud = Color(hex: 0x000000)
    static let hudRaised = Color(hex: 0x1C1916)
    static let onHud = Color(hex: 0xEEE9E1)
    static let onHudMuted = Color(hex: 0xA9A49D)
    /// VU amber. Means "the mic is open" and nothing else.
    static let amber = Color(hex: 0xF8AC3D)
    static let success = Color(hex: 0x7CCD8E)
    static let error = Color(hex: 0xED7761)
    /// DESIGN.md border-dark: hairlines between rows on dark surfaces.
    static let borderDark = Color(hex: 0x383531)
}

extension Color {
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}

// MARK: - Type

/// DESIGN.md typography. Casual cut = Nova speaking; mono cut = something a machine produced.
enum TextStyle {
    case speechLg, speechMd, dataMd, dataSm, labelCaps, keycap

    var font: Font {
        switch self {
        case .speechLg: Recursive.font(size: 17, weight: 400, casual: 1, mono: 0)
        case .speechMd: Recursive.font(size: 15, weight: 400, casual: 1, mono: 0)
        case .dataMd: Recursive.font(size: 12, weight: 400, casual: 0, mono: 1)
        case .dataSm: Recursive.font(size: 11, weight: 400, casual: 0, mono: 1)
        case .labelCaps: Recursive.font(size: 10, weight: 700, casual: 0, mono: 1)
        case .keycap: Recursive.font(size: 11, weight: 700, casual: 0, mono: 1)
        }
    }

    /// Tracking in points (DESIGN.md gives em; converted at each size).
    var tracking: CGFloat {
        switch self {
        case .speechLg: -0.005 * 17
        case .labelCaps: 0.1 * 10
        case .dataSm: 0.01 * 11
        default: 0
        }
    }
}

extension View {
    func textStyle(_ style: TextStyle) -> some View {
        font(style.font).tracking(style.tracking)
    }
}

/// The bundled Recursive variable font (SIL OFL, see Fonts/OFL.txt).
enum Recursive {
    private static let postScriptName = "RecursiveMonoLnr-Light"

    /// Registers the bundled font for this process. Call once at launch.
    static func register() {
        guard let url = Bundle.main.url(forResource: "Recursive", withExtension: "ttf") else {
            assertionFailure("Recursive.ttf missing from the app bundle")
            return
        }
        CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
    }

    static func font(size: CGFloat, weight: Double, casual: Double, mono: Double) -> Font {
        let variation: [NSNumber: NSNumber] = [
            NSNumber(value: axis("wght")): NSNumber(value: weight),
            NSNumber(value: axis("CASL")): NSNumber(value: casual),
            NSNumber(value: axis("MONO")): NSNumber(value: mono),
            NSNumber(value: axis("CRSV")): NSNumber(value: 0),
        ]
        let descriptor = NSFontDescriptor(fontAttributes: [
            .name: postScriptName,
            NSFontDescriptor.AttributeName(rawValue: kCTFontVariationAttribute as String): variation,
        ])
        guard let nsFont = NSFont(descriptor: descriptor, size: size) else {
            // DESIGN.md fallback stacks.
            return mono > 0 ? .system(size: size, design: .monospaced) : .system(size: size, design: .rounded)
        }
        return Font(nsFont as CTFont)
    }

    /// Four-character OpenType axis tag as an integer, e.g. "wght".
    private static func axis(_ tag: String) -> UInt32 {
        tag.utf8.reduce(0) { ($0 << 8) | UInt32($1) }
    }
}
