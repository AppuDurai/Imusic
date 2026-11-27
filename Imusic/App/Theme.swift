import SwiftUI

/// Single source of truth for the pitch-black / KTM orange look.
enum Theme {
    static let background = Color.black
    static let text = Color.white
    static let orange = Color(hex: "#FF6600")
    static let inactive = orange.opacity(0.40)
    static let hairline = orange.opacity(0.22)
    static let elevated = Color.black

    static let bandFrequencies: [String] = ["31", "62", "125", "250", "500", "1k", "2k", "4k", "8k", "16k"]

    // Bundled OFL fonts (downloaded by CI into Imusic/Resources/Fonts).
    enum FontKind {
        case ui        // Inter — body copy and buttons
        case label     // Barlow Condensed — amplifier-style labels
        case mono      // JetBrains Mono — dial readouts and numbers
    }

    static func font(_ kind: FontKind = .ui, _ style: Font.TextStyle = .body,
                     size: CGFloat? = nil, weight: Font.Weight = .regular) -> Font {
        let pointSize = size ?? defaultSize(for: style)
        switch kind {
        case .ui:
            return Font.custom("Inter", size: pointSize).weight(weight)
        case .label:
            return Font.custom("Barlow Condensed", size: pointSize).weight(.semibold)
        case .mono:
            return Font.custom("JetBrains Mono", size: pointSize)
                .weight(weight == .regular ? .regular : .bold)
        }
    }

    static func defaultSize(for style: Font.TextStyle) -> CGFloat {
        switch style {
        case .largeTitle: return 34
        case .title: return 28
        case .title2: return 22
        case .title3: return 20
        case .headline: return 17
        case .body: return 17
        case .callout: return 16
        case .subheadline: return 15
        case .footnote: return 13
        case .caption: return 12
        case .caption2: return 11
        @unknown default: return 17
        }
    }
}

extension Color {
    init(hex: String) {
        let raw = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        var value: UInt64 = 0
        Scanner(string: raw).scanHexInt64(&value)
        let r = Double((value >> 16) & 0xFF) / 255
        let g = Double((value >> 8) & 0xFF) / 255
        let b = Double(value & 0xFF) / 255
        self.init(red: r, green: g, blue: b)
    }
}
