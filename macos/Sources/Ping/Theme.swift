import AppKit
import SwiftUI

/// Colour tokens from ping-redesign.pen. Each one resolves per appearance, so views
/// never branch on light/dark themselves.
enum Theme {
    static let popBackground = token(dark: 0x1E2126D9, light: 0xF7F7F9E6)
    static let popStroke = token(dark: 0xFFFFFF1F, light: 0x00000014)
    static let text = token(dark: 0xFFFFFFFF, light: 0x1D1D1FFF)
    static let text2 = token(dark: 0xFFFFFF8C, light: 0x1D1D1F99)
    static let text3 = token(dark: 0xFFFFFF59, light: 0x1D1D1F66)
    static let tile = token(dark: 0xFFFFFF0D, light: 0x0000000A)
    static let divider = token(dark: 0xFFFFFF14, light: 0x00000012)
    static let slot = token(dark: 0xFFFFFF0A, light: 0x0000000D)
    static let hover = token(dark: 0xFFFFFF14, light: 0x0000000F)
    static let fast = token(dark: 0x2FB463FF, light: 0x1FAE5BFF)
    static let ok = token(dark: 0xD4A017FF, light: 0xE0A106FF)
    static let slower = token(dark: 0xDB7A2CFF, light: 0xF07A1AFF)
    static let slow = token(dark: 0xD9544AFF, light: 0xE5483BFF)
    static let alertBackground = token(dark: 0xD9544A1A, light: 0xE5483B14)
    static let toggle = token(dark: 0x30D158FF, light: 0x34C759FF)
    static let segmentOn = token(dark: 0xFFFFFF2E, light: 0xFFFFFFFF)

    private static func token(dark: UInt32, light: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            let rgba = isDark ? dark : light
            func channel(_ shift: UInt32) -> CGFloat { CGFloat((rgba >> shift) & 0xFF) / 255 }
            return NSColor(
                srgbRed: channel(24), green: channel(16), blue: channel(8), alpha: channel(0)
            )
        })
    }
}

extension Band {
    var color: Color {
        switch self {
        case .fast: return Theme.fast
        case .ok: return Theme.ok
        case .slower: return Theme.slower
        case .slow: return Theme.slow
        }
    }
}

extension Quality {
    var color: Color {
        switch self {
        case .good: return Theme.fast
        case .fair: return Theme.ok
        case .poor, .offline: return Theme.slow
        case .unknown: return Theme.text3
        }
    }
}

/// Bundled in Resources/Fonts and registered by `ATSApplicationFontsPath`.
extension Font {
    enum Inter: String { case regular = "Regular", medium = "Medium", semibold = "SemiBold" }
    enum Mono: String { case regular = "Regular", medium = "Medium" }

    static func inter(_ size: CGFloat, _ weight: Inter = .regular) -> Font {
        .custom("Inter-\(weight.rawValue)", fixedSize: size)
    }

    static func mono(_ size: CGFloat, _ weight: Mono = .regular) -> Font {
        .custom("JetBrainsMono-\(weight.rawValue)", fixedSize: size)
    }
}
