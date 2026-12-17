import SwiftUI

/// A toggle with a plain-English explanation underneath it.
struct ExplainedToggle: View {
    let title: String
    let explanation: String
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                Text(explanation)
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 2)
    }
}

/// Footnote-style help text used under fields.
struct Explanation: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(Theme.secondaryText)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Text field for money. Keeps the typed text and converts it to a number.
struct AmountField: View {
    let placeholder: String
    @Binding var value: Double?
    var large = false
    var autoFocus = false
    @AppStorage(SettingsKey.currencySymbol) private var symbol = CurrencyOption.regionDefault.symbol
    @State private var text = ""
    @FocusState private var focused: Bool

    init(_ placeholder: String = "0.00", value: Binding<Double?>, large: Bool = false, autoFocus: Bool = false) {
        self.placeholder = placeholder
        self._value = value
        self.large = large
        self.autoFocus = autoFocus
    }

    var body: some View {
        HStack(spacing: 4) {
            Text(symbol)
                .foregroundStyle(text.isEmpty ? Theme.secondaryText : .primary)
            TextField(placeholder, text: $text)
                .keyboardType(.decimalPad)
                .focused($focused)
                .onChange(of: text) { _, newValue in
                    let cleaned = Self.clean(newValue)
                    if cleaned != newValue { text = cleaned }
                    value = Self.parse(cleaned)
                }
        }
        .modifier(LargeAmountFont(enabled: large))
        .onAppear {
            if let value, text.isEmpty { text = Self.editableText(value) }
            if autoFocus {
                Task {
                    try? await Task.sleep(for: .milliseconds(350))
                    focused = true
                }
            }
        }
    }

    static var decimalSeparator: String { Locale.current.decimalSeparator ?? "." }

    /// Allows digits and one decimal separator with up to two decimals.
    static func clean(_ input: String) -> String {
        let separator = decimalSeparator
        var result = ""
        var seenSeparator = false
        var decimals = 0
        for char in input {
            if char.isNumber {
                if seenSeparator {
                    if decimals >= 2 { continue }
                    decimals += 1
                }
                result.append(char)
            } else if (String(char) == separator || char == "." || char == ",") && !seenSeparator {
                seenSeparator = true
                result.append(contentsOf: separator)
            }
        }
        return result
    }

    static func parse(_ text: String) -> Double? {
        let normalized = text.replacingOccurrences(of: decimalSeparator, with: ".")
        return Double(normalized)
    }

    static func editableText(_ value: Double) -> String {
        let isWhole = abs(value.rounded() - value) < 0.005
        let raw = isWhole ? String(Int(value.rounded())) : String(format: "%.2f", value)
        return raw.replacingOccurrences(of: ".", with: decimalSeparator)
    }
}

/// Applies the big number font only to large amount fields, so smaller ones inherit the font around them.
private struct LargeAmountFont: ViewModifier {
    let enabled: Bool

    func body(content: Content) -> some View {
        if enabled {
            content.font(Theme.number(44))
        } else {
            content
        }
    }
}

/// Grid of the app's curated colors.
struct PalettePicker: View {
    @Binding var selection: Int

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 6), spacing: 12) {
            ForEach(Palette.swatches.indices, id: \.self) { index in
                Button {
                    selection = index
                } label: {
                    Circle()
                        .fill(Palette.color(index))
                        .frame(width: 36, height: 36)
                        .overlay {
                            if selection == index {
                                Circle().strokeBorder(.white, lineWidth: 3)
                                    .padding(3)
                                Image(systemName: "checkmark")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(.white)
                            }
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Palette.name(index))
                .accessibilityAddTraits(selection == index ? .isSelected : [])
            }
        }
        .padding(.vertical, 6)
    }
}

/// Grid of symbols to pick from for categories.
struct IconPicker: View {
    @Binding var selection: String
    let color: Color

    static let icons = [
        "house.fill", "car.fill", "fork.knife", "cart.fill", "bag.fill", "repeat", "heart.fill", "sparkles",
        "person.fill", "bolt.fill", "wifi", "phone.fill", "tram.fill", "fuelpump.fill", "parkingsign",
        "cup.and.saucer.fill", "gift.fill", "tshirt.fill", "desktopcomputer", "gamecontroller.fill",
        "airplane", "pawprint.fill", "graduationcap.fill", "cross.case.fill", "dumbbell.fill", "film.fill",
        "music.note", "book.fill", "wrench.and.screwdriver.fill", "briefcase.fill", "building.2.fill",
        "leaf.fill", "drop.fill", "creditcard.fill", "banknote.fill", "scissors", "figure.2.and.child.holdinghands",
        "stethoscope", "tag.fill", "star.fill",
    ]

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 6), spacing: 10) {
            ForEach(Self.icons, id: \.self) { icon in
                Button {
                    selection = icon
                } label: {
                    Image(systemName: icon)
                        .font(.system(size: 16, weight: .semibold))
                        .frame(width: 40, height: 40)
                        .foregroundStyle(selection == icon ? .white : color)
                        .background(selection == icon ? color : color.opacity(0.14), in: Circle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 6)
    }
}

/// Chip used for picking categories and items.
struct Chip: View {
    let title: String
    var icon: String? = nil
    let color: Color
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let icon {
                    Image(systemName: icon).font(.caption.weight(.semibold))
                }
                Text(title).font(.subheadline.weight(.medium))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .foregroundStyle(selected ? .white : .primary)
            .background(selected ? color : Theme.cardRaised, in: Capsule())
            .overlay(Capsule().strokeBorder(selected ? .clear : Theme.hairline, lineWidth: 0.5))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Lays out chips in rows that wrap.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, maxX: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x + size.width > width && x > 0 {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            maxX = max(maxX, x - spacing)
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: min(maxX, width), height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x + size.width > bounds.maxX && x > bounds.minX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

/// The app logo: the LogoMark artwork on a rounded square in the accent color.
struct AppLogo: View {
    @Environment(\.accent) private var accent
    var size: CGFloat = 32

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
            .fill(LinearGradient(colors: [accent.color, accent.color.opacity(0.7)], startPoint: .topLeading, endPoint: .bottomTrailing))
            .frame(width: size, height: size)
            .overlay(
                // The app's mark (Assets → LogoMark), drawn on the accent color.
                Image("LogoMark")
                    .resizable()
                    .scaledToFit()
                    .padding(size * 0.1)
            )
            .accessibilityHidden(true)
    }
}

/// Section title used on scrolling screens.
struct SectionTitle: View {
    let title: String
    var trailing: String? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(Theme.display(22))
            Spacer()
            if let trailing {
                Text(trailing).font(.subheadline).foregroundStyle(Theme.secondaryText)
            }
        }
    }
}

/// A row in the activity list. `budget` is the budget being looked at, if any, so a transfer can show
/// whether money came in or went out.
struct EntryRow: View {
    let entry: Entry
    var showBudget = false
    var budget: Budget? = nil

    var body: some View {
        HStack(spacing: 12) {
            IconBadge(systemName: entry.iconName, color: entry.tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.body.weight(.medium))
                    .lineLimit(1)
                Text(subtitle)
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryText)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            FlowAmount(amount: entry.amount, flow: entry.flow(in: budget), tint: entry.tint)
                .font(Theme.number(16, weight: .medium))
        }
        .contentShape(Rectangle())
    }

    private var title: String {
        guard entry.isTransfer, entry.note.trimmingCharacters(in: .whitespaces).isEmpty else { return entry.displayTitle }
        return entry.transferTitle(in: budget)
    }

    private var subtitle: String {
        var parts: [String] = []
        if entry.isTransfer {
            // The note is the title, so say where the money went here.
            parts.append(entry.note.trimmingCharacters(in: .whitespaces).isEmpty ? "Transfer" : entry.transferTitle(in: budget))
        } else if showBudget, let budget = entry.budget {
            parts.append(budget.name)
        }
        if entry.isEstimate { parts.append("Estimate") }
        if !entry.isTransfer && !entry.countsTowardSpending { parts.append("Tracked only") }
        if entry.hasTax { parts.append("incl. \(Money.format(entry.taxAmount)) tax") }
        if entry.savingsUsed > 0.004 { parts.append("\(Money.format(entry.savingsUsed)) from savings") }
        parts.append(entry.date.formatted(.dateTime.month(.abbreviated).day().hour().minute()))
        return parts.joined(separator: " · ")
    }
}

extension Date {
    var shortDay: String { formatted(.dateTime.month(.abbreviated).day()) }
}

extension DateInterval {
    /// "Oct 1 – Oct 31"
    var label: String {
        let last = end.addingTimeInterval(-1)
        if Calendar.current.isDate(start, inSameDayAs: last) { return start.shortDay }
        let sameYear = Calendar.current.isDate(start, equalTo: last, toGranularity: .year)
        let style: Date.FormatStyle = sameYear ? .dateTime.month(.abbreviated).day() : .dateTime.month(.abbreviated).day().year()
        return "\(start.formatted(style)) – \(last.formatted(style))"
    }

    /// "Period ends in 5 days" style text.
    func resetText(now: Date = .now) -> String {
        let days = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: now), to: end).day ?? 0
        switch days {
        case ...0: return "Period ends today"
        case 1: return "Period ends tomorrow"
        default: return "Period ends in \(days) days"
        }
    }
}

extension View {
    /// Screenshot testing: launch with `-debugBottom 1` to open scroll views at the bottom.
    @ViewBuilder
    func debugScrollAnchor() -> some View {
        #if DEBUG
        if UserDefaults.standard.string(forKey: "debugBottom") != nil {
            defaultScrollAnchor(.bottom)
        } else {
            self
        }
        #else
        self
        #endif
    }
}
