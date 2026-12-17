import Foundation
import SwiftData

/// One due date of a recurring bill or income.
struct Occurrence: Identifiable, Hashable {
    let item: RecurringItem
    let date: Date

    var id: String { "\(item.id.uuidString)-\(Int(date.timeIntervalSinceReferenceDate))" }

    static func == (lhs: Occurrence, rhs: Occurrence) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

/// The numbers for one budget over one period.
struct BudgetSnapshot {
    let budget: Budget
    let period: DateInterval
    /// Money carried in from the previous period (rollover). Negative means overspending carried in.
    let carry: Double
    let spent: Double
    /// All income logged in the period.
    let incomeTotal: Double
    /// Income that adds to spending money.
    let incomeCounted: Double
    /// Bills that haven't happened or been checked off yet (only those included in the estimate).
    let upcoming: Double
    /// Income that is scheduled for this period but hasn't arrived yet.
    let expectedIncome: Double
    /// The part of `expectedIncome` that will add to what you can spend when it arrives. Basic budgets never add
    /// income to their limit, so for them this is 0 even when income is expected.
    var spendableExpectedIncome: Double = 0
    let categories: [CategorySpend]
    /// Money moved in from other budgets, and out to them, this period.
    var transferredIn: Double = 0
    var transferredOut: Double = 0
    /// Scheduled transfers still to come this period: money coming in minus money going out.
    var pendingTransfers: Double = 0

    /// Money moved in minus money moved out.
    var transfersNet: Double { transferredIn - transferredOut }

    /// What you can spend this period.
    var available: Double {
        (budget.isFull ? incomeCounted : budget.amount) + carry + transfersNet
    }

    var remaining: Double { available - spent }
    var estimated: Double { spent + upcoming }
    var isOver: Bool { spent > available + 0.004 }
    /// What would be left once expected income arrives, upcoming bills are paid and scheduled transfers happen.
    /// Only income that adds to spending money is counted (in a Basic budget, income doesn't raise the limit).
    var afterExpected: Double { remaining + spendableExpectedIncome - upcoming + pendingTransfers }
}

struct CategorySpend: Identifiable {
    let category: Category?
    let amount: Double
    /// Money set aside for wishlist items, shown as its own slice.
    var isSavings = false
    var id: String { isSavings ? "savings" : (category?.id.uuidString ?? "other") }
}

/// A scheduled wishlist contribution that hasn't been added yet.
struct PlannedSaving: Identifiable {
    let item: WishlistItem
    let date: Date
    let amount: Double
    var id: String { "\(item.id.uuidString)-\(Int(date.timeIntervalSinceReferenceDate))" }
}

struct BudgetSpend: Identifiable {
    let budget: Budget
    let amount: Double
    var id: UUID { budget.id }
}

/// Totals for the overview card: every budget added together for a calendar week, month or year.
struct OverviewSnapshot {
    let window: DateInterval
    let totalBudget: Double
    let spent: Double
    let incomeTotal: Double
    let upcoming: Double
    let expectedIncome: Double
    /// The part of `expectedIncome` going to Full budgets (where income adds to what you can spend).
    var spendableExpectedIncome: Double = 0
    let budgets: [BudgetSpend]
    let categories: [CategorySpend]

    var remaining: Double { totalBudget - spent }
    var estimated: Double { spent + upcoming }
    var isOver: Bool { spent > totalBudget + 0.004 }
    var afterExpected: Double { remaining + spendableExpectedIncome - upcoming }
}

/// One logged entry's values, read from the database once. Reading SwiftData properties is slow
/// compared to plain values, so all the math works from these rows instead.
struct LedgerRow {
    let entry: Entry
    let date: Date
    let createdAt: Date
    let amount: Double
    /// What it adds to "spent" (purchases paid partly from wishlist savings count less).
    let counted: Double
    let isIncome: Bool
    let countsTowardSpending: Bool
    let budgetID: UUID
    /// The category, unless it's been deleted.
    let categoryID: UUID?
    let itemName: String?
    let isSavings: Bool
    let recurringID: UUID?
    let occurrenceDate: Date?
    /// Wishlist savings by item, for savings and purchase entries.
    let allocations: [UUID: Double]?
    var isTransfer = false
    /// Transfers: the budget the money went to.
    var transferToID: UUID?

    /// Spending (not income, a transfer between budgets, or paying back money owed that's only tracked).
    var isExpense: Bool { !isIncome && !isTransfer && countsTowardSpending }

    /// What this row does to a budget's spending money: transfers add to the budget they went to
    /// and take from the one they came from. 0 for anything else.
    func transferEffect(on budgetID: UUID) -> Double {
        guard isTransfer else { return 0 }
        return (transferToID == budgetID ? amount : 0) - (self.budgetID == budgetID ? amount : 0)
    }
}

/// Keeps each entry's row between ledgers, so redrawing a screen doesn't re-read every entry from the
/// database. When something is saved, rows for changed entries are dropped; if anything other than an
/// entry changes (a category renamed or deleted, a budget deleted, and so on), every row is dropped.
/// Entries with unsaved changes are always read fresh.
@MainActor
final class LedgerRowCache {
    static let shared = LedgerRowCache()
    private var rows: [PersistentIdentifier: LedgerRow] = [:]
    private var observer: NSObjectProtocol?

    private init() {
        observer = NotificationCenter.default.addObserver(forName: ModelContext.didSave, object: nil, queue: nil) { note in
            let keys: [ModelContext.NotificationKey] = [.insertedIdentifiers, .updatedIdentifiers, .deletedIdentifiers]
            let changed = keys.map(\.rawValue).flatMap { key in
                (note.userInfo?[key] as? [PersistentIdentifier]) ?? []
            }
            MainActor.assumeIsolated {
                LedgerRowCache.shared.invalidate(changed)
            }
        }
    }

    private func invalidate(_ changed: [PersistentIdentifier]) {
        if changed.isEmpty || changed.contains(where: { $0.entityName != "Entry" }) {
            rows.removeAll()
        } else {
            for id in changed { rows[id] = nil }
        }
    }

    func row(for entry: Entry, make: () -> LedgerRow?) -> LedgerRow? {
        if entry.hasChanges { return make() }
        let id = entry.persistentModelID
        if let cached = rows[id] { return cached }
        let row = make()
        rows[id] = row
        return row
    }

    func removeAll() { rows.removeAll() }
}

/// Results worked out once per ledger, so a screen that asks for the same numbers several times
/// (or many rows asking for similar ones) doesn't recalculate them.
final class LedgerCache {
    var snapshots: [String: BudgetSnapshot] = [:]
    var carries: [String: Double] = [:]
    var allowances: [String: (total: Double, carry: Double)] = [:]
    var pending: [String: [Occurrence]] = [:]
    var currentPeriods: [UUID: DateInterval] = [:]
    var streaks: [StreakRules: (summary: StreakSummary, runs: [Streak])] = [:]
    var overviews: [String: OverviewSnapshot] = [:]
    var checkOff: [Occurrence]?
}

/// Read-only calculations over the user's data. Build one from the current query results.
struct Ledger {
    let budgets: [Budget]
    /// Real entries. Income logged ahead of time is kept separately in `estimatedIncome`.
    let entries: [Entry]
    /// Income logged with a future date, or not yet confirmed. Shown as expected, never spendable.
    let estimatedIncome: [Entry]
    let items: [RecurringItem]
    /// Wishlist items that aren't deleted and whose budget still exists (bought ones included).
    let wishlist: [WishlistItem]
    let now: Date
    /// Entries grouped by the bill or income they came from, for fast lookups.
    private let entriesByItem: [UUID: [Entry]]
    private let estimatesByItem: [UUID: [OccurrenceEstimate]]
    /// Every real entry as a row, oldest first, and the same rows split by budget.
    let rows: [LedgerRow]
    private let rowsByBudget: [UUID: [LedgerRow]]
    /// Money set aside for each wishlist item (added up once).
    private let savedByItem: [UUID: Double]
    let cache = LedgerCache()
    let cal = Calendar.current

    init(budgets: [Budget], entries: [Entry], items: [RecurringItem], estimates: [OccurrenceEstimate] = [],
         wishlist: [WishlistItem] = [], now: Date = .now) {
        let activeBudgets = budgets.filter { !$0.isTrashed }.sorted { ($0.sortOrder, $0.createdAt) < ($1.sortOrder, $1.createdAt) }
        let ids = Set(activeBudgets.map(\.id))
        self.budgets = activeBudgets
        let active = entries.filter { entry in
            !entry.isTrashed && entry.budget.map { ids.contains($0.id) } == true
        }
        self.entries = active.filter { !$0.isEstimate }
        self.estimatedIncome = active.filter(\.isEstimate).sorted { $0.date < $1.date }
        self.items = items.filter { item in
            !item.isTrashed && item.budget.map { ids.contains($0.id) } == true
        }
        self.wishlist = wishlist.filter { item in
            !item.isTrashed && item.budget.map { ids.contains($0.id) } == true
        }
        self.now = now
        self.estimatesByItem = Dictionary(grouping: estimates.filter { $0.item != nil }) { $0.item!.id }

        var rows: [LedgerRow] = []
        rows.reserveCapacity(self.entries.count)
        var byItem: [UUID: [Entry]] = [:]
        var saved: [UUID: Double] = [:]
        for entry in self.entries {
            let made = LedgerRowCache.shared.row(for: entry) { Self.makeRow(entry) }
            guard let row = made else { continue }
            if let recurringID = row.recurringID { byItem[recurringID, default: []].append(entry) }
            if let allocations = row.allocations {
                for (id, value) in allocations { saved[id, default: 0] += value }
            }
            rows.append(row)
        }
        rows.sort { $0.date < $1.date }
        self.rows = rows
        // A transfer appears in both budgets: the one it came from and the one it went to.
        var byBudget: [UUID: [LedgerRow]] = [:]
        for row in rows {
            byBudget[row.budgetID, default: []].append(row)
            if let to = row.transferToID, to != row.budgetID, ids.contains(to) { byBudget[to, default: []].append(row) }
        }
        self.rowsByBudget = byBudget
        self.entriesByItem = byItem
        self.savedByItem = saved
    }

    /// Reads one entry's values from the database.
    static func makeRow(_ entry: Entry) -> LedgerRow? {
        guard let budgetID = entry.budget?.id else { return nil }
        let amount = entry.amount
        let allocJSON = entry.wishlistAllocJSON
        return LedgerRow(
            entry: entry,
            date: entry.date,
            createdAt: entry.createdAt,
            amount: amount,
            counted: amount - entry.savingsUsed,
            isIncome: entry.kindRaw == EntryKind.income.rawValue,
            countsTowardSpending: entry.countsTowardSpending,
            budgetID: budgetID,
            categoryID: entry.activeCategory?.id,
            itemName: entry.itemName,
            isSavings: !allocJSON.isEmpty && entry.wishlistItemID == nil,
            recurringID: entry.recurringItem?.id,
            occurrenceDate: entry.occurrenceDate,
            allocations: allocJSON.isEmpty ? nil : entry.wishlistAllocations,
            isTransfer: entry.kindRaw == EntryKind.transfer.rawValue,
            transferToID: entry.transferTo.flatMap { $0.isTrashed ? nil : $0.id }
        )
    }

    // MARK: - Fast lookups

    /// Rows inside `interval`, found by binary search (rows are sorted by date).
    func rows(_ list: [LedgerRow], in interval: DateInterval) -> ArraySlice<LedgerRow> {
        func firstIndex(atOrAfter date: Date) -> Int {
            var low = 0, high = list.count
            while low < high {
                let mid = (low + high) / 2
                if list[mid].date < date { low = mid + 1 } else { high = mid }
            }
            return low
        }
        let start = firstIndex(atOrAfter: interval.start)
        let end = max(start, firstIndex(atOrAfter: interval.end))
        return list[start..<end]
    }

    func rows(for budget: Budget, in interval: DateInterval) -> ArraySlice<LedgerRow> {
        rows(rowsByBudget[budget.id] ?? [], in: interval)
    }

    func budgetRows(_ budget: Budget) -> [LedgerRow] { rowsByBudget[budget.id] ?? [] }

    /// A budget's current period (worked out once).
    func currentPeriod(of budget: Budget) -> DateInterval {
        if let cached = cache.currentPeriods[budget.id] { return cached }
        let period = budget.currentPeriod(now: now)
        cache.currentPeriods[budget.id] = period
        return period
    }

    // MARK: - Entries

    /// Every real entry, newest first.
    var entriesNewestFirst: [Entry] { rows.reversed().map(\.entry) }

    /// Entries that set money aside for (or returned it from) a wishlist item, newest first.
    func wishlistHistory(_ item: WishlistItem) -> [Entry] {
        rows.reversed().filter { $0.allocations?[item.id] != nil }.map(\.entry)
    }

    /// Newest first.
    func entries(for budget: Budget, in period: DateInterval) -> [Entry] {
        rows(for: budget, in: period).reversed().map(\.entry)
    }

    /// Newest first.
    func entries(in window: DateInterval) -> [Entry] {
        rows(rows, in: window).reversed().map(\.entry)
    }

    // MARK: - Recurring items

    func items(for budget: Budget) -> [RecurringItem] {
        items.filter { share(of: $0, for: budget) > 0 }
    }

    /// Scheduled transfers into or out of a budget.
    func transfers(for budget: Budget) -> [RecurringItem] {
        items.filter { $0.isTransfer && ($0.budget?.id == budget.id || $0.transferTo?.id == budget.id) }
    }

    /// The budget a scheduled transfer goes to, if it still exists.
    func transferTarget(_ item: RecurringItem) -> Budget? {
        guard let target = item.transferTo, budgets.contains(where: { $0.id == target.id }) else { return nil }
        return target
    }

    /// Whether a bill, income or transfer shows up in a budget (transfers show in both of theirs).
    func involves(_ item: RecurringItem, _ budget: Budget) -> Bool {
        share(of: item, for: budget) > 0 || (item.isTransfer && item.transferTo?.id == budget.id)
    }

    /// The fraction of an item that belongs to a budget (less than 1 when income is split).
    func share(of item: RecurringItem, for budget: Budget) -> Double {
        let split = item.split
        if !split.isEmpty { return (split[budget.id] ?? 0) / 100 }
        return item.budget?.id == budget.id ? 1 : 0
    }

    func linkedEntries(_ item: RecurringItem, on date: Date) -> [Entry] {
        (entriesByItem[item.id] ?? []).filter { entry in
            entry.occurrenceDate.map { Calendar.current.isDate($0, inSameDayAs: date) } == true
        }
    }

    func isClosed(_ item: RecurringItem, on date: Date) -> Bool {
        let linked = linkedEntries(item, on: date)
        if item.isAutomatic {
            return !linked.isEmpty || (item.lastPostedThrough.map { date <= $0 } ?? false)
        }
        return linked.contains { $0.closesOccurrence }
    }

    func paidSoFar(_ item: RecurringItem, on date: Date, budget: Budget? = nil) -> Double {
        linkedEntries(item, on: date)
            .filter { budget == nil || $0.budget?.id == budget?.id }
            .reduce(0) { $0 + $1.amount }
    }

    /// Like `paidSoFar`, but before tax (for bills that add tax), so it can be compared with the item's amount.
    func paidBaseSoFar(_ item: RecurringItem, on date: Date) -> Double {
        linkedEntries(item, on: date).reduce(0) { $0 + $1.baseAmount }
    }

    /// What's been paid toward one due date that belongs to a budget. Only split income is divided between budgets;
    /// anything else counts whole wherever it was paid from, so moving a bill to another budget doesn't make a payment
    /// already made look unpaid (and count again under "Estimated").
    func paidSoFar(_ item: RecurringItem, on date: Date, for budget: Budget) -> Double {
        item.isSplit ? paidSoFar(item, on: date, budget: budget) : paidSoFar(item, on: date)
    }

    /// The amount last paid for an item (before tax), across all budgets it was split into.
    func lastPaidAmount(_ item: RecurringItem) -> Double? {
        let linked = (entriesByItem[item.id] ?? []).filter { $0.occurrenceDate != nil }
        guard let latest = linked.map({ $0.occurrenceDate! }).max() else { return nil }
        return linked
            .filter { Calendar.current.isDate($0.occurrenceDate!, inSameDayAs: latest) }
            .reduce(0) { $0 + $1.baseAmount }
    }

    /// An estimate typed in for one upcoming occurrence (before tax).
    func estimate(_ item: RecurringItem, on date: Date) -> OccurrenceEstimate? {
        (estimatesByItem[item.id] ?? []).first { Calendar.current.isDate($0.occurrenceDate, inSameDayAs: date) }
    }

    /// The amount before tax we expect for one occurrence: your estimate if you typed one,
    /// otherwise the fixed amount, or for amounts that change, whatever it was last time ($0 if never paid).
    func expectedBaseAmount(_ item: RecurringItem, on date: Date) -> Double {
        if let estimate = estimate(item, on: date) { return estimate.amount }
        return item.isVariable ? (lastPaidAmount(item) ?? 0) : item.amount
    }

    /// The full expected amount for one occurrence, including sales tax for bills that add it.
    func expectedAmount(_ item: RecurringItem, on date: Date) -> Double {
        let base = expectedBaseAmount(item, on: date)
        return item.addsTax && !item.isIncome ? Tax.total(base, rate: Tax.rate) : base
    }

    /// Still to come: not checked off, and (for check-off items) not from a period that has already ended.
    func isPending(_ item: RecurringItem, on date: Date) -> Bool {
        if isClosed(item, on: date) { return false }
        // A transfer to a budget that's been deleted waits until that budget is restored.
        if item.isTransfer && transferTarget(item) == nil { return false }
        if item.isAutomatic { return true }
        // Debts don't disappear when a period ends; they wait until they're paid.
        if item.isOneTime { return true }
        guard let budget = item.budget else { return false }
        return date >= currentPeriod(of: budget).start
    }

    func pendingOccurrences(in window: DateInterval) -> [Occurrence] {
        let key = "\(window.start.timeIntervalSinceReferenceDate)|\(window.end.timeIntervalSinceReferenceDate)"
        if let cached = cache.pending[key] { return cached }
        let result = items.flatMap { item in
            item.recurrence
                .occurrences(in: window, budgetRule: item.budget?.periodRule)
                .filter { isPending(item, on: $0) }
                .map { Occurrence(item: item, date: $0) }
        }
        .sorted { $0.date < $1.date }
        cache.pending[key] = result
        return result
    }

    /// One-time money owed that's past due and still unpaid.
    func overdueOneTime(before date: Date) -> [Occurrence] {
        items.filter { $0.isOneTime && !$0.isAutomatic }.compactMap { item in
            let due = Calendar.current.startOfDay(for: item.startDate)
            guard due < date, isPending(item, on: due) else { return nil }
            return Occurrence(item: item, date: due)
        }
        .sorted { $0.date < $1.date }
    }

    /// Pending items in a window, plus (when the window is happening now) overdue one-time debts,
    /// which count toward the current period until they're paid.
    func countedOccurrences(in window: DateInterval) -> [Occurrence] {
        let inWindow = pendingOccurrences(in: window)
        if window.containsHalfOpen(now) {
            return overdueOneTime(before: window.start) + inWindow
        }
        // An unpaid debt from a period that's over counts in the current period instead, never twice.
        if window.end <= now { return inWindow.filter { !$0.item.isOneTime } }
        return inWindow
    }

    func isOverdue(_ occurrence: Occurrence) -> Bool {
        occurrence.item.isOneTime && occurrence.date < Calendar.current.startOfDay(for: now)
    }

    /// Bills and income waiting to be checked off in each budget's current period.
    func checkOffList() -> [Occurrence] {
        if let cached = cache.checkOff { return cached }
        let current = items.filter { !$0.isAutomatic }.flatMap { item -> [Occurrence] in
            guard let budget = item.budget else { return [] }
            let period = currentPeriod(of: budget)
            return item.recurrence
                .occurrences(in: period, budgetRule: budget.periodRule)
                .filter { isPending(item, on: $0) }
                .map { Occurrence(item: item, date: $0) }
        }
        let overdue = overdueOneTime(before: .distantFuture).filter { occurrence in
            guard let budget = occurrence.item.budget else { return false }
            return occurrence.date < currentPeriod(of: budget).start
        }
        let result = (overdue + current).sorted { $0.date < $1.date }
        cache.checkOff = result
        return result
    }

    /// Income logged ahead of time whose day has arrived, waiting for the real amount.
    func estimatesToConfirm() -> [Entry] {
        estimatedIncome.filter { $0.date <= now }
    }

    /// Check-off items and estimates whose day has arrived.
    func dueCheckOffCount() -> Int {
        checkOffList().filter { $0.date <= now }.count + estimatesToConfirm().count
    }

    /// The soonest upcoming paycheck: repeating income with nobody attached (so a roommate's rent
    /// doesn't count), optionally limited to one budget. Includes one due today that hasn't arrived.
    func nextPaycheck(in budget: Budget? = nil) -> Occurrence? {
        let today = Calendar.current.startOfDay(for: now)
        let horizon = DateInterval(start: today, end: today.addingTimeInterval(400 * 24 * 3600))
        return items
            .filter { $0.isIncome && !$0.isOneTime && $0.counterpartyName == nil && !$0.hasEnded(now: now) }
            .filter { budget == nil || share(of: $0, for: budget!) > 0 }
            .compactMap { item in
                item.recurrence.occurrences(in: horizon, budgetRule: item.budget?.periodRule)
                    .first { $0 > today || isPending(item, on: $0) }
                    .map { Occurrence(item: item, date: $0) }
            }
            .min { $0.date < $1.date }
    }

    // MARK: - Budget numbers

    func snapshot(for budget: Budget, period: DateInterval? = nil) -> BudgetSnapshot {
        let period = period ?? currentPeriod(of: budget)
        let key = "\(budget.id.uuidString)|\(period.start.timeIntervalSinceReferenceDate)"
        if let cached = cache.snapshots[key] { return cached }
        let inPeriod = rows(for: budget, in: period)
        let expenses = inPeriod.filter(\.isExpense)
        let income = inPeriod.filter(\.isIncome)
        let budgetID = budget.id
        var transferredIn = 0.0, transferredOut = 0.0
        for row in inPeriod where row.isTransfer {
            if row.transferToID == budgetID { transferredIn += row.amount }
            if row.budgetID == budgetID { transferredOut += row.amount }
        }

        var upcoming = 0.0
        var expected = 0.0
        var spendableExpected = 0.0
        var pendingTransfers = 0.0
        for occurrence in countedOccurrences(in: period) {
            let item = occurrence.item
            if item.isTransfer {
                let left = max(0, expectedAmount(item, on: occurrence.date) - paidSoFar(item, on: occurrence.date))
                if item.budget?.id == budgetID { pendingTransfers -= left }
                if item.transferTo?.id == budgetID { pendingTransfers += left }
                continue
            }
            let share = share(of: item, for: budget)
            guard share > 0 else { continue }
            let paid = paidSoFar(item, on: occurrence.date, for: budget)
            if item.isIncome {
                if item.countsTowardSpending {
                    expected += max(0, expectedAmount(item, on: occurrence.date) * share - paid)
                }
            } else if item.includeInEstimate {
                upcoming += max(0, expectedAmount(item, on: occurrence.date) * share - paid)
            }
        }
        expected += estimatedIncome
            .filter { $0.budget?.id == budget.id && $0.countsTowardSpending && period.containsHalfOpen($0.date) }
            .reduce(0) { $0 + $1.amount }
        // Only Full budgets can spend income; a Basic budget shows it on its own line.
        spendableExpected = budget.isFull ? expected : 0
        upcoming += plannedSavings(in: period).filter { $0.item.budget?.id == budget.id }.reduce(0) { $0 + $1.amount }

        let snapshot = BudgetSnapshot(
            budget: budget,
            period: period,
            carry: carry(for: budget, into: period),
            spent: expenses.reduce(0) { $0 + $1.counted },
            incomeTotal: income.reduce(0) { $0 + $1.amount },
            incomeCounted: income.filter(\.countsTowardSpending).reduce(0) { $0 + $1.amount },
            upcoming: upcoming,
            expectedIncome: expected,
            spendableExpectedIncome: spendableExpected,
            categories: breakdown(expenses),
            transferredIn: transferredIn,
            transferredOut: transferredOut,
            pendingTransfers: pendingTransfers
        )
        cache.snapshots[key] = snapshot
        return snapshot
    }

    /// Most periods rollover will add up (a daily budget for over 270 years), so a bad date can't hang the app.
    static let maxRolloverPeriods = 100_000

    /// Rollover: what was left (or overspent) at the end of every earlier period, added up.
    /// When the limit, type or periods were changed, what had rolled over until then is kept (`rolloverKept`) and only
    /// periods from then on use the current settings. Periods before that change use the current settings too.
    func carry(for budget: Budget, into period: DateInterval) -> Double {
        guard budget.rollover else { return 0 }
        let key = "\(budget.id.uuidString)|\(period.start.timeIntervalSinceReferenceDate)"
        if let cached = cache.carries[key] { return cached }
        let rule = budget.periodRule
        let isFull = budget.isFull
        let limit = budget.amount
        let own = budgetRows(budget)
        // One pass: rows are sorted, so each period picks up where the last one stopped.
        var index = 0
        var carry = 0.0
        var from = budget.rolloverStart ?? budget.createdAt
        if let keptFrom = budget.rolloverKeptFrom, period.start >= keptFrom {
            carry = budget.rolloverKept
            from = keptFrom
        }
        var current = rule.interval(containing: from)
        while index < own.count && own[index].date < current.start { index += 1 }
        var guardCount = 0
        while current.start < period.start && guardCount < Self.maxRolloverPeriods {
            var spent = 0.0, income = 0.0, moved = 0.0
            while index < own.count && own[index].date < current.end {
                let row = own[index]
                if row.isIncome {
                    if row.countsTowardSpending { income += row.amount }
                } else if row.isTransfer {
                    moved += row.transferEffect(on: budget.id)
                } else if row.isExpense {
                    spent += row.counted
                }
                index += 1
            }
            // Money moved in or out changes what was available in Basic budgets too (it raises or lowers that period's limit).
            carry = (isFull ? income : limit) + moved + carry - spent
            current = rule.interval(containing: current.end)
            guardCount += 1
        }
        cache.carries[key] = carry
        return carry
    }

    /// Spending by category, from rows.
    func breakdown<S: Sequence>(_ expenses: S) -> [CategorySpend] where S.Element == LedgerRow {
        var totals: [UUID?: Double] = [:]
        var savings = 0.0
        for row in expenses where row.isExpense {
            if row.isSavings {
                savings += row.amount
            } else {
                totals[row.categoryID, default: 0] += row.counted
            }
        }
        var categoriesByID: [UUID: Category] = [:]
        for row in expenses where row.categoryID != nil && categoriesByID[row.categoryID!] == nil {
            categoriesByID[row.categoryID!] = row.entry.category
        }
        var result = totals.map { CategorySpend(category: $0.key.flatMap { categoriesByID[$0] }, amount: $0.value) }
        if savings > 0.004 { result.append(CategorySpend(category: nil, amount: savings, isSavings: true)) }
        return result
            .filter { $0.amount > 0 }
            .sorted { $0.amount > $1.amount }
    }

    /// Spending by category inside a window, across all budgets.
    func categoryBreakdown(in window: DateInterval) -> [CategorySpend] {
        breakdown(rows(rows, in: window))
    }

    func categoryBreakdown(_ expenses: [Entry]) -> [CategorySpend] {
        var totals: [String: (Category?, Double)] = [:]
        var savings = 0.0
        for entry in expenses where entry.isExpense {
            if entry.isWishlistSavings {
                savings += entry.amount
                continue
            }
            let category = entry.activeCategory
            let key = category?.id.uuidString ?? "other"
            totals[key, default: (category, 0)].1 += entry.countedAmount
        }
        var result = totals.values.map { CategorySpend(category: $0.0, amount: $0.1) }
        if savings > 0.004 { result.append(CategorySpend(category: nil, amount: savings, isSavings: true)) }
        return result
            .filter { $0.amount > 0 }
            .sorted { $0.amount > $1.amount }
    }

    // MARK: - Overview

    /// Adds every budget together. A Basic budget counts its limit once for every period that
    /// starts inside the window; a Full budget counts the income received inside the window.
    func overview(_ window: DateInterval) -> OverviewSnapshot {
        let key = "\(window.start.timeIntervalSinceReferenceDate)|\(window.end.timeIntervalSinceReferenceDate)"
        if let cached = cache.overviews[key] { return cached }
        let inWindow = rows(rows, in: window)
        let expenses = inWindow.filter(\.isExpense)
        let income = inWindow.filter(\.isIncome)

        // Transfers between budgets cancel out here; only money moved to a deleted budget is gone.
        var total = inWindow.filter { $0.isTransfer && $0.transferToID == nil }.reduce(0) { $0 - $1.amount }
        var perBudget: [BudgetSpend] = []
        for budget in budgets {
            let id = budget.id
            if budget.isFull {
                total += income.filter { $0.budgetID == id && $0.countsTowardSpending }.reduce(0) { $0 + $1.amount }
            } else {
                total += budget.amount * Double(budget.periodRule.starts(in: window).count)
            }
            let spent = expenses.filter { $0.budgetID == id }.reduce(0) { $0 + $1.counted }
            if spent > 0 { perBudget.append(BudgetSpend(budget: budget, amount: spent)) }
        }

        var upcoming = 0.0
        var expected = 0.0
        var spendableExpected = 0.0
        for occurrence in countedOccurrences(in: window) where !occurrence.item.isTransfer {
            let item = occurrence.item
            let remaining = max(0, expectedAmount(item, on: occurrence.date) - paidSoFar(item, on: occurrence.date))
            if item.isIncome {
                guard item.countsTowardSpending else { continue }
                expected += remaining
                // Only the shares going to Full budgets will add to what can be spent.
                for budget in budgets where budget.isFull {
                    let share = share(of: item, for: budget)
                    guard share > 0 else { continue }
                    spendableExpected += item.isSplit
                        ? max(0, expectedAmount(item, on: occurrence.date) * share - paidSoFar(item, on: occurrence.date, budget: budget))
                        : remaining
                }
            } else if item.includeInEstimate {
                upcoming += remaining
            }
        }
        for entry in estimatedIncome where entry.countsTowardSpending && window.containsHalfOpen(entry.date) {
            expected += entry.amount
            if entry.budget?.isFull == true { spendableExpected += entry.amount }
        }
        upcoming += plannedSavings(in: window).reduce(0) { $0 + $1.amount }

        let overview = OverviewSnapshot(
            window: window,
            totalBudget: total,
            spent: expenses.reduce(0) { $0 + $1.counted },
            incomeTotal: income.reduce(0) { $0 + $1.amount },
            upcoming: upcoming,
            expectedIncome: expected,
            spendableExpectedIncome: spendableExpected,
            budgets: perBudget,
            categories: breakdown(expenses)
        )
        cache.overviews[key] = overview
        return overview
    }

    /// A category limit for one period, plus anything carried over from earlier periods
    /// when that category's rollover is on.
    func categoryAllowance(_ limit: CategoryLimit, budget: Budget, period: DateInterval) -> (total: Double, carry: Double) {
        let amount = limit.amount
        guard limit.rollover, let category = limit.category else { return (amount, 0) }
        let key = "\(limit.id.uuidString)|\(period.start.timeIntervalSinceReferenceDate)"
        if let cached = cache.allowances[key] { return cached }
        let rule = budget.periodRule
        let categoryID = category.id
        let own = budgetRows(budget)
        // One pass over the budget's rows, like rollover for the whole budget.
        var index = 0
        var carry = 0.0
        var from = limit.rolloverStart ?? period.start
        if let keptFrom = limit.rolloverKeptFrom, period.start >= keptFrom {
            carry = limit.rolloverKept
            from = keptFrom
        }
        var current = rule.interval(containing: from)
        while index < own.count && own[index].date < current.start { index += 1 }
        var guardCount = 0
        while current.start < period.start && guardCount < Self.maxRolloverPeriods {
            var spent = 0.0
            while index < own.count && own[index].date < current.end {
                let row = own[index]
                if row.isExpense && !row.isSavings && row.categoryID == categoryID { spent += row.counted }
                index += 1
            }
            carry = amount + carry - spent
            current = rule.interval(containing: current.end)
            guardCount += 1
        }
        let result = (amount + carry, carry)
        cache.allowances[key] = result
        return result
    }

    // MARK: - Keeping rollover through a change

    /// What has rolled over in a budget so far, worked out with its settings as they are now (before a change), as of
    /// `newStart`: the start of the current period under the new settings. Saved as `rolloverKept` so a new limit, type
    /// or period length only applies from then on.
    ///
    /// When the new current period starts later than the old one, the part of the old period before it is settled with
    /// the old settings (a Basic budget gets that part's share of its limit). When it starts earlier, that stretch was
    /// already settled in an earlier period, so it's taken back out; otherwise it would count twice.
    func rolloverToKeep(for budget: Budget, newStart: Date) -> Double {
        let current = currentPeriod(of: budget)
        var kept = carry(for: budget, into: current)
        let effect: (DateInterval) -> Double = { window in
            var total = 0.0
            if !budget.isFull { total += prorated(budget.amount, rule: budget.periodRule, over: window) }
            for row in rows(for: budget, in: window) {
                if row.isIncome {
                    if budget.isFull && row.countsTowardSpending { total += row.amount }
                } else if row.isTransfer {
                    total += row.transferEffect(on: budget.id)
                } else if row.isExpense {
                    total -= row.counted
                }
            }
            return total
        }
        if newStart > current.start {
            kept += effect(DateInterval(start: current.start, end: newStart))
        } else if newStart < current.start {
            let settledFrom = rolloverSegmentStart(rule: budget.periodRule, kept: budget.rolloverKeptFrom,
                                                   start: budget.rolloverStart ?? budget.createdAt, before: current)
            if settledFrom < current.start {
                kept -= effect(DateInterval(start: max(newStart, settledFrom), end: current.start))
            }
        }
        return Money.cents(kept)
    }

    /// Like `rolloverToKeep(for:newStart:)`, for a category limit's own rollover.
    func rolloverToKeep(for limit: CategoryLimit, budget: Budget, newStart: Date) -> Double {
        guard let category = limit.category else { return 0 }
        let current = currentPeriod(of: budget)
        var kept = categoryAllowance(limit, budget: budget, period: current).carry
        let effect: (DateInterval) -> Double = { window in
            let spent = rows(for: budget, in: window)
                .filter { $0.isExpense && !$0.isSavings && $0.categoryID == category.id }
                .reduce(0) { $0 + $1.counted }
            return prorated(limit.amount, rule: budget.periodRule, over: window) - spent
        }
        if newStart > current.start {
            kept += effect(DateInterval(start: current.start, end: newStart))
        } else if newStart < current.start, let start = limit.rolloverStart {
            let settledFrom = rolloverSegmentStart(rule: budget.periodRule, kept: limit.rolloverKeptFrom, start: start, before: current)
            if settledFrom < current.start {
                kept -= effect(DateInterval(start: max(newStart, settledFrom), end: current.start))
            }
        }
        return Money.cents(kept)
    }

    /// Where the rollover that reaches `period` started adding up.
    private func rolloverSegmentStart(rule: PeriodRule, kept: Date?, start: Date, before period: DateInterval) -> Date {
        if let kept, period.start >= kept { return rule.interval(containing: kept).start }
        return rule.interval(containing: start).start
    }

    /// A per-period amount spread over part of one or more periods, by how much of each period the window covers.
    private func prorated(_ amount: Double, rule: PeriodRule, over window: DateInterval) -> Double {
        guard window.duration > 0 else { return 0 }
        return rule.intervals(overlapping: window).reduce(0) { total, period in
            let overlap = period.intersection(with: window)?.duration ?? 0
            return total + (period.duration > 0 ? amount * overlap / period.duration : 0)
        }
    }

    /// How much of a category's limit has been used in a budget's period.
    func spent(in category: Category, budget: Budget, period: DateInterval) -> Double {
        let categoryID = category.id
        return rows(for: budget, in: period)
            .filter { $0.isExpense && !$0.isSavings && $0.categoryID == categoryID }
            .reduce(0) { $0 + $1.counted }
    }
}

// MARK: - Wishlist

extension Ledger {
    /// Money set aside for an item so far (contributions minus anything returned or used).
    func saved(_ item: WishlistItem) -> Double {
        savedByItem[item.id] ?? 0
    }

    func remaining(_ item: WishlistItem) -> Double {
        max(0, item.totalPrice - saved(item))
    }

    func progress(_ item: WishlistItem) -> Double {
        item.totalPrice > 0 ? min(1, saved(item) / item.totalPrice) : 0
    }

    /// Items still wanted (not bought yet).
    var openWishlist: [WishlistItem] { wishlist.filter { !$0.isBought } }

    /// Whether scheduled saving is running for an item.
    func isSaving(_ item: WishlistItem) -> Bool {
        item.savingMode.isScheduled && !item.paused && !item.isBought
    }

    /// Scheduled due dates inside `window` (never before saving was turned on).
    func savingDates(_ item: WishlistItem, in window: DateInterval) -> [Date] {
        guard isSaving(item), let budget = item.budget else { return [] }
        let dates: [Date]
        switch item.savingMode {
        case .everyPeriod, .byDate:
            dates = budget.periodRule.starts(in: window)
        case .everyPaycheck:
            guard let paycheck = items.first(where: { $0.id == item.paycheckID }) else { return [] }
            dates = paycheck.recurrence.occurrences(in: window, budgetRule: paycheck.budget?.periodRule)
        case .off, .manual:
            dates = []
        }
        return dates.filter { $0 > item.savingStart }
    }

    /// How much one contribution should be, given what's still needed.
    func contributionAmount(_ item: WishlistItem, on date: Date, remaining: Double) -> Double {
        guard remaining > 0.004 else { return 0 }
        if item.savingMode == .byDate, let budget = item.budget, let target = item.targetDate {
            // Spread what's left evenly over the periods that start between now and the target date.
            let end = max(Calendar.current.startOfDay(for: target).addingTimeInterval(1), date.addingTimeInterval(1))
            let left = max(1, budget.periodRule.starts(in: DateInterval(start: date, end: end)).count)
            return min(remaining, ((remaining / Double(left)) * 100).rounded(.up) / 100)
        }
        return min(remaining, item.contribution)
    }

    /// Scheduled contributions that haven't been added yet, within `window`, with their expected amounts.
    func plannedSavings(in window: DateInterval) -> [PlannedSaving] {
        wishlist.flatMap { plannedSavings(for: $0, in: window) }
            .sorted { $0.date < $1.date }
    }

    /// One item's scheduled contributions that haven't been added yet, within `window`.
    func plannedSavings(for item: WishlistItem, in window: DateInterval) -> [PlannedSaving] {
        guard isSaving(item) else { return [] }
        let watermark = item.lastSavedThrough ?? item.savingStart
        guard window.end > watermark else { return [] }
        let span = DateInterval(start: watermark.addingTimeInterval(1), end: max(window.end, watermark.addingTimeInterval(2)))
        var left = remaining(item)
        var result: [PlannedSaving] = []
        for date in savingDates(item, in: span) {
            let amount = contributionAmount(item, on: date, remaining: left)
            guard amount > 0.004 else { break }
            left -= amount
            if window.containsHalfOpen(date) { result.append(PlannedSaving(item: item, date: date, amount: amount)) }
        }
        return result
    }

    /// When the goal should be reached: the target date for "by a date", a projection for schedules,
    /// and nil when saving by hand or not saving.
    func estimatedFinish(_ item: WishlistItem) -> Date? {
        if remaining(item) < 0.005 { return nil }
        guard isSaving(item) else { return nil }
        if item.savingMode == .byDate, let target = item.targetDate { return target }
        let horizon = DateInterval(start: now, end: now.addingTimeInterval(10 * 366 * 24 * 3600))
        var left = remaining(item)
        for planned in plannedSavings(for: item, in: horizon) {
            left -= planned.amount
            if left < 0.005 { return planned.date }
        }
        return nil
    }

    /// What "left to spend" would become if the item were bought today.
    func leftAfterBuying(_ item: WishlistItem) -> (before: Double, after: Double)? {
        guard let budget = item.budget else { return nil }
        let snapshot = snapshot(for: budget)
        let fromBudget = max(0, item.totalPrice - saved(item))
        return (snapshot.remaining, snapshot.remaining - fromBudget)
    }
}

// MARK: - No-spend streaks

/// A run of days in a row without spending that counts.
struct Streak: Equatable {
    let start: Date
    /// The last clean day (start of day).
    let end: Date
    var length: Int { (Calendar.current.dateComponents([.day], from: start, to: end).day ?? 0) + 1 }
}

struct StreakSummary {
    /// Today included when nothing that counts has been bought today. 0 after a counting purchase today.
    let current: Int
    let currentStart: Date?
    let longest: Streak?
    /// The most recent streak (2+ days) that has ended, and the purchase that ended it.
    let lastEnded: Streak?
    let endedBy: Entry?
    /// The last 30 days, oldest first: nil before the app was first used, true for a clean day.
    let recentDays: [(day: Date, clean: Bool?)]
}

extension Ledger {
    /// Everyday purchases break a streak. Bills, money owed, wishlist savings, income, transfers and anything excluded don't.
    func breaksStreak(_ row: LedgerRow, rules: StreakRules) -> Bool {
        guard row.isExpense, !row.isSavings, row.recurringID == nil, row.counted > 0.004 else { return false }
        if rules.excludedBudgets.contains(row.budgetID) { return false }
        if let categoryID = row.categoryID {
            if rules.excludedCategories.contains(categoryID) { return false }
            if let item = row.itemName, rules.excludedItems.contains(StreakRules.itemKey(categoryID: categoryID, item: item)) { return false }
        }
        return true
    }

    /// The first day the app was used: the earliest budget or entry.
    var firstDay: Date {
        let dates = budgets.map(\.createdAt) + (rows.first.map { [$0.date] } ?? [])
        return cal.startOfDay(for: dates.min() ?? now)
    }

    /// Days with purchases that break a streak, and every run of clean days (finished ones, plus the one
    /// still going today, if any).
    private func streakData(rules: StreakRules) -> (breakers: [Date: [Entry]], runs: [Streak], current: Streak?) {
        let today = cal.startOfDay(for: now)
        let first = min(firstDay, today)
        var breakers: [Date: [Entry]] = [:]
        for row in rows where row.date <= now && breaksStreak(row, rules: rules) {
            breakers[cal.startOfDay(for: row.date), default: []].append(row.entry)
        }
        // Walk day by day, collecting runs of clean days.
        var runs: [Streak] = []
        var runStart: Date?
        var day = first
        while day <= today {
            if breakers[day] == nil {
                if runStart == nil { runStart = day }
            } else if let start = runStart {
                runs.append(Streak(start: start, end: cal.date(byAdding: .day, value: -1, to: day)!))
                runStart = nil
            }
            day = cal.date(byAdding: .day, value: 1, to: day)!
        }
        return (breakers, runs, runStart.map { Streak(start: $0, end: today) })
    }

    /// Every streak (2+ days), oldest first, including the one still going.
    func streakRuns(rules: StreakRules) -> [Streak] {
        computeStreaks(rules: rules).runs
    }

    func streakSummary(rules: StreakRules) -> StreakSummary {
        computeStreaks(rules: rules).summary
    }

    private func computeStreaks(rules: StreakRules) -> (summary: StreakSummary, runs: [Streak]) {
        if let cached = cache.streaks[rules] { return cached }
        let today = cal.startOfDay(for: now)
        let first = min(firstDay, today)
        let (breakers, runs, currentRun) = streakData(rules: rules)

        let all = runs + (currentRun.map { [$0] } ?? [])
        let longest = all.filter { $0.length >= 2 }.max { $0.length < $1.length }
        let lastEnded = runs.last { $0.length >= 2 }
        let endedBy = lastEnded.flatMap { run in
            breakers[cal.date(byAdding: .day, value: 1, to: run.end)!]?.min { $0.date < $1.date }
        }
        let recent = (0..<30).reversed().map { back -> (day: Date, clean: Bool?) in
            let d = cal.date(byAdding: .day, value: -back, to: today)!
            return (d, d < first ? nil : breakers[d] == nil)
        }
        let summary = StreakSummary(
            current: currentRun?.length ?? 0,
            currentStart: currentRun?.start,
            longest: longest,
            lastEnded: lastEnded,
            endedBy: endedBy,
            recentDays: recent
        )
        let result = (summary, all.filter { $0.length >= 2 })
        cache.streaks[rules] = result
        return result
    }
}

// MARK: - Shopping trips

extension Ledger {
    /// Purchases logged during a trip (by when they were logged), in its budget and category.
    /// Bills (automatic or checked off) and wishlist savings aren't shopping, so they don't count.
    func tripEntries(_ trip: ShoppingTrip) -> [Entry] {
        guard let budget = trip.budget else { return [] }
        let window = DateInterval(start: trip.startedAt, end: max(trip.startedAt, trip.endedAt ?? now))
        let categoryID = trip.activeCategory?.id
        return budgetRows(budget).filter { row in
            row.isExpense && !row.isSavings && row.recurringID == nil
                && row.createdAt >= window.start && row.createdAt <= window.end
                && (categoryID == nil || row.categoryID == categoryID)
        }
        .sorted { $0.createdAt > $1.createdAt }
        .map(\.entry)
    }

    /// What was paid during the trip, like a receipt total. Wishlist items count at their full price
    /// here, even though only the unsaved part comes out of what's left (see `tripLeft`).
    func tripSpent(_ trip: ShoppingTrip) -> Double {
        tripEntries(trip).reduce(0) { $0 + $1.amount }
    }

    /// The category limit a trip follows, if it's limited to a category that has one.
    func tripLimit(_ trip: ShoppingTrip) -> CategoryLimit? {
        guard let budget = trip.budget, let category = trip.activeCategory else { return nil }
        return budget.limit(for: category)
    }

    /// What's left in the trip's category (its limit, with rollover, minus this period's spending).
    func tripCategoryLeft(_ trip: ShoppingTrip) -> Double? {
        guard let budget = trip.budget, let limit = tripLimit(trip), let category = trip.activeCategory else { return nil }
        let period = currentPeriod(of: budget)
        return categoryAllowance(limit, budget: budget, period: period).total - spent(in: category, budget: budget, period: period)
    }

    /// What's left in the trip's budget as a whole.
    func tripBudgetLeft(_ trip: ShoppingTrip) -> Double {
        guard let budget = trip.budget else { return 0 }
        return snapshot(for: budget).remaining
    }

    /// What's left right now. For a category trip it's whichever is smaller: the category's limit or the
    /// whole budget, because staying under a category limit doesn't help if the budget itself runs out.
    func tripLeft(_ trip: ShoppingTrip) -> Double {
        let budgetLeft = tripBudgetLeft(trip)
        guard let categoryLeft = tripCategoryLeft(trip) else { return budgetLeft }
        return min(categoryLeft, budgetLeft)
    }

    /// True when a category trip is held back by the budget's total rather than the category's limit.
    func tripLimitedByBudget(_ trip: ShoppingTrip) -> Bool {
        guard let categoryLeft = tripCategoryLeft(trip) else { return false }
        return tripBudgetLeft(trip) < categoryLeft
    }

    /// "Left in Shopping", or "Left to spend" when the whole budget is the tighter limit.
    func tripLeftLabel(_ trip: ShoppingTrip) -> String {
        if let category = trip.activeCategory, tripLimit(trip) != nil, !tripLimitedByBudget(trip) {
            return "Left in \(category.name)"
        }
        return "Left to spend"
    }
}

// MARK: - Recaps

/// One line in a recap: a category's everyday spending (or wishlist savings), compared with the period before.
struct RecapLine: Identifiable {
    let category: Category?
    var isSavings = false
    let amount: Double
    /// The same spending in the period before. nil when there's nothing to compare with (the budget is newer).
    let before: Double?
    var id: String { isSavings ? "savings" : (category?.id.uuidString ?? "other") }
    var change: Double? { before.map { amount - $0 } }
}

/// A look back at one finished period: what came in, what went out, and where it went.
struct BudgetRecap {
    let snapshot: BudgetSnapshot
    let previous: DateInterval
    /// Bills, subscriptions and money owed paid this period. They're fixed, so they're shown on their own.
    let bills: Double
    let billsBefore: Double?
    /// Everyday spending by category, largest first.
    let lines: [RecapLine]

    var period: DateInterval { snapshot.period }
    /// The category that grew the most since the period before, if any did.
    var biggestIncrease: RecapLine? {
        lines.filter { ($0.change ?? 0) > 0.5 }.max { ($0.change ?? 0) < ($1.change ?? 0) }
    }
}

extension Ledger {
    /// The period just before `period` in a budget.
    func previousPeriod(of budget: Budget, before period: DateInterval) -> DateInterval {
        budget.periodRule.interval(containing: period.start.addingTimeInterval(-1))
    }

    /// Bills and money owed (anything paid for a bill or debt) vs everyday spending.
    func isBillPayment(_ row: LedgerRow) -> Bool { row.recurringID != nil && !row.isSavings }

    func recap(for budget: Budget, period: DateInterval) -> BudgetRecap {
        let snapshot = snapshot(for: budget, period: period)
        let previous = previousPeriod(of: budget, before: period)
        let parts = recapParts(now: rows(for: budget, in: period), before: rows(for: budget, in: previous))
        return BudgetRecap(snapshot: snapshot, previous: previous, bills: parts.bills, billsBefore: parts.billsBefore, lines: parts.lines)
    }

    /// Bills on their own, then everyday spending by category, each compared with the rows from the time before.
    /// There's only a comparison when something (other than wishlist savings) was logged back then.
    func recapParts<A: Sequence, B: Sequence>(now: A, before: B) -> (bills: Double, billsBefore: Double?, lines: [RecapLine])
        where A.Element == LedgerRow, B.Element == LedgerRow {
        let previous = Array(before)
        let comparable = previous.contains { !$0.isSavings }
        let spending = now.filter(\.isExpense)
        let earlier = comparable ? previous.filter(\.isExpense) : []
        let everydayBefore = breakdown(earlier.filter { !isBillPayment($0) })
        let beforeByID = Dictionary(everydayBefore.map { ($0.id, $0.amount) }, uniquingKeysWith: +)
        let lines = breakdown(spending.filter { !isBillPayment($0) }).map { spend in
            RecapLine(category: spend.category, isSavings: spend.isSavings, amount: spend.amount,
                      before: comparable ? (beforeByID[spend.id] ?? 0) : nil)
        }
        let bills = spending.filter(isBillPayment).reduce(0) { $0 + $1.counted }
        let billsBefore = comparable ? earlier.filter(isBillPayment).reduce(0) { $0 + $1.counted } : nil
        return (bills, billsBefore, lines)
    }

    /// Everyday purchases in one recap line (or bill payments, with `bills`), largest first.
    /// With no budget, every budget's entries count.
    func recapEntries(for budget: Budget?, period: DateInterval, lineID: String? = nil, bills: Bool = false) -> [Entry] {
        (budget.map { rows(for: $0, in: period) } ?? rows(rows, in: period))
            .filter { row in
                guard row.isExpense else { return false }
                if bills { return isBillPayment(row) }
                guard !isBillPayment(row) else { return false }
                let id = row.isSavings ? "savings" : (row.categoryID?.uuidString ?? "other")
                return id == lineID
            }
            .sorted { $0.counted > $1.counted }
            .map(\.entry)
    }

    /// For the first few days of a new period, last period's recap is offered on the budget's page.
    func recapReady(for budget: Budget, days: Int = 3) -> DateInterval? {
        let current = currentPeriod(of: budget)
        guard let cutoff = cal.date(byAdding: .day, value: days, to: current.start), now < cutoff else { return nil }
        let previous = previousPeriod(of: budget, before: current)
        guard !rows(for: budget, in: previous).isEmpty else { return nil }
        return previous
    }
}

extension DateInterval {
    /// "October" for a calendar month, otherwise like "Oct 1 – Oct 14".
    var recapName: String {
        let cal = Calendar.current
        if let month = cal.dateInterval(of: .month, for: start), month.start == start, month.end == end {
            let sameYear = cal.isDate(start, equalTo: .now, toGranularity: .year)
            return start.formatted(sameYear ? .dateTime.month(.wide) : .dateTime.month(.wide).year())
        }
        let last = end.addingTimeInterval(-1)
        let sameYear = cal.isDate(start, equalTo: last, toGranularity: .year)
        let style: Date.FormatStyle = sameYear ? .dateTime.month(.abbreviated).day() : .dateTime.month(.abbreviated).day().year()
        return "\(start.formatted(style)) – \(last.formatted(style))"
    }
}

extension DateInterval {
    /// Start included, end excluded, so a moment never belongs to two back-to-back periods.
    func containsHalfOpen(_ date: Date) -> Bool {
        date >= start && date < end
    }
}
