import Foundation

// Compiled into the iPhone app and both Apple Watch targets. The iPhone works out every number and sends it to
// the watch; the watch never has its own copy of the database. Purchases logged on the watch are sent back as
// `Log`s, and the iPhone adds them with the same rules as everywhere else in the app.

nonisolated enum WatchPayload {
    static let contextKey = "context"
    static let logKey = "log"
    static let undoKey = "undo"

    /// Everything the watch shows, sent by the iPhone after every change.
    struct Context: Codable {
        var snapshot: WidgetSnapshot
        var currencySymbol: String
        /// The sales tax rate, or 0 when sales tax is turned off.
        var taxRate: Double
        /// Most-used first.
        var categories: [SpendingCategory]
        /// Purchases from the watch that the iPhone has already handled (most recent last).
        var receivedLogIDs: [UUID]
    }

    struct SpendingCategory: Codable, Identifiable, Hashable {
        var id: UUID
        var name: String
        var icon: String
        var light: UInt32
        var dark: UInt32
        /// Most-used first.
        var items: [SpendingItem]
    }

    struct SpendingItem: Codable, Identifiable, Hashable {
        var id: UUID
        var name: String
    }

    /// A purchase logged on the watch. `id` becomes the entry's id, so sending it twice can't log it twice.
    struct Log: Codable, Identifiable, Hashable {
        var id: UUID
        var date: Date
        /// What was typed, before any tax.
        var amount: Double
        var addTax: Bool
        /// The tax rate shown on the watch when it was logged (the iPhone uses its own current rate).
        var taxRate: Double
        var categoryID: UUID?
        var itemID: UUID?
        /// nil means the first budget.
        var budgetID: UUID?
        /// For showing it on the watch while it waits for the iPhone.
        var label: String
        var icon: String
        var dark: UInt32

        /// What counts toward the budget: the amount plus tax when tax is added.
        var total: Double { addTax && taxRate > 0 ? WatchMoney.cents(amount * (1 + taxRate / 100)) : amount }
    }

    static func encode<T: Encodable>(_ value: T) -> Data? { try? JSONEncoder().encode(value) }

    static func decode<T: Decodable>(_ type: T.Type, from value: Any?) -> T? {
        guard let data = value as? Data else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
}

/// What the watch face complications show. Saved by the watch app to its App Group, read by the complications.
nonisolated struct WatchFace: Codable, Equatable {
    static let key = "watchFace"

    var name: String
    var periods: [Period]
    var streaksOn: Bool
    var streakCleanFrom: Date?
    var longestStreak: Int
    var accent: UInt32

    struct Period: Codable, Equatable {
        var start: Date
        var end: Date
        var available: Double
        var remaining: Double
    }

    func period(at date: Date) -> Period? {
        periods.first { $0.start <= date && date < $0.end } ?? periods.last { $0.start <= date } ?? periods.first
    }

    /// Share of the budget that's left (0 when over or there's no budget), for the percentage complication.
    func fractionLeft(at date: Date) -> Double? {
        guard let period = period(at: date) else { return nil }
        guard period.available > 0 else { return 0 }
        return min(1, max(0, period.remaining / period.available))
    }

    func isOver(at date: Date) -> Bool { (period(at: date)?.remaining ?? 0) < -0.004 }

    func streak(on date: Date) -> Int {
        guard streaksOn, let start = streakCleanFrom else { return 0 }
        let cal = Calendar.current
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: start), to: cal.startOfDay(for: date)).day ?? -1
        return max(0, days + 1)
    }

    static func load() -> WatchFace? {
        guard let data = WidgetShared.defaults?.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(WatchFace.self, from: data)
    }
}

/// The same money formatting and rounding as the iPhone app (`Money`), for the watch.
nonisolated enum WatchMoney {
    static func cents(_ value: Double) -> Double {
        let hundredths = value * 100
        let cleaned = abs(hundredths) < 1e9 ? (hundredths * 1_000_000).rounded() / 1_000_000 : hundredths
        return cleaned.rounded(.toNearestOrAwayFromZero) / 100
    }

    static func format(_ value: Double, symbol: String, cents: Bool = true) -> String {
        let number = abs(value).formatted(.number.precision(.fractionLength(cents ? 2 : 0)).grouping(.automatic))
        let sign = value < -0.004 ? "−" : ""
        return "\(sign)\(symbol)\(number)"
    }

    /// Whole amounts drop the cents ("$500"), others keep them ("$12.50").
    static func compact(_ value: Double, symbol: String) -> String {
        format(value, symbol: symbol, cents: abs(value.rounded() - value) >= 0.005)
    }

    static func rateText(_ rate: Double) -> String {
        "\(rate.formatted(.number.precision(.fractionLength(0...3))))%"
    }
}
