import SwiftUI
import WidgetKit

// The widgets' setup. What they draw is in Shared/WidgetViews.swift (so the app can preview them too).

struct PaycheckWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "Paycheck", provider: SnapshotProvider()) { entry in
            PaycheckWidgetView(entry: entry).widgetURL(WidgetLinks.home)
        }
        .configurationDisplayName("Next Paycheck")
        .description("How many days until your next paycheck.")
        .supportedFamilies([.accessoryInline, .accessoryCircular, .accessoryRectangular])
    }
}

struct StreakWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "Streak", provider: SnapshotProvider()) { entry in
            StreakWidgetView(entry: entry).widgetURL(WidgetLinks.home)
        }
        .configurationDisplayName("No-Spend Streak")
        .description("Days in a row without spending that counts.")
        .supportedFamilies([.accessoryInline, .accessoryCircular, .accessoryRectangular, .systemSmall])
    }
}

struct BudgetRingWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "BudgetRing", intent: BudgetChoiceIntent.self, provider: BudgetProvider()) { entry in
            BudgetRingWidgetView(entry: entry).widgetURL(WidgetLinks.budget(entry.card?.id))
        }
        .configurationDisplayName("Budget Ring")
        .description("What's left, with spending by category. Show all budgets or pick one.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct SpentWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "Spent", intent: BudgetChoiceIntent.self, provider: BudgetProvider()) { entry in
            SpentWidgetView(entry: entry).widgetURL(WidgetLinks.budget(entry.card?.id))
        }
        .configurationDisplayName("Spent")
        .description("How much you've spent, and whether it's more or less than last time.")
        .supportedFamilies([.systemSmall])
    }
}

struct LeftToSpendWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "LeftToSpend", intent: BudgetChoiceIntent.self, provider: BudgetProvider()) { entry in
            LeftToSpendWidgetView(entry: entry).widgetURL(WidgetLinks.budget(entry.card?.id))
        }
        .configurationDisplayName("Left to Spend")
        .description("What's left, and when your next paycheck comes or your budget resets.")
        .supportedFamilies([.systemSmall, .accessoryCircular, .accessoryRectangular])
    }
}

struct RecentActivityWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "RecentActivity", provider: SnapshotProvider()) { entry in
            RecentActivityWidgetView(entry: entry).widgetURL(WidgetLinks.activity)
        }
        .configurationDisplayName("Recent Activity")
        .description("Your latest spending, income and transfers.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}
