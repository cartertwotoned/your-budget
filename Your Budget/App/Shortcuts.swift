import AppIntents
import Foundation
import SwiftData

// Shortcuts and Siri actions. They run inside the app (no App Group needed), using the same
// database and rules as the app itself.

// MARK: - Data access

@MainActor
enum IntentData {
    static var context: ModelContext { AppData.container.mainContext }

    static func budgets() -> [Budget] {
        ((try? context.fetch(FetchDescriptor<Budget>())) ?? [])
            .filter { !$0.isTrashed }
            .sorted { ($0.sortOrder, $0.createdAt) < ($1.sortOrder, $1.createdAt) }
    }

    static func categories() -> [Category] {
        ((try? context.fetch(FetchDescriptor<Category>(sortBy: [SortDescriptor(\.sortOrder)]))) ?? [])
            .filter { !$0.isTrashed }
    }

    static func items() -> [CategoryItem] {
        categories().flatMap(\.activeItems)
    }

    static func ledger() -> Ledger {
        Ledger(
            budgets: budgets(),
            entries: (try? context.fetch(FetchDescriptor<Entry>())) ?? [],
            items: (try? context.fetch(FetchDescriptor<RecurringItem>())) ?? [],
            estimates: (try? context.fetch(FetchDescriptor<OccurrenceEstimate>())) ?? [],
            wishlist: (try? context.fetch(FetchDescriptor<WishlistItem>())) ?? []
        )
    }

    static func budget(_ entity: BudgetEntity?) -> Budget? {
        let all = budgets()
        if let entity { return all.first { $0.id == entity.id } }
        return all.first
    }
}

enum IntentFailure: Error, CustomLocalizedStringResourceConvertible {
    case noBudget
    case badAmount
    case notFound
    case noName

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .noName: "Say who the money is with."
        case .noBudget: "Create a budget in Your Budget first."
        case .badAmount: "The amount needs to be more than zero."
        case .notFound: "That budget or category couldn't be found. It may have been deleted."
        }
    }
}

// MARK: - Entities

struct BudgetEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Budget"
    static let defaultQuery = BudgetQuery()

    var id: UUID
    var name: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }

    init(_ budget: Budget) {
        id = budget.id
        name = budget.name
    }
}

struct BudgetQuery: EntityStringQuery {
    @MainActor func entities(for identifiers: [UUID]) async throws -> [BudgetEntity] {
        IntentData.budgets().filter { identifiers.contains($0.id) }.map(BudgetEntity.init)
    }

    @MainActor func suggestedEntities() async throws -> [BudgetEntity] {
        IntentData.budgets().map(BudgetEntity.init)
    }

    @MainActor func entities(matching string: String) async throws -> [BudgetEntity] {
        IntentData.budgets().filter { $0.name.localizedCaseInsensitiveContains(string) }.map(BudgetEntity.init)
    }
}

/// What a purchase was for: a category ("Food"), or an item inside one ("Fast food", which is in Food).
/// One choice, so the category and item can never disagree.
struct SpendingTypeEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Category or Item"
    static let defaultQuery = SpendingTypeQuery()

    /// "category:<uuid>" or "item:<uuid>".
    var id: String
    var name: String
    /// For items, the category they belong to.
    var parentName: String?
    var icon: String

    var displayRepresentation: DisplayRepresentation {
        if let parentName {
            return DisplayRepresentation(title: "\(name)", subtitle: "In \(parentName)", image: .init(systemName: icon))
        }
        return DisplayRepresentation(title: "\(name)", subtitle: "Category", image: .init(systemName: icon))
    }

    init(category: Category) {
        id = "category:\(category.id.uuidString)"
        name = category.name
        parentName = nil
        icon = category.icon
    }

    init(item: CategoryItem) {
        id = "item:\(item.id.uuidString)"
        name = item.name
        parentName = item.category?.name
        icon = item.category?.icon ?? "tag.fill"
    }

    /// The category and (optional) item this stands for, if they still exist.
    @MainActor
    func resolve() -> (category: Category, item: CategoryItem?)? {
        let parts = id.split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2, let uuid = UUID(uuidString: parts[1]) else { return nil }
        if parts[0] == "item", let item = IntentData.items().first(where: { $0.id == uuid }), let category = item.category {
            return (category, item)
        }
        if parts[0] == "category", let category = IntentData.categories().first(where: { $0.id == uuid }) {
            return (category, nil)
        }
        return nil
    }
}

struct SpendingTypeQuery: EntityStringQuery {
    /// Each category followed by its items, in the app's order.
    @MainActor static func all() -> [SpendingTypeEntity] {
        IntentData.categories().flatMap { category in
            [SpendingTypeEntity(category: category)] + category.activeItems.map(SpendingTypeEntity.init(item:))
        }
    }

    @MainActor func entities(for identifiers: [String]) async throws -> [SpendingTypeEntity] {
        Self.all().filter { identifiers.contains($0.id) }
    }

    @MainActor func suggestedEntities() async throws -> [SpendingTypeEntity] {
        Self.all()
    }

    @MainActor func entities(matching string: String) async throws -> [SpendingTypeEntity] {
        Self.all().filter { $0.name.localizedCaseInsensitiveContains(string) }
    }
}

/// A wishlist item, with details other actions can use (Get Details, Repeat with Each, and so on).
struct WishlistItemEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Wishlist Item"
    static let defaultQuery = WishlistItemQuery()

    var id: UUID
    @Property(title: "Name") var name: String
    @Property(title: "Price") var price: Double
    @Property(title: "Saved") var saved: Double
    @Property(title: "Amount Left") var amountLeft: Double
    @Property(title: "Percent Saved") var percentSaved: Int
    @Property(title: "Date Added") var dateAdded: Date
    @Property(title: "Estimated Finish Date") var estimatedFinish: Date?
    @Property(title: "Link") var link: URL?
    @Property(title: "Budget") var budgetName: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: "\(Money.format(saved)) of \(Money.format(price))", image: .init(systemName: "gift.fill"))
    }

    @MainActor
    init(_ item: WishlistItem, ledger: Ledger) {
        id = item.id
        name = item.name
        price = item.totalPrice
        saved = max(0, ledger.saved(item))
        amountLeft = ledger.remaining(item)
        percentSaved = Int((ledger.progress(item) * 100).rounded())
        dateAdded = item.createdAt
        estimatedFinish = ledger.estimatedFinish(item)
        link = item.url
        budgetName = item.budget?.name ?? ""
    }
}

struct WishlistItemQuery: EntityStringQuery {
    @MainActor static func all() -> [WishlistItemEntity] {
        let ledger = IntentData.ledger()
        return ledger.openWishlist.sorted { $0.createdAt < $1.createdAt }.map { WishlistItemEntity($0, ledger: ledger) }
    }

    @MainActor func entities(for identifiers: [UUID]) async throws -> [WishlistItemEntity] {
        Self.all().filter { identifiers.contains($0.id) }
    }

    @MainActor func suggestedEntities() async throws -> [WishlistItemEntity] {
        Self.all()
    }

    @MainActor func entities(matching string: String) async throws -> [WishlistItemEntity] {
        Self.all().filter { $0.name.localizedCaseInsensitiveContains(string) }
    }
}

extension IntentData {
    static func wishlistItem(_ entity: WishlistItemEntity) throws -> WishlistItem {
        let all = (try? context.fetch(FetchDescriptor<WishlistItem>())) ?? []
        guard let item = all.first(where: { $0.id == entity.id && !$0.isTrashed && !$0.isBought }) else { throw IntentFailure.notFound }
        return item
    }
}

// MARK: - Wishlist actions

struct GetWishlistIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Wishlist"
    static let description = IntentDescription(
        "Gets the items on your wishlist that haven't been bought yet. Each one has details like its name, price, how much is saved, and the estimated finish date.",
        categoryName: "Wishlist"
    )
    static let openAppWhenRun = false

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<[WishlistItemEntity]> {
        .result(value: WishlistItemQuery.all())
    }
}

struct AddMoneyToWishlistIntent: AppIntent {
    static let title: LocalizedStringResource = "Add Money to Wishlist Item"
    static let description = IntentDescription(
        "Puts extra money toward a wishlist item. It's taken from that item's budget now, just like tapping Add Money in the app.",
        categoryName: "Wishlist"
    )
    static let openAppWhenRun = false

    @Parameter(title: "Item") var item: WishlistItemEntity
    @Parameter(title: "Amount", requestValueDialog: "How much do you want to put toward it?") var amount: Double

    static var parameterSummary: some ParameterSummary {
        Summary("Add \(\.$amount) to \(\.$item)")
    }

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<Double> & ProvidesDialog {
        guard amount > 0 else { throw IntentFailure.badAmount }
        let wish = try IntentData.wishlistItem(item)
        Store.addToWishlistSavings(wish, amount: amount, context: IntentData.context)
        Store.flushFollowUps(IntentData.context)
        let ledger = IntentData.ledger()
        let saved = ledger.saved(wish)
        let left = ledger.remaining(wish)
        let dialog: IntentDialog = left < 0.005
            ? "Added \(Money.format(amount)). You've saved enough for \(wish.name)!"
            : "Added \(Money.format(amount)) to \(wish.name). \(Money.format(saved)) saved, \(Money.format(left)) to go."
        return .result(value: saved, dialog: dialog)
    }
}

struct AddToWishlistIntent: AppIntent {
    static let title: LocalizedStringResource = "Add to Wishlist"
    static let description = IntentDescription(
        "Adds something you want to your wishlist. You can turn on saving for it later in the app.",
        categoryName: "Wishlist"
    )
    static let openAppWhenRun = false

    @Parameter(title: "Name", requestValueDialog: "What do you want?") var name: String
    @Parameter(title: "Price", requestValueDialog: "How much does it cost?") var price: Double
    @Parameter(title: "Link") var link: URL?
    @Parameter(title: "Budget", description: "Leave empty to use your first budget.") var budget: BudgetEntity?

    static var parameterSummary: some ParameterSummary {
        Summary("Add \(\.$name) for \(\.$price) to wishlist") {
            \.$link
            \.$budget
        }
    }

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<WishlistItemEntity> & ProvidesDialog {
        guard price > 0 else { throw IntentFailure.badAmount }
        guard let target = IntentData.budget(budget) else { throw budget == nil ? IntentFailure.noBudget : IntentFailure.notFound }
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        let wish = WishlistItem(name: trimmed.isEmpty ? "Wishlist item" : trimmed, price: price, budget: target)
        wish.link = link?.absoluteString ?? ""
        IntentData.context.insert(wish)
        Store.save(IntentData.context)
        Store.flushFollowUps(IntentData.context)
        let ledger = IntentData.ledger()
        let impact = ledger.leftAfterBuying(wish)
        let note = impact.map { $0.after < 0 ? " Buying it now would put you \(Money.format(-$0.after)) over." : " Buying it now would leave \(Money.format($0.after)) to spend." } ?? ""
        return .result(value: WishlistItemEntity(wish, ledger: ledger), dialog: "Added \(wish.name) (\(Money.format(price))) to your wishlist.\(note)")
    }
}

struct BuyFromWishlistIntent: AppIntent {
    static let title: LocalizedStringResource = "Buy from Wishlist"
    static let description = IntentDescription(
        "Marks a wishlist item as bought and logs the purchase. Money saved for it pays for that part, so only the rest counts toward your budget.",
        categoryName: "Wishlist"
    )
    static let openAppWhenRun = false

    @Parameter(title: "Item") var item: WishlistItemEntity
    @Parameter(title: "Price Paid", description: "Leave empty to use the item's price.") var price: Double?
    @Parameter(title: "Date", description: "Leave empty to use right now.") var date: Date?

    static var parameterSummary: some ParameterSummary {
        Summary("Mark \(\.$item) as bought") {
            \.$price
            \.$date
        }
    }

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<Double> & ProvidesDialog {
        let wish = try IntentData.wishlistItem(item)
        let paid = price ?? wish.price
        guard paid > 0 else { throw IntentFailure.badAmount }
        let saved = max(0, IntentData.ledger().saved(wish))
        Store.buyWishlistItem(wish, price: paid, date: date ?? .now, context: IntentData.context)
        Store.flushFollowUps(IntentData.context)
        let total = wish.addsTax && Tax.rate > 0 ? Tax.total(paid, rate: Tax.rate) : paid
        let fromSavings = min(saved, total)
        let dialog: IntentDialog = fromSavings > 0.004
            ? "Logged \(wish.name) for \(Money.format(total)). \(Money.format(fromSavings)) came from savings."
            : "Logged \(wish.name) for \(Money.format(total))."
        return .result(value: total, dialog: dialog)
    }
}

// MARK: - Shopping trips

/// Starts a shopping trip and its Live Activity. Being a LiveActivityIntent lets it start the
/// Live Activity even when run from a Shortcut without opening the app.
struct StartShoppingTripIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Start Shopping Trip"
    static let description = IntentDescription(
        "Starts a shopping trip. Your Lock Screen shows how much you have left and updates as you log purchases. Pick a category with a limit to follow just that category.",
        categoryName: "Shopping Trips"
    )
    static let openAppWhenRun = false

    @Parameter(title: "Budget", description: "Leave empty to use your first budget.") var budget: BudgetEntity?
    @Parameter(title: "Only Count", description: "A category with a limit in that budget, like Shopping. Leave empty to count everything.") var category: SpendingTypeEntity?

    static var parameterSummary: some ParameterSummary {
        Summary("Start a shopping trip in \(\.$budget)") {
            \.$category
        }
    }

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let target = IntentData.budget(budget) else { throw budget == nil ? IntentFailure.noBudget : IntentFailure.notFound }
        let chosen = category?.resolve()?.category
        let limited = chosen.flatMap { target.limit(for: $0) != nil ? $0 : nil }
        let trip = Store.startTrip(budget: target, category: limited, context: IntentData.context)
        Store.flushFollowUps(IntentData.context)
        let left = IntentData.ledger().tripLeft(trip)
        var text = "Shopping trip started. \(Money.format(left)) left \(limited.map { "in \($0.name)" } ?? "to spend in \(target.name)")."
        if let chosen, limited == nil {
            text += " \(chosen.name) has no limit in \(target.name), so every purchase counts."
        }
        return .result(dialog: "\(text)")
    }
}

// MARK: - Log spending

struct LogSpendingIntent: AppIntent {
    static let title: LocalizedStringResource = "Log Spending"
    static let description = IntentDescription(
        "Logs a purchase in Your Budget. Choose what it was spent on ahead of time and leave the amount empty to make a quick shortcut that only asks how much.",
        categoryName: "Logging"
    )
    static let openAppWhenRun = false

    @Parameter(title: "Amount", description: "How much you spent.", requestValueDialog: "How much did you spend?")
    var amount: Double

    @Parameter(title: "Spent On", description: "A category, or an item inside one (like Fast food, which is in Food). Leave empty for Other.")
    var spentOn: SpendingTypeEntity?

    @Parameter(title: "Budget", description: "Leave empty to use your first budget.")
    var budget: BudgetEntity?

    @Parameter(title: "Note")
    var note: String?

    @Parameter(title: "Date", description: "Leave empty to use right now.")
    var date: Date?

    @Parameter(title: "Add Sales Tax", description: "Adds your sales tax rate to the amount.", default: false)
    var addTax: Bool

    static var parameterSummary: some ParameterSummary {
        Summary("Log \(\.$amount) spent on \(\.$spentOn)") {
            \.$budget
            \.$note
            \.$date
            \.$addTax
        }
    }

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<Double> & ProvidesDialog {
        guard amount > 0 else { throw IntentFailure.badAmount }
        guard let target = IntentData.budget(budget) else { throw budget == nil ? IntentFailure.noBudget : IntentFailure.notFound }
        let context = IntentData.context

        let resolved = spentOn?.resolve()
        if spentOn != nil && resolved == nil { throw IntentFailure.notFound }
        let chosenCategory = resolved?.category
        let chosenItem = resolved?.item

        let entry = Store.logSpending(amount, addTax: addTax, category: chosenCategory, item: chosenItem, budget: target,
                                      note: note ?? "", date: date ?? .now, context: context)
        Store.save(context)
        Store.flushFollowUps(context)

        let label = chosenItem?.name ?? chosenCategory?.name ?? "Other"
        let snapshot = IntentData.ledger().snapshot(for: target)
        let left = snapshot.isOver
            ? "You're \(Money.format(-snapshot.remaining)) over in \(target.name)."
            : "\(Money.format(snapshot.remaining)) left in \(target.name)."
        return .result(value: entry.amount, dialog: "Logged \(Money.format(entry.amount)) for \(label). \(left)")
    }
}

// MARK: - Log income

struct LogIncomeIntent: AppIntent {
    static let title: LocalizedStringResource = "Log Income"
    static let description = IntentDescription(
        "Logs income in Your Budget. A date in the future is saved as an estimate until you confirm the real amount.",
        categoryName: "Logging"
    )
    static let openAppWhenRun = false

    @Parameter(title: "Amount", requestValueDialog: "How much did you receive?")
    var amount: Double

    @Parameter(title: "Budget", description: "Leave empty to use your first budget.")
    var budget: BudgetEntity?

    @Parameter(title: "Note", description: "Where it's from.")
    var note: String?

    @Parameter(title: "Date", description: "Leave empty to use right now.")
    var date: Date?

    static var parameterSummary: some ParameterSummary {
        Summary("Log \(\.$amount) of income") {
            \.$budget
            \.$note
            \.$date
        }
    }

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<Double> & ProvidesDialog {
        guard amount > 0 else { throw IntentFailure.badAmount }
        guard let target = IntentData.budget(budget) else { throw budget == nil ? IntentFailure.noBudget : IntentFailure.notFound }
        let when = date ?? .now
        let entry = Entry(kind: .income, amount: amount, date: when, budget: target)
        entry.note = note?.trimmingCharacters(in: .whitespaces) ?? ""
        entry.isEstimate = Entry.shouldBeEstimate(kind: .income, date: when, isLinkedPayment: false)
        IntentData.context.insert(entry)
        Store.save(IntentData.context)
        Store.flushFollowUps(IntentData.context)

        if entry.isEstimate {
            return .result(value: amount, dialog: "Saved \(Money.format(amount)) as expected income on \(when.shortDay). You'll be asked to confirm the real amount that day.")
        }
        return .result(value: amount, dialog: "Logged \(Money.format(amount)) of income in \(target.name).")
    }
}

// MARK: - Money owed

enum OwedDirection: String, AppEnum {
    case owedToMe, iOwe

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Direction"
    static let caseDisplayRepresentations: [OwedDirection: DisplayRepresentation] = [
        .owedToMe: "They owe me",
        .iOwe: "I owe them",
    ]
}

/// Adds one-time money owed, the same as "Add money owed" in the app.
struct LogMoneyOwedIntent: AppIntent {
    static let title: LocalizedStringResource = "Log Money Owed"
    static let description = IntentDescription(
        "Adds money someone owes you, or money you owe someone, the same as \"Add money owed\" in the app. It stays on your check-off list until it's paid.",
        categoryName: "Logging"
    )
    static let openAppWhenRun = false

    @Parameter(title: "Direction", default: .owedToMe)
    var direction: OwedDirection

    @Parameter(title: "Amount", requestValueDialog: "How much?")
    var amount: Double

    @Parameter(title: "Who", description: "Their name. If it matches someone in People, it's linked to them.", requestValueDialog: "Who is it with?")
    var who: String

    @Parameter(title: "What It's For", description: "Like \"Concert tickets\".")
    var reason: String?

    @Parameter(title: "Due Date", description: "Leave empty for a week from today.")
    var dueDate: Date?

    @Parameter(title: "Budget", description: "Leave empty to use your first budget.")
    var budget: BudgetEntity?

    @Parameter(title: "Counts Toward Spending Money", description: "Money owed to you (in a Full budget) adds to what you can spend when they pay you. Money you owe comes out of what you can spend when you pay it. Turn off to only track it.", default: true)
    var countsTowardSpending: Bool

    @Parameter(title: "Remind Me", description: "Get a notification on the due date.", default: true)
    var remindersOn: Bool

    static var parameterSummary: some ParameterSummary {
        Summary("\(\.$direction): \(\.$amount) with \(\.$who)") {
            \.$reason
            \.$dueDate
            \.$budget
            \.$countsTowardSpending
            \.$remindersOn
        }
    }

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<Double> & ProvidesDialog {
        guard amount > 0 else { throw IntentFailure.badAmount }
        guard let target = IntentData.budget(budget) else { throw budget == nil ? IntentFailure.noBudget : IntentFailure.notFound }
        let name = who.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { throw IntentFailure.noName }
        let context = IntentData.context
        let cal = Calendar.current
        // Link to someone saved in People when the name matches; otherwise just keep the name, like the app's
        // "Someone else (don't save)".
        let people = ((try? context.fetch(FetchDescriptor<Person>())) ?? []).filter { !$0.isTrashed }
        let person = people.first { $0.firstName.compare(name, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }
        let owedToMe = direction == .owedToMe
        let due = dueDate ?? cal.date(byAdding: .day, value: 7, to: cal.startOfDay(for: .now))!

        let item = RecurringItem(kind: owedToMe ? .income : .expense, name: "", amount: amount, budget: target)
        Store.configureMoneyOwed(item, owedToMe: owedToMe, amount: amount, reason: reason ?? "", dueDate: due, budget: target,
                                 person: person, otherName: person == nil ? name : nil,
                                 countsTowardSpending: countsTowardSpending, remindersOn: remindersOn)
        context.insert(item)
        Store.save(context)
        Store.flushFollowUps(context)

        let shownName = person?.firstName ?? name
        let text = owedToMe
            ? "Added: \(shownName) owes you \(Money.format(amount)), due \(due.shortDay)."
            : "Added: you owe \(shownName) \(Money.format(amount)), due \(due.shortDay)."
        return .result(value: amount, dialog: "\(text)")
    }
}

// MARK: - Questions

struct GetLeftToSpendIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Left to Spend"
    static let description = IntentDescription(
        "How much you have left to spend in a budget this period. Leave the budget empty for all budgets together.",
        categoryName: "Your Numbers"
    )
    static let openAppWhenRun = false

    @Parameter(title: "Budget", description: "Leave empty for all budgets together.")
    var budget: BudgetEntity?

    static var parameterSummary: some ParameterSummary {
        Summary("Get left to spend in \(\.$budget)")
    }

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<Double> & ProvidesDialog {
        let numbers = try IntentNumbers.current(budget)
        let value = numbers.total - numbers.spent
        let dialog: IntentDialog = value < -0.004
            ? "You're \(Money.format(-value)) over budget in \(numbers.name)."
            : "You have \(Money.format(value)) left to spend in \(numbers.name). \(numbers.periodNote)"
        return .result(value: value, dialog: dialog)
    }
}

struct GetSpentIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Spent This Period"
    static let description = IntentDescription(
        "How much you've spent in a budget this period. Leave the budget empty for all budgets together.",
        categoryName: "Your Numbers"
    )
    static let openAppWhenRun = false

    @Parameter(title: "Budget", description: "Leave empty for all budgets together.")
    var budget: BudgetEntity?

    static var parameterSummary: some ParameterSummary {
        Summary("Get amount spent in \(\.$budget)")
    }

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<Double> & ProvidesDialog {
        let numbers = try IntentNumbers.current(budget)
        return .result(value: numbers.spent, dialog: "You've spent \(Money.format(numbers.spent)) of \(Money.format(numbers.total)) in \(numbers.name). \(numbers.periodNote)")
    }
}

struct DaysUntilPaycheckIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Days Until Payday"
    static let description = IntentDescription(
        "How many days until your next paycheck. Leave the budget empty to use the soonest paycheck in any budget.",
        categoryName: "Your Numbers"
    )
    static let openAppWhenRun = false

    @Parameter(title: "Budget", description: "Leave empty for the soonest paycheck in any budget.")
    var budget: BudgetEntity?

    static var parameterSummary: some ParameterSummary {
        Summary("Get days until payday in \(\.$budget)")
    }

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<Int> & ProvidesDialog {
        let ledger = IntentData.ledger()
        let target = budget.flatMap { entity in ledger.budgets.first { $0.id == entity.id } }
        if budget != nil && target == nil { throw IntentFailure.notFound }
        guard let next = ledger.nextPaycheck(in: target) else {
            return .result(value: -1, dialog: "There's no upcoming paycheck set up. Add one under Income on a budget's page.")
        }
        let days = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: .now), to: next.date).day ?? 0
        let when: String
        switch days {
        case 0: when = "Your next paycheck, \(next.item.name), is today."
        case 1: when = "Your next paycheck, \(next.item.name), is tomorrow."
        default: when = "Your next paycheck, \(next.item.name), is in \(days) days, on \(next.date.formatted(.dateTime.weekday(.wide).month(.wide).day()))."
        }
        return .result(value: days, dialog: "\(when)")
    }
}

/// Budget numbers for the question actions: one budget's current period, or the overview.
@MainActor
struct IntentNumbers {
    let name: String
    let total: Double
    let spent: Double
    let periodNote: String

    static func current(_ entity: BudgetEntity?) throws -> IntentNumbers {
        let ledger = IntentData.ledger()
        guard !ledger.budgets.isEmpty else { throw IntentFailure.noBudget }
        if let entity {
            guard let budget = ledger.budgets.first(where: { $0.id == entity.id }) else { throw IntentFailure.notFound }
            return forBudget(budget, ledger)
        }
        if ledger.budgets.count == 1, let only = ledger.budgets.first {
            return forBudget(only, ledger)
        }
        let window = OverviewWindow(rawValue: UserDefaults.standard.string(forKey: SettingsKey.overviewWindow) ?? "") ?? .month
        let overview = ledger.overview(window.interval())
        return IntentNumbers(name: "all your budgets", total: overview.totalBudget, spent: overview.spent,
                             periodNote: "That's for \(window.label.lowercased()).")
    }

    private static func forBudget(_ budget: Budget, _ ledger: Ledger) -> IntentNumbers {
        let snapshot = ledger.snapshot(for: budget)
        return IntentNumbers(name: budget.name, total: snapshot.available, spent: snapshot.spent,
                             periodNote: "\(snapshot.period.resetText()).")
    }
}

// MARK: - Siri phrases

struct YourBudgetShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: LogSpendingIntent(),
            phrases: [
                "Log spending in \(.applicationName)",
                "Log a purchase in \(.applicationName)",
                "Log \(\.$spentOn) in \(.applicationName)",
                "Log \(\.$spentOn) spending in \(.applicationName)",
                "Track \(\.$spentOn) in \(.applicationName)",
                "Add \(\.$spentOn) to \(.applicationName)",
            ],
            shortTitle: "Log Spending",
            systemImageName: "minus.circle"
        )
        AppShortcut(
            intent: LogIncomeIntent(),
            phrases: [
                "Log income in \(.applicationName)",
                "Log a paycheck in \(.applicationName)",
            ],
            shortTitle: "Log Income",
            systemImageName: "plus.circle"
        )
        AppShortcut(
            intent: GetLeftToSpendIntent(),
            phrases: [
                "How much do I have left in \(.applicationName)",
                "How much can I spend in \(.applicationName)",
                "How much is left in \(\.$budget) in \(.applicationName)",
            ],
            shortTitle: "Left to Spend",
            systemImageName: "chart.pie"
        )
        AppShortcut(
            intent: GetSpentIntent(),
            phrases: [
                "How much have I spent in \(.applicationName)",
                "How much have I spent in \(\.$budget) in \(.applicationName)",
            ],
            shortTitle: "Spent This Period",
            systemImageName: "cart"
        )
        AppShortcut(
            intent: DaysUntilPaycheckIntent(),
            phrases: [
                "When is my next paycheck in \(.applicationName)",
                "How long until payday in \(.applicationName)",
            ],
            shortTitle: "Days Until Payday",
            systemImageName: "banknote"
        )
    }
}

#if DEBUG
/// Testing: launch with `-debugIntents /path/out.txt` to run each action against the current data
/// and write what Siri would say to that file.
enum IntentSelfTest {
    @MainActor
    static func runIfRequested() {
        guard let path = UserDefaults.standard.string(forKey: "debugIntents") else { return }
        Task { @MainActor in
            var lines: [String] = []
            func record(_ name: String, _ work: () async throws -> String) async {
                do { lines.append("\(name): \(try await work())") } catch { lines.append("\(name): ERROR \(error)") }
            }
            let fastFood = IntentData.items().first { $0.name == "Fast food" }.map(SpendingTypeEntity.init(item:))
            let subscriptions = IntentData.categories().first { $0.name == "Subscriptions" }.map(SpendingTypeEntity.init(category:))
            let business = IntentData.budgets().first { $0.name == "Business" }.map(BudgetEntity.init)

            await record("log fast food") {
                let intent = LogSpendingIntent()
                intent.amount = 9.75
                intent.spentOn = fastFood
                intent.addTax = true
                _ = try await intent.perform()
                let entry = try IntentData.context.fetch(FetchDescriptor<Entry>()).max { $0.createdAt < $1.createdAt }!
                return "\(entry.amount) \(entry.activeCategory?.name ?? "-")/\(entry.itemName ?? "-") tax=\(entry.taxRate) budget=\(entry.budget?.name ?? "-")"
            }
            await record("log category only") {
                let intent = LogSpendingIntent()
                intent.amount = 5
                intent.spentOn = subscriptions
                _ = try await intent.perform()
                let entry = try IntentData.context.fetch(FetchDescriptor<Entry>()).max { $0.createdAt < $1.createdAt }!
                return "\(entry.activeCategory?.name ?? "-")/\(entry.itemName ?? "-")"
            }
            await record("log income future") {
                let intent = LogIncomeIntent()
                intent.amount = 300
                intent.budget = business
                intent.date = Date().addingTimeInterval(3 * 86400)
                _ = try await intent.perform()
                let entry = try IntentData.context.fetch(FetchDescriptor<Entry>()).max { $0.createdAt < $1.createdAt }!
                return "estimate=\(entry.isEstimate) budget=\(entry.budget?.name ?? "-")"
            }
            await record("owed to me") {
                let intent = LogMoneyOwedIntent()
                intent.direction = .owedToMe
                intent.amount = 18.5
                intent.who = "alex"
                intent.reason = "Lunch"
                intent.countsTowardSpending = false
                intent.remindersOn = true
                intent.budget = business
                _ = try await intent.perform()
                let item = try IntentData.context.fetch(FetchDescriptor<RecurringItem>()).max { $0.createdAt < $1.createdAt }!
                let pending = IntentData.ledger().checkOffList().contains { $0.item.id == item.id }
                return "\(item.name) income=\(item.isIncome) once=\(item.isOneTime) person=\(item.activePerson?.firstName ?? "-") other=\(item.otherPartyName ?? "-") counts=\(item.countsTowardSpending) budget=\(item.budget?.name ?? "-") onList=\(pending)"
            }
            await record("I owe") {
                let intent = LogMoneyOwedIntent()
                intent.direction = .iOwe
                intent.amount = 40
                intent.who = "Sam"
                intent.countsTowardSpending = true
                intent.remindersOn = false
                _ = try await intent.perform()
                let item = try IntentData.context.fetch(FetchDescriptor<RecurringItem>()).max { $0.createdAt < $1.createdAt }!
                return "\(item.name) income=\(item.isIncome) other=\(item.otherPartyName ?? "-") due=\(item.startDate.shortDay) reminders=\(item.remindersOn) budget=\(item.budget?.name ?? "-")"
            }
            await record("left overall") {
                let intent = GetLeftToSpendIntent()
                _ = try await intent.perform()
                let numbers = try IntentNumbers.current(nil)
                return "\(numbers.name) \(numbers.total - numbers.spent)"
            }
            await record("left business") {
                let numbers = try IntentNumbers.current(business)
                return "\(numbers.name) \(numbers.total - numbers.spent) \(numbers.periodNote)"
            }
            await record("next paycheck") {
                let next = IntentData.ledger().nextPaycheck()
                return "\(next?.item.name ?? "none") \(next?.date.shortDay ?? "")"
            }
            await record("bad amount") {
                let intent = LogSpendingIntent()
                intent.amount = 0
                _ = try await intent.perform()
                return "should have failed"
            }
            await record("spent on list") {
                try await SpendingTypeQuery().suggestedEntities().prefix(6).map { $0.parentName == nil ? "[\($0.name)]" : $0.name }.joined(separator: ",")
            }
            await record("spent on search") {
                try await SpendingTypeQuery().entities(matching: "fast").map(\.name).joined(separator: ",")
            }
            await record("get wishlist") {
                let intent = GetWishlistIntent()
                _ = try await intent.perform()
                return WishlistItemQuery.all().map { "\($0.name)=\($0.price) saved \($0.saved) \($0.percentSaved)% finish \($0.estimatedFinish?.shortDay ?? "-")" }.joined(separator: " | ")
            }
            await record("add to wishlist") {
                let intent = AddToWishlistIntent()
                intent.name = "Desk lamp"
                intent.price = 45
                intent.link = URL(string: "https://example.com/lamp")
                _ = try await intent.perform()
                return WishlistItemQuery.all().first { $0.name == "Desk lamp" }.map { "added \($0.price) link=\($0.link?.absoluteString ?? "-")" } ?? "missing"
            }
            await record("add money") {
                guard let lamp = WishlistItemQuery.all().first(where: { $0.name == "Desk lamp" }) else { return "missing" }
                let intent = AddMoneyToWishlistIntent()
                intent.item = lamp
                intent.amount = 20
                _ = try await intent.perform()
                return "saved \(WishlistItemQuery.all().first { $0.name == "Desk lamp" }?.saved ?? -1)"
            }
            await record("buy from wishlist") {
                guard let lamp = WishlistItemQuery.all().first(where: { $0.name == "Desk lamp" }) else { return "missing" }
                let intent = BuyFromWishlistIntent()
                intent.item = lamp
                _ = try await intent.perform()
                let entry = try IntentData.context.fetch(FetchDescriptor<Entry>()).first { $0.wishlistItemID == lamp.id }
                let stillListed = WishlistItemQuery.all().contains { $0.name == "Desk lamp" }
                return "logged \(entry?.amount ?? -1) savingsUsed \(entry?.savingsUsed ?? -1) stillOpen=\(stillListed)"
            }
            await record("start trip") {
                let intent = StartShoppingTripIntent()
                intent.category = IntentData.categories().first { $0.name == "Shopping" }.map(SpendingTypeEntity.init(category:))
                _ = try await intent.perform()
                guard let trip = Store.activeTrip(IntentData.context) else { return "no trip" }
                return "active=\(trip.isActive) category=\(trip.activeCategory?.name ?? "-") left=\(IntentData.ledger().tripLeft(trip))"
            }
            await record("log during trip") {
                let intent = LogSpendingIntent()
                intent.amount = 15
                intent.spentOn = IntentData.categories().first { $0.name == "Shopping" }.map(SpendingTypeEntity.init(category:))
                _ = try await intent.perform()
                guard let trip = Store.activeTrip(IntentData.context) else { return "no trip" }
                let ledger = IntentData.ledger()
                return "spent=\(ledger.tripSpent(trip)) left=\(ledger.tripLeft(trip)) state=\(TripLive.makeState(trip, ledger: ledger).leftText)"
            }
            await record("end trip") {
                _ = try await EndShoppingTripIntent().perform()
                return "active=\(Store.activeTrip(IntentData.context) != nil) summary=\(TripActions.lastSummary ?? "-")"
            }
            try? lines.joined(separator: "\n").write(toFile: path, atomically: true, encoding: .utf8)
        }
    }
}
#endif
