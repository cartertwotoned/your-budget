import Foundation

/// How often a bill or income repeats.
enum Frequency: String, CaseIterable, Identifiable, Codable {
    case daily, weekly, biweekly, monthly, everyXMonths, yearly, oncePerPeriod, once

    var id: String { rawValue }

    var label: String {
        switch self {
        case .daily: "Every day"
        case .weekly: "Every week"
        case .biweekly: "Every 2 weeks"
        case .monthly: "Every month"
        case .everyXMonths: "Every few months"
        case .yearly: "Every year"
        case .oncePerPeriod: "Once each budget period (no set date)"
        case .once: "Just once"
        }
    }

    var hasDate: Bool { self != .oncePerPeriod }
}

struct Recurrence: Equatable {
    var frequency: Frequency = .monthly
    /// The first (or any past) due date. Later dates repeat from this one.
    var start: Date = Date()
    /// Used by `.everyXMonths`.
    var monthsInterval: Int = 3
    /// Optional end: no due dates after this day.
    var endDate: Date? = nil
    /// Optional end: only this many due dates, counting from `start`.
    var paymentLimit: Int? = nil

    /// Due dates (at the start of each day) inside `window`, stopping at the end date or payment limit.
    /// `budgetRule` is needed for `.oncePerPeriod`, which is due at the start of every budget period.
    func occurrences(in window: DateInterval, budgetRule: PeriodRule?, calendar cal: Calendar = .current) -> [Date] {
        let all = unboundedOccurrences(in: window, budgetRule: budgetRule, calendar: cal)
        guard let last = lastDate(budgetRule: budgetRule, calendar: cal) else { return all }
        return all.filter { $0 <= last }
    }

    /// Whether `date` is one of this schedule's due dates.
    func isDueDate(_ date: Date, budgetRule: PeriodRule?, calendar cal: Calendar = .current) -> Bool {
        let day = cal.startOfDay(for: date)
        let window = DateInterval(start: day, end: cal.date(byAdding: .day, value: 1, to: day)!)
        return !occurrences(in: window, budgetRule: budgetRule, calendar: cal).isEmpty
    }

    var hasEnd: Bool { frequency != .once && (endDate != nil || (paymentLimit ?? 0) > 0) }

    /// The final due date when the item has an end, or nil if it repeats forever.
    func lastDate(budgetRule: PeriodRule?, calendar cal: Calendar = .current) -> Date? {
        guard hasEnd else { return nil }
        var last = endDate.map { cal.startOfDay(for: $0) }
        if let limit = paymentLimit, limit > 0, let byCount = nthDate(limit, budgetRule: budgetRule, calendar: cal) {
            last = min(last ?? byCount, byCount)
        }
        return last
    }

    /// How many due dates are still to come, from `date` on (inclusive). Nil when it never ends.
    func remainingCount(from date: Date, budgetRule: PeriodRule?, calendar cal: Calendar = .current) -> Int? {
        guard let last = lastDate(budgetRule: budgetRule, calendar: cal) else { return nil }
        let from = cal.startOfDay(for: date)
        guard from <= last else { return 0 }
        let window = DateInterval(start: from, end: cal.date(byAdding: .day, value: 1, to: last)!)
        return occurrences(in: window, budgetRule: budgetRule, calendar: cal).count
    }

    /// The n-th due date (1 = `start`).
    private func nthDate(_ n: Int, budgetRule: PeriodRule?, calendar cal: Calendar) -> Date? {
        let first = cal.startOfDay(for: start)
        let k = n - 1
        switch frequency {
        case .once: return first
        case .daily: return cal.date(byAdding: .day, value: k, to: first)
        case .weekly: return cal.date(byAdding: .day, value: 7 * k, to: first)
        case .biweekly: return cal.date(byAdding: .day, value: 14 * k, to: first)
        case .monthly: return cal.date(byAdding: .month, value: k, to: first)
        case .everyXMonths: return cal.date(byAdding: .month, value: k * max(1, monthsInterval), to: first)
        case .yearly: return cal.date(byAdding: .month, value: 12 * k, to: first)
        case .oncePerPeriod:
            guard let budgetRule else { return nil }
            var period = budgetRule.interval(containing: first, calendar: cal)
            for _ in 0..<max(0, k) { period = budgetRule.interval(containing: period.end, calendar: cal) }
            return period.start
        }
    }

    private func unboundedOccurrences(in window: DateInterval, budgetRule: PeriodRule?, calendar cal: Calendar) -> [Date] {
        let first = cal.startOfDay(for: start)
        switch frequency {
        case .oncePerPeriod:
            guard let budgetRule else { return [] }
            // Only periods that have begun since this item was created.
            let firstPeriodStart = budgetRule.interval(containing: first, calendar: cal).start
            return budgetRule.starts(in: window, calendar: cal).filter { $0 >= firstPeriodStart }
        case .once: return window.containsHalfOpen(first) ? [first] : []
        case .daily: return dayStep(1, first, window, cal)
        case .weekly: return dayStep(7, first, window, cal)
        case .biweekly: return dayStep(14, first, window, cal)
        case .monthly: return monthStep(1, first, window, cal)
        case .everyXMonths: return monthStep(max(1, monthsInterval), first, window, cal)
        case .yearly: return monthStep(12, first, window, cal)
        }
    }

    private func dayStep(_ step: Int, _ first: Date, _ window: DateInterval, _ cal: Calendar) -> [Date] {
        var result: [Date] = []
        let daysToWindow = cal.dateComponents([.day], from: first, to: window.start).day ?? 0
        var k = max(0, daysToWindow / step - 1)
        while true {
            let date = cal.date(byAdding: .day, value: k * step, to: first)!
            if date >= window.end { break }
            if date >= window.start { result.append(date) }
            k += 1
        }
        return result
    }

    private func monthStep(_ step: Int, _ first: Date, _ window: DateInterval, _ cal: Calendar) -> [Date] {
        var result: [Date] = []
        let monthsToWindow = cal.dateComponents([.month], from: first, to: window.start).month ?? 0
        var k = max(0, monthsToWindow / step - 1)
        while true {
            // Always step from the original date so the 31st comes back after shorter months.
            let date = cal.date(byAdding: .month, value: k * step, to: first)!
            if date >= window.end { break }
            if date >= window.start { result.append(date) }
            k += 1
        }
        return result
    }

    var summary: String {
        let day = start.formatted(.dateTime.month(.abbreviated).day())
        switch frequency {
        case .daily: return "Every day"
        case .weekly: return "Every \(PeriodRule.weekdayName(Calendar.current.component(.weekday, from: start)))"
        case .biweekly: return "Every 2 weeks (\(PeriodRule.weekdayName(Calendar.current.component(.weekday, from: start))))"
        case .monthly: return "Monthly on the \(PeriodRule.dayWithSuffix(Calendar.current.component(.day, from: start)))"
        case .everyXMonths: return "Every \(max(1, monthsInterval)) months from \(day)"
        case .yearly: return "Yearly on \(day)"
        case .oncePerPeriod: return "Once each budget period"
        case .once: return "Once on \(day)"
        }
    }
}

/// Result of checking the percentages for splitting income between budgets.
enum SplitResult: Equatable {
    /// Final percentages, and how much was added to each to reach 100% (0 if nothing was added).
    case ok([Double], addedEach: Double)
    case error(String)
}

enum SplitMath {
    /// The biggest gap (in percent) the app will fill in automatically.
    static let maxAutoFill = 15.0

    /// Validates split percentages. Budgets at 0% are left out of the split.
    /// If the total is short of 100% by up to 15%, the gap is shared evenly between the included budgets.
    static func normalize(_ values: [Double]) -> SplitResult {
        if values.contains(where: { $0 < 0 }) {
            return .error("Percentages can't be negative.")
        }
        let included = values.indices.filter { values[$0] > 0 }
        guard !included.isEmpty else {
            return .error("Give at least one budget a percentage.")
        }
        let total = values.reduce(0, +)
        if total > 100.0001 {
            return .error("These add up to \(format(total))%. Bring the total down to 100%.")
        }
        let gap = 100 - total
        if gap < 0.0001 {
            return .ok(values, addedEach: 0)
        }
        if gap > maxAutoFill + 0.0001 {
            return .error("These add up to \(format(total))%, which is \(format(gap))% short. The app can only fill in gaps of \(Int(maxAutoFill))% or less, so please adjust them to reach 100%.")
        }
        var result = values
        let each = (gap / Double(included.count) * 100).rounded(.down) / 100
        for i in included { result[i] = ((result[i] + each) * 100).rounded() / 100 }
        // Whatever rounding left over goes to the last included budget so the total is exactly 100.
        let leftover = 100 - result.reduce(0, +)
        if let last = included.last {
            result[last] = ((result[last] + leftover) * 100).rounded() / 100
        }
        return .ok(result, addedEach: each)
    }

    static func format(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...2)))
    }
}
