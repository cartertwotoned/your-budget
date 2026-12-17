import SwiftUI

/// Keys for values kept in UserDefaults through @AppStorage.
enum SettingsKey {
    static let hasOnboarded = "hasOnboarded"
    static let currencySymbol = "currencySymbol"
    static let currencyName = "currencyName"
    static let messageTemplate = "messageTemplate"
    static let overviewWindow = "overviewWindow"
    static let notificationsOn = "notificationsOn"
    static let featureBills = "featureBills"
    static let featureCategoryBudgets = "featureCategoryBudgets"
    static let featureMultipleBudgets = "featureMultipleBudgets"
    static let featurePeople = "featurePeople"
    static let featureTax = "featureTax"
    static let featureOwed = "featureOwed"
    static let featureWishlist = "featureWishlist"
    static let featureTrips = "featureTrips"
    static let featureStreaks = "featureStreaks"
    /// JSON arrays of what doesn't break a no-spend streak.
    static let streakExcludedCategories = "streakExcludedCategories"
    static let streakExcludedItems = "streakExcludedItems"
    static let streakExcludedBudgets = "streakExcludedBudgets"
    static let accentColor = "accentColor"
    /// Minutes after midnight for due-date reminders. 540 = 9:00 AM.
    static let reminderMinutes = "reminderMinutes"
    static let taxRate = "taxRate"
    /// iCloud sync for this device (on unless turned off). Not in backups: it's about this device, not the data.
    static let iCloudSync = "iCloudSync"
    static let featureSpendingAlerts = "featureSpendingAlerts"
    /// The adjustable spending alert line, in percent (50% and 100% are always included).
    static let spendingAlertPercent = "spendingAlertPercent"
    /// Which alerts have already been sent this period (not backed up; it's just a record).
    static let spendingAlertsSent = "spendingAlertsSent"
}

/// What doesn't break a no-spend streak: whole categories, single items ("category UUID|item name"),
/// and whole budgets. Stored in UserDefaults as JSON arrays.
struct StreakRules: Hashable {
    var excludedCategories: Set<UUID> = []
    var excludedItems: Set<String> = []
    var excludedBudgets: Set<UUID> = []

    static func itemKey(categoryID: UUID, item: String) -> String { "\(categoryID.uuidString)|\(item)" }

    static func load(_ defaults: UserDefaults = .standard) -> StreakRules {
        func strings(_ key: String) -> [String] {
            guard let data = defaults.string(forKey: key)?.data(using: .utf8),
                  let list = try? JSONDecoder().decode([String].self, from: data) else { return [] }
            return list
        }
        return StreakRules(
            excludedCategories: Set(strings(SettingsKey.streakExcludedCategories).compactMap(UUID.init(uuidString:))),
            excludedItems: Set(strings(SettingsKey.streakExcludedItems)),
            excludedBudgets: Set(strings(SettingsKey.streakExcludedBudgets).compactMap(UUID.init(uuidString:)))
        )
    }

    func save(_ defaults: UserDefaults = .standard) {
        func write(_ list: [String], _ key: String) {
            defaults.set(String(data: (try? JSONEncoder().encode(list.sorted())) ?? Data(), encoding: .utf8), forKey: key)
        }
        write(excludedCategories.map(\.uuidString), SettingsKey.streakExcludedCategories)
        write(Array(excludedItems), SettingsKey.streakExcludedItems)
        write(excludedBudgets.map(\.uuidString), SettingsKey.streakExcludedBudgets)
    }
}

/// Sales tax math. One rate for the whole app, set in Settings.
enum Tax {
    static var rate: Double { UserDefaults.standard.double(forKey: SettingsKey.taxRate) }

    /// The total after adding `rate` percent, rounded to the cent (half a cent rounds up, like a receipt).
    static func total(_ preTax: Double, rate: Double) -> Double {
        Money.cents(preTax * (1 + rate / 100))
    }

    static func rateText(_ rate: Double) -> String {
        "\(rate.formatted(.number.precision(.fractionLength(0...3))))%"
    }
}

struct CurrencyOption: Identifiable, Hashable {
    let name: String
    let symbol: String
    var id: String { name + symbol }

    /// Generic names on purpose: "Dollar" works for anyone who uses $.
    static let all: [CurrencyOption] = [
        CurrencyOption(name: "Dollar", symbol: "$"),
        CurrencyOption(name: "Euro", symbol: "€"),
        CurrencyOption(name: "Pound", symbol: "£"),
        CurrencyOption(name: "Yen / Yuan", symbol: "¥"),
        CurrencyOption(name: "Rupee", symbol: "₹"),
        CurrencyOption(name: "Won", symbol: "₩"),
        CurrencyOption(name: "Peso", symbol: "₱"),
        CurrencyOption(name: "Real", symbol: "R$"),
        CurrencyOption(name: "Rand", symbol: "R"),
        CurrencyOption(name: "Franc", symbol: "Fr"),
        CurrencyOption(name: "Krona / Krone", symbol: "kr"),
        CurrencyOption(name: "Złoty", symbol: "zł"),
        CurrencyOption(name: "Lira", symbol: "₺"),
        CurrencyOption(name: "Shekel", symbol: "₪"),
        CurrencyOption(name: "Dirham", symbol: "د.إ"),
        CurrencyOption(name: "Naira", symbol: "₦"),
        CurrencyOption(name: "Dong", symbol: "₫"),
        CurrencyOption(name: "Baht", symbol: "฿"),
    ]

    /// Picks a starting symbol from the phone's region, falling back to the dollar.
    static var regionDefault: CurrencyOption {
        let symbol = Locale.current.currencySymbol ?? "$"
        if let exact = all.first(where: { $0.symbol == symbol }) { return exact }
        if symbol.hasSuffix("$") { return all[0] }
        return all[0]
    }
}

enum OverviewWindow: String, CaseIterable, Identifiable {
    case week, month, year
    var id: String { rawValue }

    var label: String {
        switch self {
        case .week: "This week"
        case .month: "This month"
        case .year: "This year"
        }
    }

    /// Calendar-aligned window: weeks start on Sunday, months on the 1st, years on January 1st.
    func interval(containing date: Date = .now) -> DateInterval {
        var cal = Calendar.current
        cal.firstWeekday = 1
        switch self {
        case .week: return cal.dateInterval(of: .weekOfYear, for: date)!
        case .month: return cal.dateInterval(of: .month, for: date)!
        case .year: return cal.dateInterval(of: .year, for: date)!
        }
    }
}

enum MessageTemplate {
    static let defaultText = "Hey {name}! Just a friendly reminder about the {amount} for {reason} on {date}. Thanks!"

    static let placeholders: [(token: String, meaning: String)] = [
        ("{name}", "The person's first name"),
        ("{amount}", "How much they owe, like $500.00"),
        ("{reason}", "What it's for, like \"Rent\""),
        ("{date}", "The day it's due, like Oct 8"),
    ]

    static func fill(_ template: String, name: String, amount: String, reason: String, date: Date) -> String {
        template
            .replacingOccurrences(of: "{name}", with: name)
            .replacingOccurrences(of: "{amount}", with: amount)
            .replacingOccurrences(of: "{reason}", with: reason)
            .replacingOccurrences(of: "{date}", with: date.formatted(.dateTime.month(.abbreviated).day()))
    }
}

// MARK: - Money formatting

enum Money {
    /// Rounds to the nearest cent, with exact halves rounding away from zero. Doubles can't hold most cent amounts
    /// exactly (1.075 is stored as 1.07499999…), so tiny binary errors are cleared first; otherwise a half cent
    /// could round the wrong way.
    static func cents(_ value: Double) -> Double {
        let hundredths = value * 100
        // Huge amounts have no room for the extra digits (and no half cents worth worrying about).
        let cleaned = abs(hundredths) < 1e9 ? (hundredths * 1_000_000).rounded() / 1_000_000 : hundredths
        return cleaned.rounded(.toNearestOrAwayFromZero) / 100
    }

    static var symbol: String {
        UserDefaults.standard.string(forKey: SettingsKey.currencySymbol) ?? CurrencyOption.regionDefault.symbol
    }

    static func format(_ value: Double, symbol: String = Money.symbol, cents: Bool = true, signed: Bool = false) -> String {
        let number = abs(value).formatted(.number.precision(.fractionLength(cents ? 2 : 0)).grouping(.automatic))
        let sign = value < -0.004 ? "−" : (signed && value > 0.004 ? "+" : "")
        return "\(sign)\(symbol)\(number)"
    }

    /// Whole amounts drop the cents ("$500"), others keep them ("$12.50").
    static func compact(_ value: Double, symbol: String = Money.symbol) -> String {
        let isWhole = abs(value.rounded() - value) < 0.005
        return format(value, symbol: symbol, cents: !isWhole)
    }
}

/// Text that formats money and updates when the currency symbol changes.
struct MoneyText: View {
    let value: Double
    var signed = false
    var compact = false
    @AppStorage(SettingsKey.currencySymbol) private var symbol = CurrencyOption.regionDefault.symbol

    init(_ value: Double, signed: Bool = false, compact: Bool = false) {
        self.value = value
        self.signed = signed
        self.compact = compact
    }

    var body: some View {
        Text(compact ? Money.compact(value, symbol: symbol) : Money.format(value, symbol: symbol, signed: signed))
    }
}
