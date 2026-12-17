import AppIntents
import SwiftUI
import WidgetKit

// MARK: - Choosing a budget

/// "Overview" or one budget, picked with Edit Widget.
struct BudgetOption: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Budget"
    static let defaultQuery = BudgetOptionQuery()

    var id: String
    var name: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }

    static let overview = BudgetOption(id: WidgetShared.overviewID, name: "Overview (all budgets)")
}

struct BudgetOptionQuery: EntityQuery {
    func all() -> [BudgetOption] {
        let budgets = WidgetShared.load()?.budgets ?? []
        return [.overview] + budgets.map { BudgetOption(id: $0.id, name: $0.name) }
    }

    func entities(for identifiers: [String]) async throws -> [BudgetOption] {
        all().filter { identifiers.contains($0.id) }
    }

    func suggestedEntities() async throws -> [BudgetOption] { all() }

    func defaultResult() async -> BudgetOption? { .overview }
}

struct BudgetChoiceIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Choose a Budget"
    static let description = IntentDescription("Show all your budgets together, or just one.")
    static let isDiscoverable = false

    @Parameter(title: "Budget")
    var budget: BudgetOption?

    init() {}
}

struct SnapshotProvider: TimelineProvider {
    func placeholder(in context: Context) -> SnapshotEntry { SnapshotEntry(date: .now, snapshot: WidgetTimeline.sample) }

    func getSnapshot(in context: Context, completion: @escaping (SnapshotEntry) -> Void) {
        completion(context.isPreview ? WidgetTimeline.preview() : SnapshotEntry(date: .now, snapshot: WidgetShared.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SnapshotEntry>) -> Void) {
        completion(Timeline(entries: WidgetTimeline.entries(WidgetShared.load(), budgetID: nil), policy: .atEnd))
    }
}

struct BudgetProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> SnapshotEntry { SnapshotEntry(date: .now, snapshot: WidgetTimeline.sample) }

    func snapshot(for configuration: BudgetChoiceIntent, in context: Context) async -> SnapshotEntry {
        context.isPreview ? WidgetTimeline.preview(budgetID: configuration.budget?.id)
            : SnapshotEntry(date: .now, snapshot: WidgetShared.load(), budgetID: configuration.budget?.id)
    }

    func timeline(for configuration: BudgetChoiceIntent, in context: Context) async -> Timeline<SnapshotEntry> {
        Timeline(entries: WidgetTimeline.entries(WidgetShared.load(), budgetID: configuration.budget?.id), policy: .atEnd)
    }
}

