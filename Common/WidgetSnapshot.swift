import Foundation
import SwiftUI

// Compiled into the app, the widget extension and the Apple Watch app (which gets it from the iPhone). The app works out every number (with the same
// ledger the app uses) and saves this summary to the shared App Group after each change. The widgets only
// read it, and work out anything that depends on the time (days left, streak length) themselves.

nonisolated enum WidgetShared {
    static let appGroup = "group.com.example.YourBudget"
    static let snapshotKey = "widgetSnapshot"
    static let overviewID = "overview"

    static var defaults: UserDefaults? { UserDefaults(suiteName: appGroup) }

    static func load() -> WidgetSnapshot? {
        guard let data = defaults?.data(forKey: snapshotKey) else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    }

    /// Whole days from today until `date` (0 when it's today or past).
    static func daysUntil(_ date: Date, from now: Date = .now) -> Int {
        let cal = Calendar.current
        return max(0, cal.dateComponents([.day], from: cal.startOfDay(for: now), to: cal.startOfDay(for: date)).day ?? 0)
    }

    /// "Today", "Tomorrow" or "4 days".
    static func daysText(_ days: Int) -> String {
        switch days {
        case ...0: "Today"
        case 1: "Tomorrow"
        default: "\(days) days"
        }
    }

    static func color(_ light: UInt32, _ dark: UInt32) -> Color {
        #if os(watchOS)
        // The watch is always dark.
        return hex(dark)
        #else
        Color(UIColor { traits in
            let hex = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                           blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        })
        #endif
    }

    static func hex(_ hex: UInt32) -> Color {
        Color(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

nonisolated struct WidgetSnapshot: Codable {
    var updatedAt: Date
    /// The user's accent color: light, dark, and solid fill.
    var accent: [UInt32]
    var streaksOn: Bool
    /// The first day of the streak that's going (tomorrow, if something that counts was bought today).
    /// nil before anything has been logged.
    var streakCleanFrom: Date?
    var longestStreak: Int
    /// The soonest paycheck across all budgets.
    var paycheck: Paycheck?
    var overview: Card
    var budgets: [Card]
    var recent: [RecentEntry]
    /// True when there's more than one budget (so the overview is worth offering).
    var multipleBudgets: Bool

    struct Paycheck: Codable {
        var name: String
        var date: Date
    }

    /// One budget (or the overview), with its current period and the next one, so the widget can switch
    /// over on its own when a period ends.
    struct Card: Codable {
        var id: String
        var name: String
        var isFull: Bool
        var periods: [Period]
        /// Full budgets with a paycheck (and the overview, when there's any paycheck).
        var paycheckDate: Date?

        func period(at date: Date) -> Period? {
            periods.first { $0.start <= date && date < $0.end } ?? periods.last { $0.start <= date } ?? periods.first
        }
    }

    struct Period: Codable {
        var start: Date
        var end: Date
        /// "This month", "This period", "This week".
        var title: String
        var available: Double
        var spent: Double
        var remaining: Double
        var isOver: Bool
        var leftText: String
        var spentText: String
        var totalText: String
        var segments: [Segment]
        /// "$85 less than last month", or nil when there's nothing to compare with.
        var comparison: String?
        var spentMore: Bool
    }

    struct Segment: Codable {
        var light: UInt32
        var dark: UInt32
        var value: Double
    }

    struct RecentEntry: Codable, Identifiable {
        var id: String
        var title: String
        var detail: String
        var amountText: String
        /// "in", "out" or "between".
        var flow: String
        var date: Date
        var icon: String
        var light: UInt32
        var dark: UInt32
    }

    func card(_ id: String?) -> Card {
        guard let id, id != WidgetShared.overviewID, let card = budgets.first(where: { $0.id == id }) else {
            return budgets.count == 1 && !multipleBudgets ? budgets[0] : overview
        }
        return card
    }

    /// Days in a row without spending that counts, on a given day.
    func streak(on date: Date) -> Int {
        guard let start = streakCleanFrom else { return 0 }
        let cal = Calendar.current
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: start), to: cal.startOfDay(for: date)).day ?? -1
        return max(0, days + 1)
    }
}
