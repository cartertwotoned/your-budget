#if DEBUG
import Foundation

/// Screenshot testing: launch the watch app with `-watchDemo` for sample numbers, and `-watchScreen recent`
/// (or keypad, spentOn, items, logged) to open a screen.
enum WatchDebug {
    static var isDemo: Bool { ProcessInfo.processInfo.arguments.contains("-watchDemo") }
    static var screen: String? { UserDefaults.standard.string(forKey: "watchScreen") }

    static var demoContext: WatchPayload.Context {
        let cal = Calendar.current
        let now = Date.now
        let start = cal.date(from: cal.dateComponents([.year, .month], from: now)) ?? now
        let end = cal.date(byAdding: .month, value: 1, to: start) ?? now
        let after = cal.date(byAdding: .month, value: 1, to: end) ?? now
        func period(_ s: Date, _ e: Date, _ available: Double, _ spent: Double) -> WidgetSnapshot.Period {
            WidgetSnapshot.Period(start: s, end: e, title: "This month", available: available, spent: spent,
                                  remaining: available - spent, isOver: spent > available, leftText: "", spentText: "",
                                  totalText: "", segments: [], comparison: nil, spentMore: false)
        }
        let everyday = WidgetSnapshot.Card(id: "8C5C1E7E-0000-4000-8000-000000000001", name: "Everyday", isFull: false,
                                           periods: [period(start, end, 1200, 683.42), period(end, after, 1200, 0)])
        let fun = WidgetSnapshot.Card(id: "8C5C1E7E-0000-4000-8000-000000000002", name: "Fun money", isFull: false,
                                      periods: [period(start, end, 200, 154), period(end, after, 200, 0)])
        let overview = WidgetSnapshot.Card(id: WidgetShared.overviewID, name: "Overview", isFull: false,
                                           periods: [period(start, end, 1400, 837.42), period(end, after, 1400, 0)])
        func recent(_ id: Int, _ title: String, _ detail: String, _ amount: String, _ flow: String, _ icon: String,
                    _ dark: UInt32, daysAgo: Int) -> WidgetSnapshot.RecentEntry {
            WidgetSnapshot.RecentEntry(id: "\(id)", title: title, detail: detail, amountText: amount, flow: flow,
                                       date: cal.date(byAdding: .day, value: -daysAgo, to: now) ?? now, icon: icon,
                                       light: dark, dark: dark)
        }
        let snapshot = WidgetSnapshot(
            updatedAt: now, accent: [0x2F8F63, 0x6CC596, 0x2B7F57], streaksOn: true,
            streakCleanFrom: cal.date(byAdding: .day, value: -3, to: cal.startOfDay(for: now)), longestStreak: 9,
            paycheck: nil, overview: overview, budgets: [everyday, fun],
            recent: [
                recent(1, "Groceries", "Everyday · Food", "−$86.20", "out", "cart.fill", 0x6CC596, daysAgo: 4),
                recent(2, "Paycheck", "Everyday", "+$1,850.00", "in", "arrow.down.circle.fill", 0x6CC596, daysAgo: 5),
                recent(3, "Fast food", "Fun money · Food", "−$14.75", "out", "fork.knife", 0xE8A85A, daysAgo: 6),
                recent(4, "Gas", "Everyday · Transport", "−$52.10", "out", "car.fill", 0x76A9EE, daysAgo: 7),
            ],
            multipleBudgets: true
        )
        func id(_ n: Int) -> UUID { UUID(uuidString: "8C5C1E7E-1000-4000-8000-00000000000\(n)") ?? UUID() }
        return WatchPayload.Context(
            snapshot: snapshot, currencySymbol: "$", taxRate: 13,
            categories: [
                .init(id: id(1), name: "Food", icon: "fork.knife", light: 0xA65F1E, dark: 0xE8A85A,
                      items: [.init(id: id(2), name: "Fast food"), .init(id: id(3), name: "Groceries"), .init(id: id(4), name: "Coffee")]),
                .init(id: id(5), name: "Transport", icon: "car.fill", light: 0x2F6FC0, dark: 0x76A9EE, items: []),
                .init(id: id(6), name: "Shopping", icon: "bag.fill", light: 0xC0406E, dark: 0xF08CB4, items: []),
                .init(id: id(7), name: "Fun", icon: "sparkles", light: 0x7B4FC2, dark: 0xB79AF0, items: []),
            ],
            receivedLogIDs: []
        )
    }

    static var demoPending: [WatchPayload.Log] {
        screen == "recent"
            ? [WatchPayload.Log(id: UUID(), date: .now, amount: 6.25, addTax: false, taxRate: 13, categoryID: nil, itemID: nil,
                                budgetID: nil, label: "Coffee", icon: "fork.knife", dark: 0xE8A85A)]
            : []
    }
}
#endif
