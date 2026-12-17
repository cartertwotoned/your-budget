import SwiftUI
import UIKit

extension Color {
    /// A color that adapts to light and dark mode.
    init(light: UIColor, dark: UIColor) {
        self.init(uiColor: UIColor { $0.userInterfaceStyle == .dark ? dark : light })
    }

    init(r: Double, g: Double, b: Double) {
        self.init(red: r / 255, green: g / 255, blue: b / 255)
    }
}

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}

/// App-wide colors and sizes. Inspired by clean banking apps: quiet backgrounds,
/// strong type, and a soft accent color (green unless the user picks another).
/// The accent itself comes from `@Environment(\.accent)` so it can change live.
enum Theme {
    static let background = Color(light: UIColor(hex: 0xF4F3EF), dark: UIColor(hex: 0x000000))
    static let card = Color(light: UIColor(hex: 0xFFFFFF), dark: UIColor(hex: 0x141414))
    static let cardRaised = Color(light: UIColor(hex: 0xF4F3EF), dark: UIColor(hex: 0x1F1F1F))
    static let hairline = Color(light: UIColor(hex: 0xE6E4DE), dark: UIColor(hex: 0x262626))
    /// Income is always green, whatever the accent, because green means money coming in.
    static let income = Color(light: UIColor(hex: 0x2F8F63), dark: UIColor(hex: 0x6CC596))
    /// Wishlist savings in rings and breakdowns.
    static let savings = Color(light: UIColor(hex: 0xA8873A), dark: UIColor(hex: 0xE2C072))
    /// Money moved between budgets.
    static let transfer = Color(light: UIColor(hex: 0x4A6FA5), dark: UIColor(hex: 0x8FB0E0))
    static let danger = Color(light: UIColor(hex: 0xD9473F), dark: UIColor(hex: 0xFF6B60))
    static let warning = Color(light: UIColor(hex: 0xC98A16), dark: UIColor(hex: 0xF2B544))
    static let secondaryText = Color(light: UIColor(hex: 0x6E6C66), dark: UIColor(hex: 0x9A9A9A))
    static let other = Color(light: UIColor(hex: 0x9C9A94), dark: UIColor(hex: 0x7A7A7A))

    static let cornerRadius: CGFloat = 24
    static let smallRadius: CGFloat = 16

    /// Serif display font for titles, sans-serif for everything else.
    static func display(_ size: CGFloat, weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight, design: .serif)
    }

    static func number(_ size: CGFloat, weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight).monospacedDigit()
    }
}

/// Accent colors the user can choose from. Each one is tuned separately for light mode, dark mode,
/// and solid buttons with white text (all at least 4.5:1 contrast), so every option looks right.
enum AccentChoice: String, CaseIterable, Identifiable {
    case green, blue, indigo, violet, rose, copper, teal, graphite

    var id: String { rawValue }

    var name: String {
        switch self {
        case .green: "Green"
        case .blue: "Blue"
        case .indigo: "Indigo"
        case .violet: "Violet"
        case .rose: "Rose"
        case .copper: "Copper"
        case .teal: "Teal"
        case .graphite: "Graphite"
        }
    }

    /// (light text and tint, dark text and tint, solid fill behind white text)
    var hex: (light: UInt32, dark: UInt32, fill: UInt32) {
        switch self {
        case .green: (0x2F8F63, 0x6CC596, 0x2B7F57)
        case .blue: (0x2F6FC0, 0x76A9EE, 0x2E66B0)
        case .indigo: (0x5257C8, 0x9A9EF3, 0x4B50BA)
        case .violet: (0x7B4FC2, 0xB79AF0, 0x7049B3)
        case .rose: (0xC0406E, 0xF08CB4, 0xB13B65)
        case .copper: (0xA65F1E, 0xE8A85A, 0x9A581B)
        case .teal: (0x1F8783, 0x5CC6C0, 0x1C7A76)
        case .graphite: (0x4C5566, 0x8A95A8, 0x4C5566)
        }
    }

    /// For text, icons, links and toggles.
    var color: Color { Color(light: UIColor(hex: hex.light), dark: UIColor(hex: hex.dark)) }
    /// Solid backgrounds with white text on top, like buttons and the selected calendar day.
    var fill: Color { Color(light: UIColor(hex: hex.fill), dark: UIColor(hex: hex.fill)) }
    /// A faint wash, for soft backgrounds behind icons.
    var soft: Color {
        Color(light: UIColor(hex: hex.light).withAlphaComponent(0.12), dark: UIColor(hex: hex.dark).withAlphaComponent(0.16))
    }
}

extension EnvironmentValues {
    @Entry var accent: AccentChoice = .green
}

/// Curated colors users can pick for budgets and categories. Each was chosen to sit well
/// on both the light and dark backgrounds, so any combination still looks right.
enum Palette {
    struct Swatch {
        let name: String
        let light: UInt32
        let dark: UInt32
    }

    static let swatches: [Swatch] = [
        Swatch(name: "Sage", light: 0x3E9B6E, dark: 0x6CC596),
        Swatch(name: "Ocean", light: 0x3C78C8, dark: 0x6EA4EB),
        Swatch(name: "Lavender", light: 0x7E66D0, dark: 0xA594F0),
        Swatch(name: "Coral", light: 0xE0624F, dark: 0xF48A78),
        Swatch(name: "Amber", light: 0xD8961E, dark: 0xF2BC55),
        Swatch(name: "Teal", light: 0x23948F, dark: 0x58C4BE),
        Swatch(name: "Rose", light: 0xCF4F86, dark: 0xEE82AE),
        Swatch(name: "Sky", light: 0x3BA0D1, dark: 0x79C6EC),
        Swatch(name: "Olive", light: 0x7F9A2E, dark: 0xB2CC62),
        Swatch(name: "Terracotta", light: 0xB86A41, dark: 0xDE9670),
        Swatch(name: "Slate", light: 0x5F6E86, dark: 0x97A5BC),
        Swatch(name: "Plum", light: 0x9A4E95, dark: 0xC985C3),
    ]

    static func color(_ index: Int) -> Color {
        let swatch = swatches[((index % swatches.count) + swatches.count) % swatches.count]
        return Color(light: UIColor(hex: swatch.light), dark: UIColor(hex: swatch.dark))
    }

    static func name(_ index: Int) -> String {
        swatches[((index % swatches.count) + swatches.count) % swatches.count].name
    }
}

extension Budget {
    var color: Color { Palette.color(colorIndex) }
}

extension Category {
    var color: Color { Palette.color(colorIndex) }
}

extension Optional where Wrapped == Category {
    var color: Color { self?.color ?? Theme.other }
    var displayName: String { self?.name ?? "Other" }
    var iconName: String { self?.icon ?? "square.grid.2x2.fill" }
}

// MARK: - Card style

struct CardBackground: ViewModifier {
    var padding: CGFloat = 20

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                    .strokeBorder(Theme.hairline, lineWidth: 0.5)
            )
    }
}

extension View {
    func card(padding: CGFloat = 20) -> some View {
        modifier(CardBackground(padding: padding))
    }
}

/// Small rounded icon used for categories and activity rows.
struct IconBadge: View {
    let systemName: String
    let color: Color
    var size: CGFloat = 36

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: size * 0.42, weight: .semibold))
            .foregroundStyle(color)
            .frame(width: size, height: size)
            .background(color.opacity(0.16), in: Circle())
    }
}
