import AppIntents
import Foundation

// Siri on the watch. Purchases go through the same path as the watch's Log button, so the iPhone adds them with
// the same rules as its own "Log Spending" action.

enum WatchIntentFailure: Error, CustomLocalizedStringResourceConvertible {
    case noBudget
    case badAmount
    case notFound

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .noBudget: "Open Your Budget on your iPhone and create a budget first."
        case .badAmount: "The amount needs to be more than zero."
        case .notFound: "That budget or category couldn't be found. It may have been deleted."
        }
    }
}

/// A category ("Food") or an item inside one ("Fast food"), from the categories the iPhone last sent.
struct WatchSpendingType: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Category or Item"
    static let defaultQuery = WatchSpendingTypeQuery()

    /// "category:<uuid>" or "item:<uuid>".
    var id: String
    var name: String
    var parentName: String?
    var icon: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: parentName.map { "In \($0)" } ?? "Category",
                              image: .init(systemName: icon))
    }

    @MainActor
    static func all() -> [WatchSpendingType] {
        WatchStore.shared.categories.flatMap { category in
            [WatchSpendingType(id: "category:\(category.id)", name: category.name, parentName: nil, icon: category.icon)]
                + category.items.map {
                    WatchSpendingType(id: "item:\($0.id)", name: $0.name, parentName: category.name, icon: category.icon)
                }
        }
    }

    @MainActor
    func resolve() -> (WatchPayload.SpendingCategory, WatchPayload.SpendingItem?)? {
        let parts = id.split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2, let uuid = UUID(uuidString: parts[1]) else { return nil }
        for category in WatchStore.shared.categories {
            if parts[0] == "category", category.id == uuid { return (category, nil) }
            if parts[0] == "item", let item = category.items.first(where: { $0.id == uuid }) { return (category, item) }
        }
        return nil
    }
}

struct WatchSpendingTypeQuery: EntityStringQuery {
    @MainActor func entities(for identifiers: [String]) async throws -> [WatchSpendingType] {
        WatchSpendingType.all().filter { identifiers.contains($0.id) }
    }

    @MainActor func suggestedEntities() async throws -> [WatchSpendingType] {
        WatchSpendingType.all()
    }

    @MainActor func entities(matching string: String) async throws -> [WatchSpendingType] {
        WatchSpendingType.all().filter { $0.name.localizedCaseInsensitiveContains(string) }
    }
}

struct WatchBudgetEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Budget"
    static let defaultQuery = WatchBudgetQuery()

    var id: String
    var name: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }

    @MainActor
    static func all() -> [WatchBudgetEntity] {
        (WatchStore.shared.snapshot?.budgets ?? []).map { WatchBudgetEntity(id: $0.id, name: $0.name) }
    }
}

struct WatchBudgetQuery: EntityStringQuery {
    @MainActor func entities(for identifiers: [String]) async throws -> [WatchBudgetEntity] {
        WatchBudgetEntity.all().filter { identifiers.contains($0.id) }
    }

    @MainActor func suggestedEntities() async throws -> [WatchBudgetEntity] {
        WatchBudgetEntity.all()
    }

    @MainActor func entities(matching string: String) async throws -> [WatchBudgetEntity] {
        WatchBudgetEntity.all().filter { $0.name.localizedCaseInsensitiveContains(string) }
    }
}

struct LogSpendingIntent: AppIntent {
    static let title: LocalizedStringResource = "Log Spending"
    static let description = IntentDescription("Logs a purchase in Your Budget from your watch.")
    static let openAppWhenRun = false

    @Parameter(title: "Amount", description: "How much you spent.", requestValueDialog: "How much did you spend?")
    var amount: Double

    @Parameter(title: "Spent On", description: "A category, or an item inside one. Leave empty for Other.")
    var spentOn: WatchSpendingType?

    @Parameter(title: "Budget", description: "Leave empty to use the budget on the watch's main screen.")
    var budget: WatchBudgetEntity?

    @Parameter(title: "Add Sales Tax", description: "Adds your sales tax rate to the amount.", default: false)
    var addTax: Bool

    static var parameterSummary: some ParameterSummary {
        Summary("Log \(\.$amount) spent on \(\.$spentOn)") {
            \.$budget
            \.$addTax
        }
    }

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let store = WatchStore.shared
        guard amount > 0 else { throw WatchIntentFailure.badAmount }
        guard store.hasBudget else { throw WatchIntentFailure.noBudget }
        let resolved = spentOn?.resolve()
        if spentOn != nil && resolved == nil { throw WatchIntentFailure.notFound }
        let budgetID = budget?.id ?? store.defaultBudget?.id
        guard let card = store.snapshot?.budgets.first(where: { $0.id == budgetID }) else { throw WatchIntentFailure.notFound }

        let log = store.log(amount: amount, addTax: addTax, category: resolved?.0, item: resolved?.1, budgetID: card.id)
        let left = store.leftText(in: card).map { " \($0)." } ?? ""
        return .result(dialog: "Logged \(store.money(log.total)) for \(log.label).\(left)")
    }
}

struct YourBudgetWatchShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: LogSpendingIntent(),
            phrases: [
                "Log spending in \(.applicationName)",
                "Log a purchase in \(.applicationName)",
                "Add spending to \(.applicationName)",
            ],
            shortTitle: "Log Spending",
            systemImageName: "plus.circle"
        )
    }
}
