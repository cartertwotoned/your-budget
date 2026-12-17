import Foundation
import SwiftData

// Daily pace, spending alerts, yearly recaps and spreadsheet exports. All of it is worked out from the
// same numbers as the rest of the app (the ledger), so it always agrees with what's on screen.

// MARK: - Daily pace

/// "About $42 a day for the next 12 days": what's left (after bills still to come), spread over the days left.
struct DailyPace: Equatable {
    /// Per day. Zero or less means nothing is left.
    let perDay: Double
    /// Days left, today included.
    let days: Int
    /// True when bills still to come were taken off first.
    let afterBills: Bool

    var hasMoney: Bool { perDay > 0.004 }

    var text: String {
        let span = days == 1 ? "today" : "the next \(days) days"
        guard hasMoney else { return "Nothing left to spend for \(span)" + (afterBills ? " after upcoming bills." : ".") }
        let amount = "About \(Money.format(perDay))"
        return days == 1
            ? "\(amount) left for today" + (afterBills ? " after upcoming bills." : ".")
            : "\(amount) a day for \(span)" + (afterBills ? " after upcoming bills." : ".")
    }

    /// Only for a period that's happening now. `upcoming` is bills (and planned savings) still to come.
    static func make(remaining: Double, upcoming: Double, period: DateInterval, now: Date = .now) -> DailyPace? {
        guard period.containsHalfOpen(now) else { return nil }
        let cal = Calendar.current
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: now), to: cal.startOfDay(for: period.end)).day ?? 0
        guard days >= 1 else { return nil }
        let left = remaining - max(0, upcoming)
        return DailyPace(perDay: left / Double(days), days: days, afterBills: upcoming > 0.004)
    }
}

// MARK: - Spending alerts

/// Notifications when spending reaches 50%, a chosen percentage (80% to start) and 100% of a budget, or of a
/// category with a limit. Each one is sent once per budget period, the moment a purchase crosses it.
enum SpendingAlerts {
    static let defaultPercent = 80
    static let fixed = [50, 100]

    struct Alert: Equatable {
        let id: String
        let title: String
        let body: String
    }

    static var isOn: Bool { UserDefaults.standard.bool(forKey: SettingsKey.featureSpendingAlerts) }

    static var chosenPercent: Int {
        let value = UserDefaults.standard.integer(forKey: SettingsKey.spendingAlertPercent)
        return value > 0 ? value : defaultPercent
    }

    static func thresholds(chosen: Int) -> [Int] {
        Array(Set(fixed + [min(100, max(1, chosen))])).sorted()
    }

    /// Something that can run out: a budget, or a category limit inside one.
    private struct Meter {
        let key: String
        let used: Double
        let total: Double
        let alert: (Int) -> Alert
    }

    private static func meters(_ ledger: Ledger, categoryLimitsOn: Bool) -> [Meter] {
        var result: [Meter] = []
        let manyBudgets = ledger.budgets.count > 1
        for budget in ledger.budgets {
            let snapshot = ledger.snapshot(for: budget)
            let period = snapshot.period
            let start = Int(period.start.timeIntervalSinceReferenceDate)
            let resets = period.end.formatted(.dateTime.month(.abbreviated).day())
            result.append(Meter(key: "b|\(budget.id.uuidString)|\(start)", used: snapshot.spent, total: snapshot.available) { percent in
                let spent = "\(Money.format(snapshot.spent)) of \(Money.format(snapshot.available)) spent."
                if percent >= 100 {
                    let over = snapshot.spent - snapshot.available
                    return Alert(id: "alert-b-\(budget.id.uuidString)-\(start)-\(percent)",
                                 title: "You've reached your \(budget.name) budget",
                                 body: spent + (over > 0.004 ? " That's \(Money.format(over)) over." : "") + " A new period starts \(resets).")
                }
                return Alert(id: "alert-b-\(budget.id.uuidString)-\(start)-\(percent)",
                             title: "You've used \(percent)% of \(budget.name)",
                             body: spent + " \(Money.format(snapshot.remaining)) left until \(resets).")
            })
            guard categoryLimitsOn else { continue }
            for limit in budget.limits ?? [] {
                guard let category = limit.category, !category.isTrashed else { continue }
                let total = ledger.categoryAllowance(limit, budget: budget, period: period).total
                let used = ledger.spent(in: category, budget: budget, period: period)
                let place = manyBudgets ? " in \(budget.name)" : ""
                result.append(Meter(key: "c|\(limit.id.uuidString)|\(start)", used: used, total: total) { percent in
                    let spent = "\(Money.format(used)) of \(Money.format(total)) spent\(place)."
                    if percent >= 100 {
                        let over = used - total
                        return Alert(id: "alert-c-\(limit.id.uuidString)-\(start)-\(percent)",
                                     title: "You've reached your \(category.name) limit",
                                     body: spent + (over > 0.004 ? " That's \(Money.format(over)) over." : ""))
                    }
                    return Alert(id: "alert-c-\(limit.id.uuidString)-\(start)-\(percent)",
                                 title: "You've used \(percent)% of \(category.name)",
                                 body: spent + " \(Money.format(total - used)) left.")
                })
            }
        }
        return result
    }

    /// Alerts to send now, and the updated record of what's been sent. Only the highest line crossed is sent
    /// (jumping from 40% to 90% gives one alert, not two), and lines already sent this period aren't sent again.
    /// Budgets with nothing to spend yet (like a Full budget before its first paycheck) are skipped.
    static func due(_ ledger: Ledger, chosen: Int, sent: Set<String>, categoryLimitsOn: Bool) -> (alerts: [Alert], sent: Set<String>) {
        var record = sent
        var alerts: [Alert] = []
        let lines = thresholds(chosen: chosen)
        for meter in meters(ledger, categoryLimitsOn: categoryLimitsOn) where meter.total > 0.004 {
            let percent = meter.used / meter.total * 100
            let crossed = lines.filter { percent >= Double($0) - 0.0001 }
            guard let highest = crossed.last else { continue }
            let keys = crossed.map { "\(meter.key)|\($0)" }
            if !record.contains("\(meter.key)|\(highest)") { alerts.append(meter.alert(highest)) }
            record.formUnion(keys)
        }
        return (alerts, record)
    }

    static func loadSent(_ defaults: UserDefaults = .standard) -> Set<String> {
        Set(defaults.stringArray(forKey: SettingsKey.spendingAlertsSent) ?? [])
    }

    /// Keeps the record small: periods that started more than a year ago are forgotten.
    static func saveSent(_ sent: Set<String>, now: Date = .now, _ defaults: UserDefaults = .standard) {
        let cutoff = now.addingTimeInterval(-400 * 24 * 3600).timeIntervalSinceReferenceDate
        let kept = sent.filter { key in
            let parts = key.split(separator: "|")
            guard parts.count >= 3, let start = Double(parts[2]) else { return false }
            return start >= cutoff
        }
        defaults.set(kept.sorted(), forKey: SettingsKey.spendingAlertsSent)
    }

    /// Run after changes are saved: sends any alerts that are due.
    static func check(_ ledger: Ledger, defaults: UserDefaults = .standard) {
        guard defaults.bool(forKey: SettingsKey.featureSpendingAlerts) else { return }
        let result = due(ledger, chosen: chosenPercent, sent: loadSent(defaults),
                         categoryLimitsOn: defaults.bool(forKey: SettingsKey.featureCategoryBudgets))
        for alert in result.alerts { Notifications.notifyNow(id: alert.id, title: alert.title, body: alert.body) }
        saveSent(result.sent, now: ledger.now, defaults)
    }

    /// When alerts are turned on, lines already passed this period are marked as sent, so turning them on
    /// mid-month doesn't send a burst of old news.
    static func markCurrentAsSent(_ ledger: Ledger, defaults: UserDefaults = .standard) {
        let result = due(ledger, chosen: chosenPercent, sent: loadSent(defaults),
                         categoryLimitsOn: defaults.bool(forKey: SettingsKey.featureCategoryBudgets))
        saveSent(result.sent, now: ledger.now, defaults)
    }
}

// MARK: - Year in review

/// A whole calendar year, for every budget together or for one.
struct YearRecap {
    let year: Int
    let interval: DateInterval
    let spent: Double
    let income: Double
    /// One budget: money moved in and out. All budgets: money moved between them (it cancels out).
    let movedIn: Double
    let movedOut: Double
    /// Set aside for wishlist items (after anything returned).
    let wishlistSaved: Double
    /// Spending in each month, January first.
    let months: [Double]
    let bills: Double
    let billsBefore: Double?
    let lines: [RecapLine]
    let bought: [WishlistItem]
    let hasData: Bool

    var biggestIncrease: RecapLine? {
        lines.filter { ($0.change ?? 0) > 0.5 }.max { ($0.change ?? 0) < ($1.change ?? 0) }
    }
    /// The month with the most spending (1-12), if anything was spent.
    var biggestMonth: Int? {
        guard let most = months.max(), most > 0.004 else { return nil }
        return months.firstIndex(of: most).map { $0 + 1 }
    }
}

extension Ledger {
    func yearInterval(_ year: Int) -> DateInterval {
        let start = cal.date(from: DateComponents(year: year, month: 1, day: 1))!
        return DateInterval(start: start, end: cal.date(byAdding: .year, value: 1, to: start)!)
    }

    private func yearRows(_ interval: DateInterval, budget: Budget?) -> ArraySlice<LedgerRow> {
        budget.map { rows(for: $0, in: interval) } ?? rows(rows, in: interval)
    }

    func yearRecap(_ year: Int, budget: Budget? = nil) -> YearRecap {
        let interval = yearInterval(year)
        let inYear = yearRows(interval, budget: budget)
        let lastYear = yearRows(yearInterval(year - 1), budget: budget)
        var spent = 0.0, income = 0.0, movedIn = 0.0, movedOut = 0.0, setAside = 0.0
        var months = Array(repeating: 0.0, count: 12)
        for row in inYear {
            if row.isIncome {
                income += row.amount
            } else if row.isTransfer {
                if let budget {
                    if row.transferToID == budget.id { movedIn += row.amount }
                    if row.budgetID == budget.id { movedOut += row.amount }
                } else if row.transferToID != nil {
                    movedIn += row.amount
                    movedOut += row.amount
                }
            } else {
                spent += row.counted
                if row.isSavings { setAside += row.amount }
                months[cal.component(.month, from: row.date) - 1] += row.counted
            }
        }
        let parts = recapParts(now: inYear, before: lastYear)
        let bought = wishlist(boughtIn: interval, budget: budget)
        return YearRecap(year: year, interval: interval, spent: spent, income: income, movedIn: movedIn, movedOut: movedOut,
                         wishlistSaved: setAside, months: months, bills: parts.bills, billsBefore: parts.billsBefore,
                         lines: parts.lines, bought: bought, hasData: !inYear.isEmpty)
    }

    private func wishlist(boughtIn interval: DateInterval, budget: Budget?) -> [WishlistItem] {
        wishlist.filter { item in
            guard let bought = item.boughtAt, interval.containsHalfOpen(bought) else { return false }
            return budget == nil || item.budget?.id == budget?.id
        }
        .sorted { ($0.boughtAt ?? .distantPast) < ($1.boughtAt ?? .distantPast) }
    }

    /// Years with something logged, newest first (always including this year).
    var recapYears: [Int] {
        let thisYear = cal.component(.year, from: now)
        let first = rows.first.map { cal.component(.year, from: $0.date) } ?? thisYear
        return Array(min(first, thisYear)...thisYear).reversed()
    }

    /// The longest no-spend streak inside a window (days outside it don't count).
    func longestStreak(in interval: DateInterval, rules: StreakRules) -> Int {
        let lastDay = cal.startOfDay(for: interval.end.addingTimeInterval(-1))
        return streakRuns(rules: rules).map { run -> Int in
            let start = max(run.start, cal.startOfDay(for: interval.start))
            let end = min(run.end, lastDay)
            guard start <= end else { return 0 }
            return (cal.dateComponents([.day], from: start, to: end).day ?? 0) + 1
        }
        .max() ?? 0
    }

    /// From December 26 through January 31, Home offers the year that's ending (or just ended).
    func yearReviewOffer() -> Int? {
        let parts = cal.dateComponents([.year, .month, .day], from: now)
        guard let year = parts.year, let month = parts.month, let day = parts.day else { return nil }
        let offered: Int
        if month == 12 && day >= 26 { offered = year } else if month == 1 { offered = year - 1 } else { return nil }
        return rows(rows, in: yearInterval(offered)).isEmpty ? nil : offered
    }
}

// MARK: - Spreadsheet export

/// Every purchase, income and transfer as a CSV file, for reading in Numbers, Excel or Google Sheets.
/// It's a copy for looking at, not a backup: it can't be imported back.
enum SpreadsheetExport {
    static let columns = ["Date", "Time", "Type", "Amount", "Tax", "Paid from savings", "Category", "Item",
                          "Budget", "Moved to", "Note", "Who"]

    /// Real entries only (not estimates), oldest first. `range` limits it to entries dated inside it.
    static func csv(_ ledger: Ledger, range: DateInterval? = nil) -> String {
        let rows = range.map { ledger.rows(ledger.rows, in: $0) } ?? ledger.rows[...]
        var lines = [columns.map(escape).joined(separator: ",")]
        for row in rows {
            let entry = row.entry
            let type: String
            if entry.isIncome { type = "Income" } else if entry.isTransfer { type = "Transfer" } else if entry.isWishlistSavings { type = "Wishlist savings" } else if !entry.countsTowardSpending { type = "Spending (tracked only)" } else { type = "Spending" }
            let fields = [
                isoDay(entry.date),
                time(entry.date),
                type,
                number(entry.amount),
                entry.hasTax ? number(entry.taxAmount) : "",
                entry.savingsUsed > 0.004 ? number(entry.savingsUsed) : "",
                entry.isExpense && !entry.isWishlistSavings ? (entry.activeCategory?.name ?? "Other") : "",
                entry.itemName ?? "",
                entry.budget?.name ?? "",
                entry.isTransfer ? (entry.transferTo.map { $0.isTrashed ? "Deleted budget" : $0.name } ?? "Deleted budget") : "",
                entry.note.isEmpty ? (entry.recurringItem?.name ?? "") : entry.note,
                entry.counterpartyName ?? "",
            ]
            lines.append(fields.map(escape).joined(separator: ","))
        }
        return lines.joined(separator: "\n") + "\n"
    }

    static func escape(_ field: String) -> String {
        guard field.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" || $0 == "\r" }) else { return field }
        return "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    /// Always a dot for decimals, so spreadsheets read it as a number.
    static func number(_ value: Double) -> String { String(format: "%.2f", value) }

    private static func isoDay(_ date: Date) -> String {
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    private static func time(_ date: Date) -> String {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }

    /// Writes the file to a temporary folder for sharing.
    static func file(_ ledger: Ledger, range: DateInterval? = nil, name: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        try csv(ledger, range: range).write(to: url, atomically: true, encoding: .utf8)
        return url
    }
}
