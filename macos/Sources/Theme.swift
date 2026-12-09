import AppKit
import SwiftUI

enum Theme {
    private static func dynamic(_ dark: UInt32, _ light: UInt32) -> NSColor {
        NSColor(name: nil) { appearance in
            let v = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            return NSColor(
                srgbRed: CGFloat((v >> 16) & 0xff) / 255.0,
                green: CGFloat((v >> 8) & 0xff) / 255.0,
                blue: CGFloat(v & 0xff) / 255.0,
                alpha: 1.0
            )
        }
    }

    private static func dynamicAlpha(_ dark: (UInt32, CGFloat), _ light: (UInt32, CGFloat)) -> NSColor {
        NSColor(name: nil) { appearance in
            let pair = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            let v = pair.0
            return NSColor(
                srgbRed: CGFloat((v >> 16) & 0xff) / 255.0,
                green: CGFloat((v >> 8) & 0xff) / 255.0,
                blue: CGFloat(v & 0xff) / 255.0,
                alpha: pair.1
            )
        }
    }

    // Surfaces (Sombre Socle / Clair sable)
    static let bgNS = dynamic(0x131316, 0xece3d0)
    static let mainNS = dynamic(0x1c1c1f, 0xf7f1e3)
    static let sideNS = dynamic(0x232327, 0xf7f1e3)
    static let cardNS = dynamic(0x232327, 0xefe7d3)
    static let floatNS = dynamic(0x2c2c31, 0xfbf7ec)
    static let controlNS = dynamic(0x2c2c31, 0xe1d6bd)
    static let controlHoverNS = dynamic(0x38383e, 0xd8cbae)
    static let surfaceHoverNS = dynamic(0x2c2c31, 0xe6dbc0)
    static let surfaceSelectedNS = dynamic(0x35353a, 0xdbcdae)
    static let borderNS = dynamicAlpha((0xffffff, 0.09), (0xd6c9ab, 1.0))

    // Textes
    static let textStrongNS = dynamic(0xffffff, 0x1c180e)
    static let textNS = dynamic(0xf5f5f7, 0x2b2619)
    static let textMutedNS = dynamic(0x98989f, 0x5c533d)

    // Marque & Accent Flat Round (Bleu pastel sombre / Orange sable clair)
    static let brandMNS = dynamic(0x7dd3e8, 0xa8501c)
    static let accentNS = dynamic(0x84c2ff, 0xe78a4e)
    static let onAccentNS = dynamic(0x062847, 0x1c180e)
    static let accentTextNS = dynamic(0x84c2ff, 0xa8501c)

    // SwiftUI Colors
    static let bg = Color(nsColor: bgNS)
    static let main = Color(nsColor: mainNS)
    static let side = Color(nsColor: sideNS)
    static let card = Color(nsColor: cardNS)
    static let float = Color(nsColor: floatNS)
    static let control = Color(nsColor: controlNS)
    static let controlHover = Color(nsColor: controlHoverNS)
    static let surfaceHover = Color(nsColor: surfaceHoverNS)
    static let surfaceSelected = Color(nsColor: surfaceSelectedNS)
    static let border = Color(nsColor: borderNS)

    static let textStrong = Color(nsColor: textStrongNS)
    static let text = Color(nsColor: textNS)
    static let textMuted = Color(nsColor: textMutedNS)

    static let brandM = Color(nsColor: brandMNS)
    static let accent = Color(nsColor: accentNS)
    static let onAccent = Color(nsColor: onAccentNS)
    static let accentText = Color(nsColor: accentTextNS)

    // Pastilles pastel de référence Flat Round
    static let cyanBg = Color(hex: 0x7dd3e8)
    static let cyanFg = Color(hex: 0x092c36)
    static let mintBg = Color(hex: 0x8ee6ad)
    static let mintFg = Color(hex: 0x0e331c)
    static let lavBg = Color(hex: 0xb8a9ff)
    static let lavFg = Color(hex: 0x20164d)
    static let peachBg = Color(hex: 0xf9cf87)
    static let peachFg = Color(hex: 0x422804)
    static let lilacBg = Color(hex: 0xe2a8f8)
    static let lilacFg = Color(hex: 0x381147)
    static let coralBg = Color(hex: 0xf79d9d)
    static let coralFg = Color(hex: 0x4a1010)

    static let okText = Color(nsColor: dynamic(0x8ee6ad, 0x276038))
    static let warnText = Color(nsColor: dynamic(0xf9cf87, 0x764b06))
    static let badText = Color(nsColor: dynamic(0xf79d9d, 0x9e2c1b))
    static let rateDl = Color(nsColor: dynamic(0x7dd3e8, 0x035a87))
    static let rateUl = Color(nsColor: dynamic(0xb8a9ff, 0xa8501c))

    // Rayons Flat Round (préréglage Rond = 16)
    static let paneRadius: CGFloat = 12
    static let cardRadius: CGFloat = 12
    static let subcardRadius: CGFloat = 10
    static let rowRadius: CGFloat = 10
    static let controlRadius: CGFloat = 9
    static let sheetRadius: CGFloat = 26

    static func tileColors(index: Int) -> (Color, Color) {
        switch abs(index) % 5 {
        case 0: return (cyanBg, cyanFg)
        case 1: return (lavBg, lavFg)
        case 2: return (mintBg, mintFg)
        case 3: return (peachBg, peachFg)
        default: return (lilacBg, lilacFg)
        }
    }
}

extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xff) / 255.0,
            green: Double((hex >> 8) & 0xff) / 255.0,
            blue: Double(hex & 0xff) / 255.0,
            opacity: alpha
        )
    }
}

struct BrandWordmark: View {
    var fontSize: CGFloat = 14
    var body: some View {
        HStack(spacing: 0) {
            Text("m").foregroundColor(Theme.brandM)
            Text("SYNCH").foregroundColor(Theme.textStrong)
        }
        .font(.system(size: fontSize, weight: .bold))
    }
}

struct PastelPill: View {
    let text: String
    let bg: Color
    let fg: Color
    var showDot: Bool = false

    var body: some View {
        HStack(spacing: 5) {
            if showDot {
                Circle().fill(fg).frame(width: 6, height: 6)
            }
            Text(text)
                .font(.system(size: 11, weight: .semibold))
                .lineLimit(1)
        }
        .foregroundColor(fg)
        .padding(.horizontal, 9)
        .padding(.vertical, 3)
        .background(Capsule().fill(bg))
    }
}

extension View {
    func flatRoundSheet() -> some View {
        self
            .presentationBackground(Theme.main)
            .presentationCornerRadius(Theme.sheetRadius)
    }

    func flatRoundSurface(radius: CGFloat = Theme.cardRadius, fill: Color = Theme.card) -> some View {
        self
            .background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(fill))
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(Theme.border, lineWidth: 0.5)
            )
    }
}
