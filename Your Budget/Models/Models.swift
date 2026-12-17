import Foundation
import SwiftData

// Every property has a default and every relationship is optional so the store can
// later be synced with iCloud (CloudKit requires both).

enum BudgetType: String, CaseIterable, Identifiable {
    case basic, full
    var id: String { rawValue }

    var label: String {
        switch self {
        case .basic: "Basic"
        case .full: "Full"
        }
    }
}

enum EntryKind: String, CaseIterable, Identifiable {
    /// `transfer` moves money from one budget (`budget`) to another (`transferTo`). It isn't spending or
    /// income: it lowers what's left in one budget and raises it in the other.
    case expense, income, transfer
    var id: String { rawValue }
}

/// Things that can be put in Recently Deleted.
protocol SoftDeletable: AnyObject {
    var deletedAt: Date? { get set }
    var purgeAfter: Date? { get set }
}

extension SoftDeletable {
    var isTrashed: Bool { deletedAt != nil }
}

// MARK: - Budget

@Model
final class Budget: SoftDeletable {
    var id: UUID = UUID()
    var name: String = "My Budget"
    var colorIndex: Int = 0
    var typeRaw: String = BudgetType.basic.rawValue
    /// The spending limit for Basic budgets. Ignored by Full budgets (their income is the limit).
    var amount: Double = 0
    var periodKindRaw: String = PeriodKind.monthly.rawValue
    var weekday: Int = 1
    var anchor: Date = Date()
    var monthlyRuleRaw: String = MonthlyRule.dayOfMonth.rawValue
    var dayOfMonth: Int = 1
    var ordinal: Int = 1
    var customCount: Int = 2
    var customUnitRaw: String = CustomUnit.weeks.rawValue
    var rollover: Bool = false
    /// Start of the period rollover was turned on in. Leftovers only build up from then.
    var rolloverStart: Date?
    /// When the limit, type or periods change with rollover on, what had rolled over so far (worked out with the
    /// old settings) is kept here, and the new settings only count from `rolloverKeptFrom` (a period start) on.
    /// Without this, a new limit would be applied to every past period and change the leftovers after the fact.
    var rolloverKept: Double = 0
    var rolloverKeptFrom: Date?
    var sortOrder: Int = 0
    var createdAt: Date = Date()
    var deletedAt: Date?
    var purgeAfter: Date?

    @Relationship(deleteRule: .cascade, inverse: \Entry.budget) var entries: [Entry]? = []
    @Relationship(deleteRule: .cascade, inverse: \RecurringItem.budget) var recurringItems: [RecurringItem]? = []
    @Relationship(deleteRule: .cascade, inverse: \CategoryLimit.budget) var limits: [CategoryLimit]? = []
    @Relationship(deleteRule: .cascade, inverse: \WishlistItem.budget) var wishlistItems: [WishlistItem]? = []
    @Relationship(deleteRule: .cascade, inverse: \ShoppingTrip.budget) var trips: [ShoppingTrip]? = []
    /// Money moved into this budget from others (the transfers belong to the budget they came from).
    @Relationship(deleteRule: .nullify, inverse: \Entry.transferTo) var transfersIn: [Entry]? = []
    @Relationship(deleteRule: .nullify, inverse: \RecurringItem.transferTo) var scheduledTransfersIn: [RecurringItem]? = []

    init(name: String, type: BudgetType, amount: Double, colorIndex: Int = 0) {
        self.name = name
        self.typeRaw = type.rawValue
        self.amount = amount
        self.colorIndex = colorIndex
    }

    var type: BudgetType {
        get { BudgetType(rawValue: typeRaw) ?? .basic }
        set { typeRaw = newValue.rawValue }
    }

    var isFull: Bool { type == .full }

    var periodRule: PeriodRule {
        get {
            PeriodRule(
                kind: PeriodKind(rawValue: periodKindRaw) ?? .monthly,
                weekday: weekday,
                anchor: anchor,
                monthlyRule: MonthlyRule(rawValue: monthlyRuleRaw) ?? .dayOfMonth,
                dayOfMonth: dayOfMonth,
                ordinal: ordinal,
                customCount: customCount,
                customUnit: CustomUnit(rawValue: customUnitRaw) ?? .weeks
            )
        }
        set {
            periodKindRaw = newValue.kind.rawValue
            weekday = newValue.weekday
            anchor = newValue.anchor
            monthlyRuleRaw = newValue.monthlyRule.rawValue
            dayOfMonth = newValue.dayOfMonth
            ordinal = newValue.ordinal
            customCount = newValue.customCount
            customUnitRaw = newValue.customUnit.rawValue
        }
    }

    func currentPeriod(now: Date = .now) -> DateInterval {
        periodRule.interval(containing: now)
    }

    func limit(for category: Category) -> CategoryLimit? {
        (limits ?? []).first { $0.category?.id == category.id }
    }
}

// MARK: - Entry (a logged expense or income)

@Model
final class Entry: SoftDeletable {
    var id: UUID = UUID()
    var kindRaw: String = EntryKind.expense.rawValue
    var amount: Double = 0
    var date: Date = Date()
    var note: String = ""
    var itemName: String?
    /// When false the money is only tracked: income doesn't add to what you can spend, and paying back
    /// money you owe doesn't come out of it.
    var countsTowardSpending: Bool = true
    /// When this entry checks off a bill or expected income, the due date it belongs to.
    var occurrenceDate: Date?
    /// For partial payments: false means more money is still expected for that due date.
    var closesOccurrence: Bool = true
    /// Sales tax percent added to this entry (0 = none). `amount` already includes it.
    var taxRate: Double = 0
    /// The amount before tax, when `taxRate` is more than 0.
    var preTaxAmount: Double = 0
    /// Income logged ahead of time. It doesn't count until its real amount is confirmed.
    var isEstimate: Bool = false
    /// Wishlist savings: JSON of [wishlist item UUID string: amount]. Positive amounts are money set aside,
    /// negative amounts are savings returned to the budget or used for a purchase. Empty for normal entries.
    var wishlistAllocJSON: String = ""
    /// For a wishlist purchase: how much of `amount` was paid from savings (already counted earlier).
    var savingsUsed: Double = 0
    /// For a wishlist purchase: the item that was bought.
    var wishlistItemID: UUID?
    var createdAt: Date = Date()
    var deletedAt: Date?
    var purgeAfter: Date?

    var budget: Budget?
    var category: Category?
    var person: Person?
    /// A name typed in for someone who isn't saved in People.
    var otherPartyName: String?
    var recurringItem: RecurringItem?
    /// Transfers only: the budget the money went to.
    var transferTo: Budget?

    init(kind: EntryKind, amount: Double, date: Date = .now, budget: Budget?) {
        self.kindRaw = kind.rawValue
        self.amount = amount
        self.date = date
        self.budget = budget
    }

    var kind: EntryKind {
        get { EntryKind(rawValue: kindRaw) ?? .expense }
        set { kindRaw = newValue.rawValue }
    }

    var isIncome: Bool { kind == .income }
    var isExpense: Bool { kind == .expense }
    var isTransfer: Bool { kind == .transfer }
    /// Spending that comes out of what you can spend (tracked-only debt payments don't).
    var isCountedSpending: Bool { isExpense && countsTowardSpending }

    var hasTax: Bool { taxRate > 0 }

    /// Income dated in the future is an estimate until it's confirmed. Payments that checked off a bill or
    /// expected income are real money, so they never are (even if their date is edited).
    static func shouldBeEstimate(kind: EntryKind, date: Date, isLinkedPayment: Bool, now: Date = .now) -> Bool {
        kind == .income && date > now && !isLinkedPayment
    }

    /// Everyday purchases can be logged again in one step. Bill payments, wishlist savings and purchases,
    /// transfers and income are logged their own way.
    var canRelog: Bool {
        isCountedSpending && !isEstimate && recurringItem == nil && wishlistItemID == nil && wishlistAllocJSON.isEmpty
    }

    /// What this entry adds to "spent": purchases paid partly from wishlist savings only count the rest.
    var countedAmount: Double { amount - savingsUsed }

    /// Money set aside for (or returned from) wishlist items, by item.
    var wishlistAllocations: [UUID: Double] {
        get {
            guard !wishlistAllocJSON.isEmpty, let data = wishlistAllocJSON.data(using: .utf8),
                  let raw = try? JSONDecoder().decode([String: Double].self, from: data) else { return [:] }
            return Dictionary(uniqueKeysWithValues: raw.compactMap { key, value in UUID(uuidString: key).map { ($0, value) } })
        }
        set {
            if newValue.isEmpty { wishlistAllocJSON = ""; return }
            let raw = Dictionary(uniqueKeysWithValues: newValue.map { ($0.key.uuidString, $0.value) })
            wishlistAllocJSON = (try? String(data: JSONEncoder().encode(raw), encoding: .utf8)) ?? ""
        }
    }

    /// A "Saving for…" or "Returned from wishlist savings" entry (not a purchase).
    var isWishlistSavings: Bool { !wishlistAllocJSON.isEmpty && wishlistItemID == nil }
    var taxAmount: Double { hasTax ? amount - preTaxAmount : 0 }
    /// The amount someone typed in, before any tax was added.
    var baseAmount: Double { hasTax ? preTaxAmount : amount }

    /// Category unless it has been deleted (then the entry shows as "Other").
    var activeCategory: Category? {
        guard let category, !category.isTrashed else { return nil }
        return category
    }

    var activePerson: Person? {
        guard let person, !person.isTrashed else { return nil }
        return person
    }

    /// Who the money came from or went to, whether saved in People or just typed in.
    var counterpartyName: String? { activePerson?.firstName ?? otherPartyName.flatMap { $0.isEmpty ? nil : $0 } }

    /// The best short name for lists.
    var displayTitle: String {
        if !note.trimmingCharacters(in: .whitespaces).isEmpty { return note }
        if isTransfer { return "Moved to \(transferTo.map { $0.isTrashed ? "a deleted budget" : $0.name } ?? "a deleted budget")" }
        if let recurringItem { return recurringItem.name }
        if let itemName, !itemName.isEmpty { return itemName }
        if let activeCategory { return activeCategory.name }
        if isIncome { return counterpartyName.map { "From \($0)" } ?? "Income" }
        return "Spending"
    }
}

// MARK: - Category

@Model
final class Category: SoftDeletable {
    var id: UUID = UUID()
    var name: String = ""
    var colorIndex: Int = 0
    var icon: String = "tag.fill"
    var sortOrder: Int = 0
    var deletedAt: Date?
    var purgeAfter: Date?

    @Relationship(deleteRule: .cascade, inverse: \CategoryItem.category) var items: [CategoryItem]? = []
    @Relationship(deleteRule: .nullify, inverse: \Entry.category) var entries: [Entry]? = []
    @Relationship(deleteRule: .nullify, inverse: \RecurringItem.category) var recurringItems: [RecurringItem]? = []
    @Relationship(deleteRule: .cascade, inverse: \CategoryLimit.category) var limits: [CategoryLimit]? = []
    @Relationship(deleteRule: .nullify, inverse: \WishlistItem.category) var wishlistItems: [WishlistItem]? = []
    @Relationship(deleteRule: .nullify, inverse: \ShoppingTrip.category) var trips: [ShoppingTrip]? = []

    init(name: String, colorIndex: Int, icon: String, sortOrder: Int) {
        self.name = name
        self.colorIndex = colorIndex
        self.icon = icon
        self.sortOrder = sortOrder
    }

    var activeItems: [CategoryItem] {
        (items ?? []).filter { !$0.isTrashed }.sorted { $0.sortOrder < $1.sortOrder }
    }
}

@Model
final class CategoryItem: SoftDeletable {
    var id: UUID = UUID()
    var name: String = ""
    var sortOrder: Int = 0
    var deletedAt: Date?
    var purgeAfter: Date?
    var category: Category?

    init(name: String, sortOrder: Int) {
        self.name = name
        self.sortOrder = sortOrder
    }
}

/// A spending limit for one category inside one budget.
@Model
final class CategoryLimit {
    var id: UUID = UUID()
    var amount: Double = 0
    /// Unspent money (or overspending) carries into the next period's limit.
    var rollover: Bool = false
    var rolloverStart: Date?
    /// Like `Budget.rolloverKept`: what had rolled over before the limit (or the budget's periods) last changed.
    var rolloverKept: Double = 0
    var rolloverKeptFrom: Date?
    var budget: Budget?
    var category: Category?

    init(amount: Double, budget: Budget, category: Category) {
        self.amount = amount
        self.budget = budget
        self.category = category
    }
}

// MARK: - Person

@Model
final class Person: SoftDeletable {
    var id: UUID = UUID()
    var firstName: String = ""
    var phone: String = ""
    var createdAt: Date = Date()
    var deletedAt: Date?
    var purgeAfter: Date?

    @Relationship(deleteRule: .nullify, inverse: \Entry.person) var entries: [Entry]? = []
    @Relationship(deleteRule: .nullify, inverse: \RecurringItem.person) var recurringItems: [RecurringItem]? = []

    init(firstName: String, phone: String) {
        self.firstName = firstName
        self.phone = phone
    }
}

// MARK: - Recurring bills and income

@Model
final class RecurringItem: SoftDeletable {
    var id: UUID = UUID()
    var kindRaw: String = EntryKind.expense.rawValue
    var name: String = ""
    /// Expected amount. Unused when `isVariable` is true.
    var amount: Double = 0
    /// The amount changes every time, so it has to be typed in when checked off.
    var isVariable: Bool = false
    /// Automatic items count on their own when the date arrives. Others must be checked off.
    var isAutomatic: Bool = true
    var frequencyRaw: String = Frequency.monthly.rawValue
    var startDate: Date = Date()
    var monthsInterval: Int = 3
    /// Optional last due date, for things like a financing plan.
    var endDate: Date?
    /// Optional number of payments, counting from `startDate`. 0 means no limit.
    var paymentLimit: Int = 0
    var includeInEstimate: Bool = true
    var remindersOn: Bool = true
    /// Income only.
    var countsTowardSpending: Bool = true
    /// Expenses only: the amount is before tax, so sales tax is added to every charge.
    var addsTax: Bool = false
    var itemName: String?
    /// Income only: JSON of [budget UUID string: percent]. Empty means no split.
    var splitJSON: String = ""
    /// Automatic items: occurrences up to this moment have already been added.
    var lastPostedThrough: Date?
    var createdAt: Date = Date()
    var deletedAt: Date?
    var purgeAfter: Date?

    var budget: Budget?
    var category: Category?
    var person: Person?
    /// A name typed in for someone who isn't saved in People (one-time money owed).
    var otherPartyName: String?
    /// Transfers only: the budget the money goes to.
    var transferTo: Budget?
    @Relationship(deleteRule: .nullify, inverse: \Entry.recurringItem) var entries: [Entry]? = []
    @Relationship(deleteRule: .cascade, inverse: \OccurrenceEstimate.item) var estimates: [OccurrenceEstimate]? = []

    init(kind: EntryKind, name: String, amount: Double, budget: Budget?) {
        self.kindRaw = kind.rawValue
        self.name = name
        self.amount = amount
        self.budget = budget
    }

    var kind: EntryKind {
        get { EntryKind(rawValue: kindRaw) ?? .expense }
        set { kindRaw = newValue.rawValue }
    }

    var isIncome: Bool { kind == .income }
    /// A bill or subscription (not income or a transfer).
    var isExpense: Bool { kind == .expense }
    var isTransfer: Bool { kind == .transfer }

    var frequency: Frequency {
        get { Frequency(rawValue: frequencyRaw) ?? .monthly }
        set { frequencyRaw = newValue.rawValue }
    }

    var recurrence: Recurrence {
        Recurrence(frequency: frequency, start: startDate, monthsInterval: monthsInterval,
                   endDate: endDate, paymentLimit: paymentLimit > 0 ? paymentLimit : nil)
    }

    var activeCategory: Category? {
        guard let category, !category.isTrashed else { return nil }
        return category
    }

    var activePerson: Person? {
        guard let person, !person.isTrashed else { return nil }
        return person
    }

    var counterpartyName: String? { activePerson?.firstName ?? otherPartyName.flatMap { $0.isEmpty ? nil : $0 } }

    /// One-time money owed to or by someone. It stays on the check-off list until it's paid.
    var isOneTime: Bool { frequency == .once }
    /// The final due date, if this has an end.
    var lastDueDate: Date? { recurrence.lastDate(budgetRule: budget?.periodRule) }

    /// Past its final due date. Ended items stop counting but stay for the history.
    func hasEnded(now: Date = .now) -> Bool {
        guard !isOneTime, let last = lastDueDate else { return false }
        return last < Calendar.current.startOfDay(for: now)
    }

    /// Money owed: one-time, or repeating with someone attached. These allow partial payments.
    var isOwed: Bool { isOneTime || counterpartyName != nil }

    /// Percent per budget id. Empty when the income isn't split.
    var split: [UUID: Double] {
        get {
            guard let data = splitJSON.data(using: .utf8),
                  let raw = try? JSONDecoder().decode([String: Double].self, from: data) else { return [:] }
            return Dictionary(uniqueKeysWithValues: raw.compactMap { key, value in
                UUID(uuidString: key).map { ($0, value) }
            })
        }
        set {
            if newValue.isEmpty { splitJSON = ""; return }
            let raw = Dictionary(uniqueKeysWithValues: newValue.map { ($0.key.uuidString, $0.value) })
            splitJSON = (try? String(data: JSONEncoder().encode(raw), encoding: .utf8)) ?? ""
        }
    }

    var isSplit: Bool { !split.isEmpty }
}

/// A guess at what one upcoming paycheck or bill will be, for amounts that change each time.
@Model
final class OccurrenceEstimate {
    var id: UUID = UUID()
    var occurrenceDate: Date = Date()
    /// Before tax, for bills that add tax.
    var amount: Double = 0
    var item: RecurringItem?

    init(item: RecurringItem, occurrenceDate: Date, amount: Double) {
        self.item = item
        self.occurrenceDate = occurrenceDate
        self.amount = amount
    }
}

// MARK: - Wishlist

/// How a wishlist item saves up.
enum SavingMode: String, CaseIterable, Identifiable {
    /// Not saving; it's just on the list.
    case off
    case everyPeriod, everyPaycheck, byDate
    /// No schedule; money is only added by hand.
    case manual

    var id: String { rawValue }

    var label: String {
        switch self {
        case .off: "Not saving"
        case .everyPeriod: "Every budget period"
        case .everyPaycheck: "Every paycheck"
        case .byDate: "By a date"
        case .manual: "Only when I add money"
        }
    }

    var isScheduled: Bool { self == .everyPeriod || self == .everyPaycheck || self == .byDate }
}

/// Something you want to buy, optionally saving up for it a little at a time.
@Model
final class WishlistItem: SoftDeletable {
    var id: UUID = UUID()
    var name: String = ""
    /// Before tax when `addsTax` is on.
    var price: Double = 0
    var addsTax: Bool = false
    var notes: String = ""
    var link: String = ""
    var itemName: String?
    var savingModeRaw: String = SavingMode.off.rawValue
    /// Each contribution, for every-period and every-paycheck saving.
    var contribution: Double = 0
    /// For "by a date" saving.
    var targetDate: Date?
    /// For every-paycheck saving: which repeating income to follow.
    var paycheckID: UUID?
    var paused: Bool = false
    /// Scheduled saving only starts after this moment (it's never backdated).
    var savingStart: Date = Date()
    /// Scheduled contributions up to this moment have been added.
    var lastSavedThrough: Date?
    var goalNotified: Bool = false
    var boughtAt: Date?
    /// When the item is deleted, the entry that returned its savings (removed again if it's restored).
    var returnEntryID: UUID?
    var createdAt: Date = Date()
    var deletedAt: Date?
    var purgeAfter: Date?

    var budget: Budget?
    var category: Category?

    init(name: String, price: Double, budget: Budget?) {
        self.name = name
        self.price = price
        self.budget = budget
    }

    var savingMode: SavingMode {
        get { SavingMode(rawValue: savingModeRaw) ?? .off }
        set { savingModeRaw = newValue.rawValue }
    }

    var isBought: Bool { boughtAt != nil }

    /// The full price, with sales tax added when the price is before tax.
    var totalPrice: Double { addsTax ? Tax.total(price, rate: Tax.rate) : price }

    var activeCategory: Category? {
        guard let category, !category.isTrashed else { return nil }
        return category
    }

    var url: URL? {
        let trimmed = link.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }
        return URL(string: trimmed.contains("://") ? trimmed : "https://\(trimmed)")
    }
}

// MARK: - Shopping trips

/// A shopping trip: while it's running, a Live Activity shows how much is left, and purchases logged
/// during it are added up. Optionally limited to one category (one that has a limit).
@Model
final class ShoppingTrip: SoftDeletable {
    var id: UUID = UUID()
    var startedAt: Date = Date()
    var endedAt: Date?
    var createdAt: Date = Date()
    var deletedAt: Date?
    var purgeAfter: Date?

    var budget: Budget?
    var category: Category?

    init(budget: Budget, category: Category?, startedAt: Date = .now) {
        self.budget = budget
        self.category = category
        self.startedAt = startedAt
    }

    var isActive: Bool { endedAt == nil }

    var activeCategory: Category? {
        guard let category, !category.isTrashed else { return nil }
        return category
    }

    /// Apple ends Live Activities after 8 hours, so trips end then too.
    static let maxLength: TimeInterval = 8 * 3600
}
