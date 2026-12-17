import SwiftData
import SwiftUI
import WidgetKit

/// Keeps the Home Screen and Lock Screen widgets up to date. After every change, the app saves a summary of
/// the numbers to the shared App Group (the widgets can't open the database themselves), and asks iOS to
/// redraw the widgets only when something they show has actually changed.
@MainActor
enum WidgetSync {
    /// Set when the app comes to the front: the next update redraws the widgets even if nothing changed. iOS can
    /// skip redraw requests made while the app is in the background, so this makes sure they catch up.
    static var redrawNextUpdate = false

    /// Returns the summary, which the Apple Watch gets too.
    @discardableResult
    static func update(_ context: ModelContext, now: Date = .now) -> WidgetSnapshot {
        let snapshot = make(Store.ledger(context, now: now), now: now)
        guard let defaults = WidgetShared.defaults, let data = try? JSONEncoder().encode(snapshot) else { return snapshot }
        // updatedAt changes every time, so compare without it.
        var stale = snapshot
        stale.updatedAt = .distantPast
        let comparable = try? JSONEncoder().encode(stale)
        let forced = redrawNextUpdate
        redrawNextUpdate = false
        if !forced, let comparable, defaults.data(forKey: "widgetSnapshotComparable") == comparable { return snapshot }
        defaults.set(data, forKey: WidgetShared.snapshotKey)
        defaults.set(comparable, forKey: "widgetSnapshotComparable")
        WidgetCenter.shared.reloadAllTimelines()
        return snapshot
    }

    static func make(_ ledger: Ledger, now: Date) -> WidgetSnapshot {
        let defaults = UserDefaults.standard
        let accent = AccentChoice(rawValue: defaults.string(forKey: SettingsKey.accentColor) ?? "") ?? .green
        let streaksOn = defaults.bool(forKey: SettingsKey.featureStreaks)
        let cal = Calendar.current
        var cleanFrom: Date?
        var longest = 0
        if streaksOn {
            let summary = ledger.streakSummary(rules: StreakRules.load())
            // Bought something that counts today: the next streak starts tomorrow.
            cleanFrom = summary.currentStart ?? cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: now))
            longest = summary.longest?.length ?? 0
        }
        let paycheck = ledger.nextPaycheck().map { WidgetSnapshot.Paycheck(name: $0.item.name, date: $0.date) }

        let window = OverviewWindow(rawValue: defaults.string(forKey: SettingsKey.overviewWindow) ?? "") ?? .month
        let overview = WidgetSnapshot.Card(
            id: WidgetShared.overviewID, name: "Overview", isFull: false,
            periods: overviewPeriods(ledger, window: window, now: now),
            paycheckDate: paycheck?.date
        )
        let budgets = ledger.budgets.map { budget in
            WidgetSnapshot.Card(
                id: budget.id.uuidString, name: budget.name, isFull: budget.isFull,
                periods: budgetPeriods(ledger, budget: budget, now: now),
                paycheckDate: budget.isFull ? ledger.nextPaycheck(in: budget)?.date : nil
            )
        }
        let multiple = ledger.budgets.count > 1 || defaults.bool(forKey: SettingsKey.featureMultipleBudgets)
        return WidgetSnapshot(
            updatedAt: now, accent: [accent.hex.light, accent.hex.dark, accent.hex.fill],
            streaksOn: streaksOn, streakCleanFrom: cleanFrom, longestStreak: longest, paycheck: paycheck,
            overview: overview, budgets: budgets, recent: recent(ledger, multiple: multiple), multipleBudgets: multiple
        )
    }

    // MARK: - Periods

    /// This window and the next, so the widget switches over by itself when the window ends.
    private static func overviewPeriods(_ ledger: Ledger, window: OverviewWindow, now: Date) -> [WidgetSnapshot.Period] {
        let current = window.interval(containing: now)
        let previous = window.interval(containing: current.start.addingTimeInterval(-1))
        let next = window.interval(containing: current.end)
        let unit = window == .week ? "last week" : (window == .year ? "last year" : "last month")
        return [current, next].map { interval in
            let overview = ledger.overview(interval)
            let before = interval == current ? ledger.overview(previous).spent : nil
            return period(interval, title: window.label, available: overview.totalBudget, spent: overview.spent,
                          categories: overview.categories, before: before, unit: unit)
        }
    }

    private static func budgetPeriods(_ ledger: Ledger, budget: Budget, now: Date) -> [WidgetSnapshot.Period] {
        let current = ledger.currentPeriod(of: budget)
        let previous = ledger.previousPeriod(of: budget, before: current)
        let next = budget.periodRule.interval(containing: current.end)
        let hadPrevious = !ledger.rows(for: budget, in: previous).isEmpty
        return [current, next].map { interval in
            let snapshot = ledger.snapshot(for: budget, period: interval)
            let before = interval == current && hadPrevious ? ledger.snapshot(for: budget, period: previous).spent : nil
            return period(interval, title: "This period", available: snapshot.available, spent: snapshot.spent,
                          categories: snapshot.categories, before: before, unit: "last period")
        }
    }

    private static func period(_ interval: DateInterval, title: String, available: Double, spent: Double,
                               categories: [CategorySpend], before: Double?, unit: String) -> WidgetSnapshot.Period {
        let remaining = available - spent
        var comparison: String?
        var more = false
        if let before {
            let change = spent - before
            more = change > 0.5
            if abs(change) <= 0.5 {
                comparison = "About the same as \(unit)"
            } else {
                comparison = "\(Money.format(abs(change))) \(change > 0 ? "more" : "less") than \(unit)"
            }
        }
        return WidgetSnapshot.Period(
            start: interval.start, end: interval.end, title: title, available: available, spent: spent,
            remaining: remaining, isOver: spent > available + 0.004,
            leftText: Money.format(abs(remaining)), spentText: Money.format(spent), totalText: Money.format(available),
            segments: categories.map { WidgetSnapshot.Segment(light: $0.hex.light, dark: $0.hex.dark, value: $0.amount) },
            comparison: comparison, spentMore: more
        )
    }

    // MARK: - Recent activity

    private static func recent(_ ledger: Ledger, multiple: Bool) -> [WidgetSnapshot.RecentEntry] {
        ledger.entriesNewestFirst.filter { $0.date <= ledger.now }.prefix(10).map { entry in
            let flow = entry.flow(in: nil)
            let hex = entry.hex
            let title = entry.isTransfer && entry.note.trimmingCharacters(in: .whitespaces).isEmpty
                ? entry.transferTitle(in: nil) : entry.displayTitle
            var detail = [String]()
            if multiple && !entry.isTransfer, let budget = entry.budget { detail.append(budget.name) }
            if !entry.isIncome && !entry.isTransfer && !entry.isWishlistSavings { detail.append(entry.activeCategory.displayName) }
            return WidgetSnapshot.RecentEntry(
                id: entry.id.uuidString, title: title, detail: detail.joined(separator: " · "),
                amountText: (flow == .outgoing ? "−" : (flow == .incoming ? "+" : "")) + Money.format(entry.amount),
                flow: flow == .incoming ? "in" : (flow == .outgoing ? "out" : "between"),
                date: entry.date, icon: entry.iconName, light: hex.light, dark: hex.dark
            )
        }
    }
}

// Colors as hex, for the widgets (which draw from the summary, not from the app's models).
extension CategorySpend {
    var hex: (light: UInt32, dark: UInt32) {
        if isSavings { return (0xA8873A, 0xE2C072) }
        return category.map { Palette.hex($0.colorIndex) } ?? (0x9C9A94, 0x7A7A7A)
    }
}

extension Entry {
    var hex: (light: UInt32, dark: UInt32) {
        if isWishlistSavings { return (0xA8873A, 0xE2C072) }
        if isIncome { return (0x2F8F63, 0x6CC596) }
        if isTransfer { return (0x4A6FA5, 0x8FB0E0) }
        return activeCategory.map { Palette.hex($0.colorIndex) } ?? (0x9C9A94, 0x7A7A7A)
    }
}

extension Palette {
    static func hex(_ index: Int) -> (light: UInt32, dark: UInt32) {
        let swatch = swatches[((index % swatches.count) + swatches.count) % swatches.count]
        return (swatch.light, swatch.dark)
    }
}
