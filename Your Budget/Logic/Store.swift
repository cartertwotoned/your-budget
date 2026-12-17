import Foundation
import SwiftData

/// Changes to the user's data that need more than a single property edit.
enum Store {
    /// Adds automatic bills and paychecks that are due, clears expired Recently Deleted items,
    /// saves, and refreshes scheduled notifications. Safe to call often.
    /// The full check, run when the app opens or comes back: everything `save` does, plus clearing out
    /// expired Recently Deleted items.
    static func refresh(_ context: ModelContext, now: Date = .now) {
        mergeDuplicateCategories(context)
        postDue(context, now: now)
        purgeExpired(context, now: now)
        try? context.save()
        scheduleFollowUps(context)
    }

    /// Saves after a change. Only what has to happen right away runs here; notifications and the
    /// Live Activity are updated a moment later (see `scheduleFollowUps`), so buttons respond instantly.
    /// `now` is only set by tests, so their results don't depend on today's date.
    static func save(_ context: ModelContext, now: Date = .now) {
        try? context.save()
        postDue(context, now: now)
        try? context.save()
        scheduleFollowUps(context)
    }

    /// Automatic bills and paychecks, wishlist savings and trips that came due.
    private static func postDue(_ context: ModelContext, now: Date) {
        postAutomatic(context, now: now)
        postWishlistSavings(context, now: now)
        endStaleTrips(context, now: now)
    }

    /// Set by the app to keep things outside the database (like the shopping trip Live Activity) in step.
    static var afterRefresh: ((ModelContext) -> Void)?

    private static var followUpPending = false

    /// Rebuilding notifications and updating the Live Activity take a little while, so they run just after
    /// the tap instead of during it. Several changes in a row are combined into one update.
    static func scheduleFollowUps(_ context: ModelContext) {
        guard !followUpPending else { return }
        followUpPending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            guard followUpPending else { return }
            runFollowUps(context)
        }
    }

    /// Runs any waiting follow-ups now. Shortcuts call this, since the app may be suspended right after.
    static func flushFollowUps(_ context: ModelContext) {
        runFollowUps(context)
    }

    private static func runFollowUps(_ context: ModelContext) {
        followUpPending = false
        Notifications.reschedule(context)
        if SpendingAlerts.isOn { SpendingAlerts.check(ledger(context)) }
        afterRefresh?(context)
    }

    // MARK: - Automatic items

    /// Creates entries for automatic occurrences whose date has arrived.
    static func postAutomatic(_ context: ModelContext, now: Date = .now) {
        let items = (try? context.fetch(FetchDescriptor<RecurringItem>())) ?? []
        let budgets = ((try? context.fetch(FetchDescriptor<Budget>())) ?? []).filter { !$0.isTrashed }
        for item in items where item.isAutomatic && !item.isVariable && !item.isTrashed {
            guard let budget = item.budget, !budget.isTrashed else { continue }
            // Transfers wait while the budget they go to is deleted (and catch up if it's restored).
            if item.isTransfer && (item.transferTo?.isTrashed ?? true) { continue }
            let from = item.lastPostedThrough ?? startOfPosting(for: item)
            guard from < now else { continue }
            let window = DateInterval(start: from.addingTimeInterval(1), end: now.addingTimeInterval(1))
            let alreadyLinked = Set((item.entries ?? []).filter { !$0.isTrashed }.compactMap(\.occurrenceDate).map { Calendar.current.startOfDay(for: $0) })
            let due = item.recurrence.occurrences(in: window, budgetRule: budget.periodRule).filter { $0 <= now }
            // Nothing due since last time: leave the item untouched. Changing it anyway would be saved (and, with
            // iCloud sync, uploaded) on every refresh for no reason.
            guard !due.isEmpty else { continue }
            for date in due {
                if alreadyLinked.contains(date) { continue }
                for (target, amount) in splitAmounts(item.amount, targets(for: item, budgets: budgets), main: budget) {
                    let entry = Entry(kind: item.kind, amount: amount, date: date, budget: target)
                    applyTax(to: entry, item: item)
                    entry.category = item.category
                    entry.itemName = item.itemName
                    entry.person = item.person
                    entry.countsTowardSpending = item.countsTowardSpending
                    entry.transferTo = item.isTransfer ? item.transferTo : nil
                    entry.recurringItem = item
                    entry.occurrenceDate = date
                    context.insert(entry)
                }
            }
            item.lastPostedThrough = now
        }
    }

    /// New automatic items start counting from the beginning of the budget's current period,
    /// so adding a years-old subscription doesn't fill your history with past charges.
    static func startOfPosting(for item: RecurringItem, now: Date = .now) -> Date {
        let periodStart = item.budget?.currentPeriod(now: now).start ?? Calendar.current.startOfDay(for: now)
        return periodStart.addingTimeInterval(-1)
    }

    /// Which budgets an item's money goes to, and what share of it each gets.
    static func targets(for item: RecurringItem, budgets: [Budget]) -> [(Budget, Double)] {
        let split = item.split
        if split.isEmpty { return item.budget.map { [($0, 1)] } ?? [] }
        var result: [(Budget, Double)] = []
        var missing = 0.0
        for (id, percent) in split where percent > 0 {
            if let budget = budgets.first(where: { $0.id == id }) {
                result.append((budget, percent / 100))
            } else {
                missing += percent / 100
            }
        }
        // A share whose budget was deleted goes to the main budget instead of disappearing.
        if missing > 0, let main = item.budget {
            if let index = result.firstIndex(where: { $0.0.id == main.id }) {
                result[index].1 += missing
            } else {
                result.append((main, missing))
            }
        }
        return result
    }

    /// Moves money from one budget to another. It isn't spending or income: it lowers what's left in
    /// `from` and raises it in `to` (for a Basic budget, it raises that period's limit).
    @discardableResult
    static func transfer(_ amount: Double, from: Budget, to: Budget, date: Date = .now, note: String = "", context: ModelContext) -> Entry? {
        guard amount > 0, from.id != to.id else { return nil }
        let entry = Entry(kind: .transfer, amount: amount, date: date, budget: from)
        entry.transferTo = to
        entry.note = note.trimmingCharacters(in: .whitespaces)
        context.insert(entry)
        return entry
    }

    /// Sets up one-time money owed, in either direction. Used by the app's editor and by Shortcuts, so both
    /// follow the same rules: it stays on the check-off list until paid. With `countsTowardSpending` off, it's only
    /// tracked: money owed to you doesn't add to spending money when it arrives (Full budgets; Basic budgets never add
    /// income to the limit), and money you owe doesn't come out of it when you pay, or show in "Estimated" before then.
    static func configureMoneyOwed(_ item: RecurringItem, owedToMe: Bool, amount: Double, reason: String, dueDate: Date,
                                   budget: Budget, person: Person?, otherName: String?, countsTowardSpending: Bool, remindersOn: Bool) {
        let trimmedReason = reason.trimmingCharacters(in: .whitespaces)
        item.kind = owedToMe ? .income : .expense
        item.name = trimmedReason.isEmpty ? (owedToMe ? "Money owed to you" : "Money you owe") : trimmedReason
        item.amount = amount
        item.frequency = .once
        item.startDate = Calendar.current.startOfDay(for: dueDate)
        item.isAutomatic = false
        item.isVariable = false
        item.countsTowardSpending = owedToMe ? (budget.isFull ? countsTowardSpending : true) : countsTowardSpending
        item.includeInEstimate = owedToMe || countsTowardSpending
        item.remindersOn = remindersOn
        item.budget = budget
        item.person = person
        item.otherPartyName = otherName
    }

    /// A split's shares as real money: each rounded to the cent, with any cent left over going to the main
    /// budget, so the shares always add up to exactly the total. A single budget gets the total as is.
    static func splitAmounts(_ total: Double, _ targets: [(Budget, Double)], main: Budget?) -> [(Budget, Double)] {
        guard targets.count > 1 else { return targets.map { ($0.0, total * $0.1) } }
        var result = targets.map { ($0.0, Money.cents(total * $0.1)) }
        let leftover = Money.cents(total - result.reduce(0) { $0 + $1.1 })
        if abs(leftover) > 0.0001 {
            let index = result.firstIndex { $0.0.id == main?.id } ?? 0
            result[index].1 = Money.cents(result[index].1 + leftover)
        }
        return result
    }

    // MARK: - Budget settings

    /// Applies a budget's type, limit, periods and rollover. Used by the budget editor.
    ///
    /// With rollover staying on, a change to the limit, type or periods only applies from the current period on: what had
    /// rolled over until now is worked out with the old settings and kept (`rolloverKept`). Otherwise raising the limit
    /// would hand out the raise again for every past period (and lowering it would take money back the same way).
    /// Category limits that roll over keep theirs the same way when the periods change.
    static func updateBudget(_ budget: Budget, type: BudgetType, amount: Double, rule: PeriodRule, rollover: Bool,
                             context: ModelContext, now: Date = .now) {
        let oldRule = budget.periodRule
        let newStart = rule.interval(containing: now).start
        let isExisting = budget.modelContext != nil
        let mathChanges = budget.type != type || oldRule != rule || (type == .basic && abs(budget.amount - amount) > 0.0001)
        var keptBudget: Double?
        var keptLimits: [(CategoryLimit, Double)] = []
        if isExisting {
            try? context.save()
            let ledger = ledger(context, now: now)
            if budget.rollover && rollover && mathChanges {
                keptBudget = ledger.rolloverToKeep(for: budget, newStart: newStart)
            }
            if oldRule != rule {
                for limit in budget.limits ?? [] where limit.rollover {
                    keptLimits.append((limit, ledger.rolloverToKeep(for: limit, budget: budget, newStart: newStart)))
                }
            }
        }

        budget.type = type
        if type == .basic { budget.amount = amount }
        budget.periodRule = rule
        if isExisting && oldRule != rule {
            // Bills due "once each budget period" follow the new periods, keeping what's already checked off.
            for item in budget.recurringItems ?? [] where !item.isTrashed && item.frequency == .oncePerPeriod {
                relinkPayments(item, previousPeriods: oldRule, context: context, now: now)
            }
        }
        if rollover && !budget.rollover {
            // Leftovers build up from the period rollover is turned on in, not from when the budget was made.
            budget.rolloverStart = newStart
            budget.rolloverKept = 0
            budget.rolloverKeptFrom = nil
        } else if !rollover {
            budget.rolloverStart = nil
            budget.rolloverKept = 0
            budget.rolloverKeptFrom = nil
        } else if let keptBudget {
            budget.rolloverKept = keptBudget
            budget.rolloverKeptFrom = newStart
        }
        budget.rollover = rollover
        for (limit, kept) in keptLimits {
            limit.rolloverKept = kept
            limit.rolloverKeptFrom = newStart
        }
    }

    /// Sets a category limit's amount and rollover (`limit` is new or already in the budget). Like `updateBudget`, a new
    /// amount with rollover staying on only applies from the current period on; what rolled over so far is kept.
    static func updateCategoryLimit(_ limit: CategoryLimit, amount: Double, rollover: Bool, ledger: Ledger, now: Date = .now) {
        guard let budget = limit.budget else { return }
        let periodStart = budget.periodRule.interval(containing: now).start
        if limit.rollover && rollover && abs(limit.amount - amount) > 0.0001 {
            limit.rolloverKept = ledger.rolloverToKeep(for: limit, budget: budget, newStart: periodStart)
            limit.rolloverKeptFrom = periodStart
        }
        limit.amount = amount
        // Leftovers start building up from the period rollover is turned on in.
        if rollover && !limit.rollover || !rollover {
            limit.rolloverStart = rollover ? periodStart : nil
            limit.rolloverKept = 0
            limit.rolloverKeptFrom = nil
        }
        limit.rollover = rollover
    }

    /// Logs what a Full budget starts with, as income named "Starting balance".
    static func addStartingBalance(_ amount: Double?, to budget: Budget, context: ModelContext) {
        guard let amount, amount > 0 else { return }
        let entry = Entry(kind: .income, amount: amount, date: .now, budget: budget)
        entry.note = "Starting balance"
        context.insert(entry)
    }

    /// Bills set to add tax get the current rate added to every charge.
    static func applyTax(to entry: Entry, item: RecurringItem) {
        guard item.addsTax, !item.isIncome, Tax.rate > 0 else { return }
        entry.taxRate = Tax.rate
        entry.preTaxAmount = entry.amount
        entry.amount = Tax.total(entry.amount, rate: Tax.rate)
    }

    /// After a bill or income's schedule changes, moves payments (and estimates) made for old due dates
    /// onto the new due date in the same budget period, so nothing is asked for, charged, or owed twice.
    /// Payments with no matching new due date in their period are left as they are (they still happened).
    /// `previousPeriods` is the budget's old period rule, when that's what changed: then "once each budget
    /// period" payments move to the new period that overlaps their old period the most.
    static func relinkPayments(_ item: RecurringItem, previousPeriods: PeriodRule? = nil, context: ModelContext, now: Date = .now) {
        let cal = Calendar.current
        let rule = item.budget?.periodRule
        let recurrence = item.recurrence
        let payments = (item.entries ?? []).filter { !$0.isTrashed && $0.occurrenceDate != nil }
        let estimates = item.estimates ?? []
        let oldDays = Set(payments.map { cal.startOfDay(for: $0.occurrenceDate!) } + estimates.map { cal.startOfDay(for: $0.occurrenceDate) })
        var taken = Set(oldDays.filter { recurrence.isDueDate($0, budgetRule: rule) })

        for old in oldDays.sorted() where !taken.contains(old) {
            let target: Date?
            if item.isOneTime {
                target = cal.startOfDay(for: item.startDate)
            } else if item.frequency == .oncePerPeriod, let rule, let previousPeriods {
                let oldPeriod = previousPeriods.interval(containing: old)
                let best = rule.intervals(overlapping: oldPeriod).max { a, b in
                    (a.intersection(with: oldPeriod)?.duration ?? 0) < (b.intersection(with: oldPeriod)?.duration ?? 0)
                }
                target = best.map(\.start).flatMap { recurrence.isDueDate($0, budgetRule: rule) && !taken.contains($0) ? $0 : nil }
            } else if let rule {
                target = recurrence.occurrences(in: rule.interval(containing: old), budgetRule: rule).first { !taken.contains($0) }
            } else {
                target = nil
            }
            guard let target else { continue }
            for payment in payments where cal.isDate(payment.occurrenceDate!, inSameDayAs: old) {
                payment.occurrenceDate = target
            }
            for estimate in estimates where cal.isDate(estimate.occurrenceDate, inSameDayAs: old) {
                if estimates.contains(where: { $0 !== estimate && cal.isDate($0.occurrenceDate, inSameDayAs: target) }) {
                    context.delete(estimate)
                } else {
                    estimate.occurrenceDate = target
                }
            }
            taken.insert(target)
        }
        // Estimates left on dates that are no longer due are dropped.
        for estimate in estimates where !estimate.isDeleted && !recurrence.isDueDate(estimate.occurrenceDate, budgetRule: rule) {
            context.delete(estimate)
        }
        if item.isAutomatic {
            // Look at this period again: due dates that moved earlier get charged, ones already paid don't.
            item.lastPostedThrough = startOfPosting(for: item, now: now)
        }
    }

    /// Records a check-off (or partial payment) for a bill or expected income.
    /// For bills that add tax, `amount` is before tax.
    static func checkOff(_ occurrence: Occurrence, amount: Double, date: Date, closes: Bool, context: ModelContext, now: Date = .now) {
        let item = occurrence.item
        let budgets = ((try? context.fetch(FetchDescriptor<Budget>())) ?? []).filter { !$0.isTrashed }
        for (target, share) in splitAmounts(amount, targets(for: item, budgets: budgets), main: item.budget) {
            let entry = Entry(kind: item.kind, amount: share, date: date, budget: target)
            applyTax(to: entry, item: item)
            entry.category = item.category
            entry.itemName = item.itemName
            entry.person = item.person
            entry.otherPartyName = item.otherPartyName
            entry.countsTowardSpending = item.countsTowardSpending
            entry.transferTo = item.isTransfer ? item.transferTo : nil
            entry.recurringItem = item
            entry.occurrenceDate = occurrence.date
            entry.closesOccurrence = closes
            context.insert(entry)
        }
        // The estimate has done its job once the real amount is in.
        if closes, let estimate = (item.estimates ?? []).first(where: { Calendar.current.isDate($0.occurrenceDate, inSameDayAs: occurrence.date) }) {
            context.delete(estimate)
        }
        save(context, now: now)
    }

    /// Saves (or clears, with nil) an estimate for one upcoming occurrence.
    static func setEstimate(_ amount: Double?, for occurrence: Occurrence, context: ModelContext, now: Date = .now) {
        let item = occurrence.item
        let existing = (item.estimates ?? []).first { Calendar.current.isDate($0.occurrenceDate, inSameDayAs: occurrence.date) }
        if let amount, amount > 0 {
            if let existing {
                existing.amount = amount
            } else {
                context.insert(OccurrenceEstimate(item: item, occurrenceDate: occurrence.date, amount: amount))
            }
        } else if let existing {
            context.delete(existing)
        }
        save(context, now: now)
    }

    // MARK: - Wishlist

    static func ledger(_ context: ModelContext, now: Date = .now) -> Ledger {
        Ledger(
            budgets: (try? context.fetch(FetchDescriptor<Budget>())) ?? [],
            entries: (try? context.fetch(FetchDescriptor<Entry>())) ?? [],
            items: (try? context.fetch(FetchDescriptor<RecurringItem>())) ?? [],
            estimates: (try? context.fetch(FetchDescriptor<OccurrenceEstimate>())) ?? [],
            wishlist: (try? context.fetch(FetchDescriptor<WishlistItem>())) ?? [],
            now: now
        )
    }

    /// Adds scheduled wishlist contributions that are due. Items saving on the same day in the same
    /// budget share one entry ("Saving for wishlist"), with each item's share recorded on it.
    static func postWishlistSavings(_ context: ModelContext, now: Date = .now) {
        // Quick check first (no entries needed): is any scheduled saving actually due?
        let wishlist = (try? context.fetch(FetchDescriptor<WishlistItem>())) ?? []
        guard wishlist.contains(where: { $0.savingMode.isScheduled && !$0.paused && !$0.isBought && !$0.isTrashed }) else { return }
        let light = Ledger(
            budgets: (try? context.fetch(FetchDescriptor<Budget>())) ?? [],
            entries: [],
            items: (try? context.fetch(FetchDescriptor<RecurringItem>())) ?? [],
            wishlist: wishlist,
            now: now
        )
        let anyDue = light.wishlist.contains { item in
            let watermark = item.lastSavedThrough ?? item.savingStart
            return watermark < now && !light.savingDates(item, in: DateInterval(start: watermark.addingTimeInterval(1), end: now.addingTimeInterval(1))).isEmpty
        }
        guard anyDue else {
            // Nothing due: leave the items untouched (see postAutomatic).
            return
        }
        let ledger = ledger(context, now: now)
        let due = ledger.wishlist.flatMap { item -> [PlannedSaving] in
            let watermark = item.lastSavedThrough ?? item.savingStart
            guard watermark < now else { return [] }
            return ledger.plannedSavings(in: DateInterval(start: watermark, end: now.addingTimeInterval(1)))
                .filter { $0.item.id == item.id && $0.date <= now }
        }
        let groups = Dictionary(grouping: due) { "\($0.item.budget?.id.uuidString ?? "")|\(Int($0.date.timeIntervalSince1970))" }
        for group in groups.values {
            guard let first = group.first, let budget = first.item.budget else { continue }
            let entry = Entry(kind: .expense, amount: group.reduce(0) { $0 + $1.amount }, date: first.date, budget: budget)
            entry.note = group.count == 1 ? "Saving for \(first.item.name)" : "Saving for wishlist"
            entry.wishlistAllocations = Dictionary(group.map { ($0.item.id, $0.amount) }, uniquingKeysWith: +)
            context.insert(entry)
        }
        let savedItems = Set(due.map(\.item.id))
        for item in ledger.wishlist where ledger.isSaving(item) && savedItems.contains(item.id) {
            item.lastSavedThrough = now
        }
        checkWishlistGoals(context, now: now)
    }

    /// Puts extra money toward an item right now.
    static func addToWishlistSavings(_ item: WishlistItem, amount: Double, context: ModelContext, now: Date = .now) {
        guard amount > 0, let budget = item.budget else { return }
        let entry = Entry(kind: .expense, amount: amount, date: now, budget: budget)
        entry.note = "Saving for \(item.name)"
        entry.wishlistAllocations = [item.id: amount]
        context.insert(entry)
        try? context.save()
        checkWishlistGoals(context, now: now)
        save(context, now: now)
    }

    /// Gives an item's savings (or part of them) back to its budget, in the current period.
    @discardableResult
    static func returnWishlistSavings(_ item: WishlistItem, amount: Double, context: ModelContext, now: Date = .now) -> Entry? {
        guard amount > 0.004, let budget = item.budget else { return nil }
        let entry = Entry(kind: .expense, amount: -amount, date: now, budget: budget)
        entry.note = "Returned from wishlist savings"
        entry.wishlistAllocations = [item.id: -amount]
        context.insert(entry)
        return entry
    }

    /// If savings now exceed the price (for example after lowering it), the extra goes back to the budget.
    static func returnWishlistExcess(_ item: WishlistItem, context: ModelContext, now: Date = .now) {
        try? context.save()
        let ledger = ledger(context, now: now)
        let extra = ledger.saved(item) - item.totalPrice
        if extra > 0.004 { returnWishlistSavings(item, amount: extra, context: context, now: now) }
    }

    /// Logs the purchase. Whatever was saved pays for part of it, so only the rest counts this period.
    /// `price` is before tax when the item adds tax.
    static func buyWishlistItem(_ item: WishlistItem, price: Double, date: Date = .now, context: ModelContext, now: Date = .now) {
        guard let budget = item.budget else { return }
        let ledger = ledger(context, now: date)
        let saved = max(0, ledger.saved(item))
        let rate = Tax.rate
        let total = item.addsTax && rate > 0 ? Tax.total(price, rate: rate) : price
        let used = min(saved, total)

        let entry = Entry(kind: .expense, amount: total, date: date, budget: budget)
        if item.addsTax && rate > 0 {
            entry.taxRate = rate
            entry.preTaxAmount = price
        }
        entry.note = item.name
        entry.category = item.activeCategory
        entry.itemName = item.itemName
        entry.savingsUsed = used
        entry.wishlistItemID = item.id
        if used > 0 { entry.wishlistAllocations = [item.id: -used] }
        context.insert(entry)
        if saved - used > 0.004 {
            returnWishlistSavings(item, amount: saved - used, context: context, now: date)
        }
        item.boughtAt = date
        item.purgeAfter = date.addingTimeInterval(longKeep)
        save(context, now: now)
    }

    /// Deleting an item returns its savings to the budget; restoring it takes them back.
    static func trashWishlistItem(_ item: WishlistItem, context: ModelContext, now: Date = .now) {
        let saved = ledger(context, now: now).saved(item)
        let returned = item.isBought ? nil : returnWishlistSavings(item, amount: saved, context: context, now: now)
        item.returnEntryID = returned?.id
        trashLong(item, now: now)
        save(context, now: now)
    }

    static func restoreWishlistItem(_ item: WishlistItem, context: ModelContext, now: Date = .now) {
        if let id = item.returnEntryID,
           let entry = ((try? context.fetch(FetchDescriptor<Entry>())) ?? []).first(where: { $0.id == id }) {
            context.delete(entry)
        }
        item.returnEntryID = nil
        restore(item)
        if item.isBought, let bought = item.boughtAt { item.purgeAfter = bought.addingTimeInterval(longKeep) }
        save(context, now: now)
    }

    /// Moves an item to another budget, taking what's been saved with it: it's returned to the old budget
    /// and set aside again in the new one, so neither budget is left out of step.
    static func moveWishlistItem(_ item: WishlistItem, to newBudget: Budget, context: ModelContext, now: Date = .now) {
        guard item.budget?.id != newBudget.id else { return }
        try? context.save()
        let saved = ledger(context, now: now).saved(item)
        if saved > 0.004 {
            let oldName = item.budget?.name ?? "another budget"
            returnWishlistSavings(item, amount: saved, context: context, now: now)
            item.budget = newBudget
            let entry = Entry(kind: .expense, amount: saved, date: now, budget: newBudget)
            entry.note = "Saving for \(item.name) (moved from \(oldName))"
            entry.wishlistAllocations = [item.id: saved]
            context.insert(entry)
        } else {
            item.budget = newBudget
        }
    }

    /// Lets people know when an item is fully saved for.
    static func checkWishlistGoals(_ context: ModelContext, now: Date = .now) {
        try? context.save()
        let ledger = ledger(context, now: now)
        for item in ledger.openWishlist where item.savingMode != .off {
            let reached = item.totalPrice > 0 && ledger.saved(item) >= item.totalPrice - 0.004
            if reached && !item.goalNotified {
                item.goalNotified = true
                Notifications.notifyNow(
                    id: "goal-\(item.id.uuidString)",
                    title: "You've saved enough for \(item.name)!",
                    body: "\(Money.format(item.totalPrice)) is set aside. Buy it from your wishlist whenever you're ready."
                )
            } else if !reached {
                item.goalNotified = false
            }
        }
    }

    // MARK: - Shopping trips

    static func activeTrip(_ context: ModelContext) -> ShoppingTrip? {
        ((try? context.fetch(FetchDescriptor<ShoppingTrip>())) ?? [])
            .first { $0.isActive && !$0.isTrashed && !($0.budget?.isTrashed ?? true) }
    }

    /// Starts a trip, ending any that's already running (only one at a time).
    @discardableResult
    static func startTrip(budget: Budget, category: Category?, context: ModelContext, now: Date = .now) -> ShoppingTrip {
        if let running = activeTrip(context) { running.endedAt = now }
        let trip = ShoppingTrip(budget: budget, category: category, startedAt: now)
        context.insert(trip)
        try? context.save()
        refresh(context, now: now)
        return trip
    }

    static func endTrip(_ trip: ShoppingTrip, context: ModelContext, now: Date = .now) {
        guard trip.isActive else { return }
        trip.endedAt = min(now, trip.startedAt.addingTimeInterval(ShoppingTrip.maxLength))
        try? context.save()
        refresh(context, now: now)
    }

    /// Trips end automatically after 8 hours, like their Live Activity.
    static func endStaleTrips(_ context: ModelContext, now: Date = .now) {
        for trip in (try? context.fetch(FetchDescriptor<ShoppingTrip>())) ?? [] where trip.isActive {
            if now.timeIntervalSince(trip.startedAt) >= ShoppingTrip.maxLength {
                trip.endedAt = trip.startedAt.addingTimeInterval(ShoppingTrip.maxLength)
            }
        }
    }

    // MARK: - Recently Deleted

    static let longKeep: TimeInterval = 30 * 24 * 3600
    static let minimumKeep: TimeInterval = 3 * 24 * 3600

    /// Entries and bills stay until their budget resets, but always at least 3 days.
    static func budgetExpiry(_ budget: Budget?, now: Date = .now) -> Date {
        let minimum = now.addingTimeInterval(minimumKeep)
        guard let budget else { return minimum }
        return max(minimum, budget.periodRule.nextReset(after: now))
    }

    /// Logs a purchase the way Shortcuts, Siri and the Apple Watch do (the app's own screen uses `EntryEditor`):
    /// `amount` is the price typed, and with `addTax` the sales tax rate is added on top. Doesn't save.
    @discardableResult
    static func logSpending(_ amount: Double, addTax: Bool, category: Category?, item: CategoryItem?, budget: Budget,
                            note: String = "", date: Date = .now, id: UUID? = nil, context: ModelContext) -> Entry {
        let entry = Entry(kind: .expense, amount: amount, date: date, budget: budget)
        if let id { entry.id = id }
        let rate = Tax.rate
        if addTax && rate > 0 {
            entry.preTaxAmount = amount
            entry.taxRate = rate
            entry.amount = Tax.total(amount, rate: rate)
        }
        entry.category = category
        entry.itemName = item?.name
        entry.note = note.trimmingCharacters(in: .whitespaces)
        context.insert(entry)
        return entry
    }

    static func trash(_ entry: Entry, now: Date = .now) {
        entry.deletedAt = now
        entry.purgeAfter = budgetExpiry(entry.budget, now: now)
    }

    static func trash(_ item: RecurringItem, now: Date = .now) {
        item.deletedAt = now
        item.purgeAfter = budgetExpiry(item.budget, now: now)
    }

    /// Budgets, categories, category items and people stay for 30 days.
    static func trashLong(_ object: SoftDeletable, now: Date = .now) {
        object.deletedAt = now
        object.purgeAfter = now.addingTimeInterval(longKeep)
    }

    static func restore(_ object: SoftDeletable) {
        object.deletedAt = nil
        object.purgeAfter = nil
    }

    static func purgeExpired(_ context: ModelContext, now: Date = .now) {
        func purge<T: PersistentModel & SoftDeletable>(_ type: T.Type) {
            for object in (try? context.fetch(FetchDescriptor<T>())) ?? [] {
                if let purgeAfter = object.purgeAfter, purgeAfter <= now {
                    context.delete(object)
                }
            }
        }
        purge(Entry.self)
        purge(RecurringItem.self)
        purge(CategoryItem.self)
        purge(Person.self)
        purge(Category.self)
        purge(WishlistItem.self)
        purge(ShoppingTrip.self)
        purge(Budget.self)
        SafetyCopies.purge(now: now)
    }

    /// Permanently deletes every record. "Erase all data" also removes safety copies;
    /// importing doesn't, since it has just saved one.
    /// Records are deleted one by one rather than in bulk, because iCloud sync passes individual deletes on to
    /// iCloud and other devices reliably (otherwise old data could come back after an import).
    static func eraseAll(_ context: ModelContext) {
        func deleteAll<T: PersistentModel>(_ type: T.Type) {
            for object in (try? context.fetch(FetchDescriptor<T>())) ?? [] { context.delete(object) }
        }
        deleteAll(OccurrenceEstimate.self)
        deleteAll(WishlistItem.self)
        deleteAll(ShoppingTrip.self)
        deleteAll(Entry.self)
        deleteAll(RecurringItem.self)
        deleteAll(CategoryLimit.self)
        deleteAll(CategoryItem.self)
        deleteAll(Category.self)
        deleteAll(Person.self)
        deleteAll(Budget.self)
        try? context.save()
    }

    // MARK: - iCloud duplicates

    /// With iCloud sync, a new device makes its own starting categories before the synced ones arrive, so there can
    /// be two "Food" categories. Categories with the same name (ignoring case) are merged into one: everything that
    /// used the duplicate moves to the one that's kept, including items, limits and streak exclusions. Every device
    /// picks the same one to keep (lowest sort order, then id), so they agree.
    static func mergeDuplicateCategories(_ context: ModelContext) {
        let all = ((try? context.fetch(FetchDescriptor<Category>())) ?? []).filter { !$0.isTrashed }
        let groups = Dictionary(grouping: all) { $0.name.trimmingCharacters(in: .whitespaces).lowercased() }
        var rules = StreakRules.load()
        var rulesChanged = false
        for group in groups.values where group.count > 1 {
            let ordered = group.sorted { ($0.sortOrder, $0.id.uuidString) < ($1.sortOrder, $1.id.uuidString) }
            let keep = ordered[0]
            for duplicate in ordered.dropFirst() {
                for entry in duplicate.entries ?? [] { entry.category = keep }
                for item in duplicate.recurringItems ?? [] { item.category = keep }
                for wish in duplicate.wishlistItems ?? [] { wish.category = keep }
                for trip in duplicate.trips ?? [] { trip.category = keep }
                for limit in duplicate.limits ?? [] {
                    if let budget = limit.budget, keep.limits?.contains(where: { $0.budget?.id == budget.id }) == true {
                        context.delete(limit)
                    } else {
                        limit.category = keep
                    }
                }
                let keptNames = Set((keep.items ?? []).filter { !$0.isTrashed }.map { $0.name.lowercased() })
                for item in duplicate.items ?? [] {
                    if keptNames.contains(item.name.lowercased()) || item.isTrashed {
                        context.delete(item)
                    } else {
                        item.category = keep
                    }
                }
                // Streak exclusions point at categories by id.
                if rules.excludedCategories.remove(duplicate.id) != nil {
                    rules.excludedCategories.insert(keep.id)
                    rulesChanged = true
                }
                let prefix = duplicate.id.uuidString + "|"
                for key in rules.excludedItems where key.hasPrefix(prefix) {
                    rules.excludedItems.remove(key)
                    rules.excludedItems.insert(keep.id.uuidString + "|" + key.dropFirst(prefix.count))
                    rulesChanged = true
                }
                context.delete(duplicate)
            }
        }
        if rulesChanged { rules.save() }
    }

    // MARK: - Starting categories

    /// Item names follow one rule: whatever reads naturally in "Spending on ___", in sentence case.
    static let defaultCategories: [(name: String, icon: String, color: Int, items: [String])] = [
        ("Housing", "house.fill", 1, ["Rent", "Utilities", "Internet"]),
        ("Transportation", "car.fill", 7, ["Gas", "Car insurance", "Car payments", "Transit", "Parking"]),
        ("Food", "fork.knife", 4, ["Groceries", "Dining out", "Fast food", "Coffee"]),
        ("Shopping", "bag.fill", 6, ["Clothing", "Electronics", "Household supplies"]),
        ("Subscriptions", "repeat", 2, ["Streaming", "Phone plan", "Software"]),
        ("Health", "heart.fill", 3, ["Medical", "Gym"]),
        ("Fun", "sparkles", 5, ["Entertainment", "Hobbies", "Travel"]),
        ("Personal", "person.fill", 9, ["Haircuts", "Gifts"]),
    ]

    static func seedCategoriesIfNeeded(_ context: ModelContext) {
        let count = (try? context.fetchCount(FetchDescriptor<Category>())) ?? 0
        guard count == 0 else { return }
        for (index, preset) in defaultCategories.enumerated() {
            let category = Category(name: preset.name, colorIndex: preset.color, icon: preset.icon, sortOrder: index)
            context.insert(category)
            for (itemIndex, name) in preset.items.enumerated() {
                let item = CategoryItem(name: name, sortOrder: itemIndex)
                item.category = category
                context.insert(item)
            }
        }
        try? context.save()
    }
}
