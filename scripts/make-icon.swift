// Renders Nova's app icon (1024×1024) from DESIGN.md's robot shapes and tokens.
// swift scripts/make-icon.swift <out.png>
import AppKit
import SwiftUI

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

let hud = Color(hex: 0x000000), raised = Color(hex: 0x1C1916), rim = Color(hex: 0x383531)
let onHud = Color(hex: 0xEEE9E1), muted = Color(hex: 0xA9A49D)

/// The headphone band: an arch from cup to cup over his head.
struct Band: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.maxY))
        p.addCurve(to: CGPoint(x: r.maxX, y: r.maxY),
                   control1: CGPoint(x: r.minX, y: r.minY - r.height * 0.25),
                   control2: CGPoint(x: r.maxX, y: r.minY - r.height * 0.25))
        return p
    }
}

/// The MacBook notch: square top, round bottom corners.
struct Notch: Shape {
    func path(in r: CGRect) -> Path {
        UnevenRoundedRectangle(bottomLeadingRadius: r.height * 0.5, bottomTrailingRadius: r.height * 0.5, style: .continuous).path(in: r)
    }
}

// One DESIGN.md pixel = k icon pixels (head 20×15 → 480×360).
let k: CGFloat = 24

struct Icon: View {
    var body: some View {
        ZStack {
            // macOS grid: an 824pt squircle on the 1024 canvas.
            RoundedRectangle(cornerRadius: 185, style: .continuous)
                .fill(LinearGradient(colors: [raised, hud], startPoint: .top, endPoint: .bottom))
                .overlay(RoundedRectangle(cornerRadius: 185, style: .continuous).strokeBorder(rim, lineWidth: 6))
                .frame(width: 824, height: 824)
            // The notch, flush with the top edge like on a MacBook.
            Notch().fill(hud).frame(width: 330, height: 84).offset(y: -412 + 42)
            ZStack {
                // Headphone band behind the head and antenna.
                Band().stroke(muted, style: StrokeStyle(lineWidth: 2 * k, lineCap: .round))
                    .frame(width: 21 * k, height: 11 * k).offset(y: -5.5 * k - 30)
                // Antenna: stem and lamp.
                Capsule().fill(muted).frame(width: 1.5 * k, height: 4 * k).offset(y: -9.5 * k)
                Circle().fill(onHud).frame(width: 3.8 * k, height: 3.8 * k).offset(y: -11.5 * k)
                // Head, visor, eyes.
                RoundedRectangle(cornerRadius: 4.5 * k, style: .continuous).fill(onHud)
                    .frame(width: 20 * k, height: 15 * k)
                RoundedRectangle(cornerRadius: 2.5 * k, style: .continuous).fill(hud)
                    .frame(width: 15 * k, height: 8 * k).offset(y: -0.4 * k)
                HStack(spacing: 2.5 * k) {
                    Circle().fill(onHud).frame(width: 2.6 * k)
                    Circle().fill(onHud).frame(width: 2.6 * k)
                }
                .frame(height: 2.6 * k).offset(y: -0.4 * k)
                // Cups over his ears.
                HStack(spacing: 20 * k - 1.5 * k) {
                    RoundedRectangle(cornerRadius: 2 * k, style: .continuous).fill(muted).frame(width: 4 * k, height: 8 * k)
                    RoundedRectangle(cornerRadius: 2 * k, style: .continuous).fill(muted).frame(width: 4 * k, height: 8 * k)
                }
                .offset(y: -0.5 * k)
            }
            .offset(y: 70)
        }
        .frame(width: 1024, height: 1024)
    }
}

let out = CommandLine.arguments[1]
MainActor.assumeIsolated {
    let r = ImageRenderer(content: Icon())
    r.scale = 1
    guard let cg = r.cgImage else { fatalError("render failed") }
    let rep = NSBitmapImageRep(cgImage: cg)
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
}
