import Foundation

/// How often a budget resets.
enum PeriodKind: String, CaseIterable, Identifiable, Codable {
    case weekly, biweekly, monthly, yearly, custom

    var id: String { rawValue }

    var label: String {
        switch self {
        case .weekly: "Weekly"
        case .biweekly: "Every 2 weeks"
        case .monthly: "Monthly"
        case .yearly: "Yearly"
        case .custom: "Custom"
        }
    }

    /// Used in sentences like "your weekly budget".
    var adjective: String {
        switch self {
        case .weekly: "weekly"
        case .biweekly: "biweekly"
        case .monthly: "monthly"
        case .yearly: "yearly"
        case .custom: "custom"
        }
    }
}

/// For monthly budgets: reset on a numbered day ("the 15th") or a weekday ("the first Monday").
enum MonthlyRule: String, CaseIterable, Identifiable, Codable {
    case dayOfMonth, nthWeekday
    var id: String { rawValue }
}

enum CustomUnit: String, CaseIterable, Identifiable, Codable {
    case days, weeks, months
    var id: String { rawValue }

    var label: String {
        switch self {
        case .days: "Days"
        case .weeks: "Weeks"
        case .months: "Months"
        }
    }
}

/// Describes exactly when a budget's periods start and end.
struct PeriodRule: Equatable {
    var kind: PeriodKind = .monthly
    /// 1 = Sunday … 7 = Saturday. Used by weekly budgets and "first Monday" style monthly budgets.
    var weekday: Int = 1
    /// Reference start date for biweekly, yearly and custom budgets.
    var anchor: Date = Date()
    var monthlyRule: MonthlyRule = .dayOfMonth
    /// 1…31. Months that are too short use their last day.
    var dayOfMonth: Int = 1
    /// 1…4 for first…fourth, or -1 for last.
    var ordinal: Int = 1
    var customCount: Int = 2
    var customUnit: CustomUnit = .weeks

    // MARK: - Periods

    /// The budget period that contains `date`.
    func interval(containing date: Date, calendar cal: Calendar = .current) -> DateInterval {
        switch kind {
        case .weekly:
            let day = cal.startOfDay(for: date)
            let wd = cal.component(.weekday, from: day)
            let back = (wd - weekday + 7) % 7
            let start = cal.date(byAdding: .day, value: -back, to: day)!
            return DateInterval(start: start, end: cal.date(byAdding: .day, value: 7, to: start)!)
        case .biweekly:
            return fixedDays(14, containing: date, cal)
        case .monthly:
            return calendarStep(containing: date, cal) { offset in
                monthStart(offsetFrom: date, by: offset, cal)
            }
        case .yearly:
            return calendarStep(containing: date, cal) { offset in
                yearStart(offsetFrom: date, by: offset, cal)
            }
        case .custom:
            let count = max(1, customCount)
            switch customUnit {
            case .days: return fixedDays(count, containing: date, cal)
            case .weeks: return fixedDays(count * 7, containing: date, cal)
            case .months: return customMonths(count, containing: date, cal)
            }
        }
    }

    /// Every period that overlaps `window`, in order.
    func intervals(overlapping window: DateInterval, calendar cal: Calendar = .current) -> [DateInterval] {
        var result: [DateInterval] = []
        var current = interval(containing: window.start, calendar: cal)
        var guardCount = 0
        while current.start < window.end && guardCount < 2000 {
            if current.end > window.start { result.append(current) }
            current = interval(containing: current.end, calendar: cal)
            guardCount += 1
        }
        return result
    }

    /// Start dates of periods that begin inside `window`.
    func starts(in window: DateInterval, calendar cal: Calendar = .current) -> [Date] {
        intervals(overlapping: window, calendar: cal)
            .map(\.start)
            .filter { $0 >= window.start && $0 < window.end }
    }

    /// When the period after the one containing `date` begins.
    func nextReset(after date: Date, calendar cal: Calendar = .current) -> Date {
        interval(containing: date, calendar: cal).end
    }

    // MARK: - Helpers

    private func fixedDays(_ length: Int, containing date: Date, _ cal: Calendar) -> DateInterval {
        let anchorDay = cal.startOfDay(for: anchor)
        let day = cal.startOfDay(for: date)
        let days = cal.dateComponents([.day], from: anchorDay, to: day).day ?? 0
        let k = Int((Double(days) / Double(length)).rounded(.down))
        let start = cal.date(byAdding: .day, value: k * length, to: anchorDay)!
        return DateInterval(start: start, end: cal.date(byAdding: .day, value: length, to: start)!)
    }

    /// For month/year based periods: `startFor(0)` is the start in the same month/year as the date,
    /// `startFor(-1)` the previous one and so on.
    private func calendarStep(containing date: Date, _ cal: Calendar, startFor: (Int) -> Date) -> DateInterval {
        let this = startFor(0)
        if date >= this {
            return DateInterval(start: this, end: startFor(1))
        }
        return DateInterval(start: startFor(-1), end: this)
    }

    private func monthStart(offsetFrom date: Date, by offset: Int, _ cal: Calendar) -> Date {
        let comps = cal.dateComponents([.year, .month], from: date)
        let firstOfMonth = cal.date(byAdding: .month, value: offset, to: cal.date(from: comps)!)!
        switch monthlyRule {
        case .dayOfMonth:
            let days = cal.range(of: .day, in: .month, for: firstOfMonth)!.count
            return cal.date(byAdding: .day, value: min(max(dayOfMonth, 1), days) - 1, to: firstOfMonth)!
        case .nthWeekday:
            return Self.nthWeekday(ordinal: ordinal, weekday: weekday, inMonthOf: firstOfMonth, cal)
        }
    }

    private func yearStart(offsetFrom date: Date, by offset: Int, _ cal: Calendar) -> Date {
        let year = cal.component(.year, from: date) + offset
        let month = cal.component(.month, from: anchor)
        let day = cal.component(.day, from: anchor)
        let first = cal.date(from: DateComponents(year: year, month: month, day: 1))!
        let days = cal.range(of: .day, in: .month, for: first)!.count
        return cal.date(byAdding: .day, value: min(day, days) - 1, to: first)!
    }

    private func customMonths(_ count: Int, containing date: Date, _ cal: Calendar) -> DateInterval {
        let anchorDay = cal.startOfDay(for: anchor)
        func start(_ k: Int) -> Date { cal.date(byAdding: .month, value: k * count, to: anchorDay)! }
        let months = cal.dateComponents([.month], from: anchorDay, to: date).month ?? 0
        var k = Int((Double(months) / Double(count)).rounded(.down))
        while start(k) > date { k -= 1 }
        while start(k + 1) <= date { k += 1 }
        return DateInterval(start: start(k), end: start(k + 1))
    }

    static func nthWeekday(ordinal: Int, weekday: Int, inMonthOf firstOfMonth: Date, _ cal: Calendar) -> Date {
        let firstWd = cal.component(.weekday, from: firstOfMonth)
        let firstMatch = cal.date(byAdding: .day, value: (weekday - firstWd + 7) % 7, to: firstOfMonth)!
        let days = cal.range(of: .day, in: .month, for: firstOfMonth)!.count
        if ordinal < 0 {
            var last = cal.date(byAdding: .day, value: 28, to: firstMatch)!
            if cal.component(.day, from: last) > days || !cal.isDate(last, equalTo: firstOfMonth, toGranularity: .month) {
                last = cal.date(byAdding: .day, value: 21, to: firstMatch)!
            }
            return last
        }
        return cal.date(byAdding: .day, value: 7 * (min(max(ordinal, 1), 4) - 1), to: firstMatch)!
    }

    // MARK: - Words

    static func weekdayName(_ weekday: Int) -> String {
        Calendar.current.weekdaySymbols[(weekday - 1 + 7) % 7]
    }

    static func ordinalWord(_ ordinal: Int) -> String {
        switch ordinal {
        case 1: "first"
        case 2: "second"
        case 3: "third"
        case 4: "fourth"
        default: "last"
        }
    }

    static func dayWithSuffix(_ day: Int) -> String {
        let suffix: String
        switch day % 100 {
        case 11, 12, 13: suffix = "th"
        default:
            switch day % 10 {
            case 1: suffix = "st"
            case 2: suffix = "nd"
            case 3: suffix = "rd"
            default: suffix = "th"
            }
        }
        return "\(day)\(suffix)"
    }

    /// Plain-English summary, e.g. "A new period starts on the 1st of every month".
    var summary: String {
        switch kind {
        case .weekly:
            return "A new period starts every \(Self.weekdayName(weekday))"
        case .biweekly:
            return "A new period starts every 2 weeks on \(Self.weekdayName(Calendar.current.component(.weekday, from: anchor)))"
        case .monthly:
            switch monthlyRule {
            case .dayOfMonth:
                return dayOfMonth >= 29
                    ? "A new period starts on the \(Self.dayWithSuffix(dayOfMonth)) of every month (or the last day in shorter months)"
                    : "A new period starts on the \(Self.dayWithSuffix(dayOfMonth)) of every month"
            case .nthWeekday:
                return "A new period starts on the \(Self.ordinalWord(ordinal)) \(Self.weekdayName(weekday)) of every month"
            }
        case .yearly:
            return "A new period starts every year on \(anchor.formatted(.dateTime.month(.wide).day()))"
        case .custom:
            let unit = customUnit.label.lowercased()
            let count = max(1, customCount)
            return count == 1 ? "A new period starts every \(String(unit.dropLast()))" : "A new period starts every \(count) \(unit)"
        }
    }
}
