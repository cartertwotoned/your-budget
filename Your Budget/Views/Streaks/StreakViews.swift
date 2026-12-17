import SwiftData
import SwiftUI

struct StreakView: View {
    @Environment(LedgerStore.self) private var ledgerStore
    @Query private var budgets: [Budget]
    @AppStorage(SettingsKey.streakExcludedCategories) private var excludedCategories = ""
    @AppStorage(SettingsKey.streakExcludedItems) private var excludedItems = ""
    @AppStorage(SettingsKey.streakExcludedBudgets) private var excludedBudgets = ""

    var body: some View {
        // The stored values are read so the view refreshes when they change; StreakRules.load decodes them.
        let _ = (excludedCategories, excludedItems, excludedBudgets)
        let ledger = ledgerStore.ledger
        let summary = ledger.streakSummary(rules: StreakRules.load())
        List {
            Section {
                VStack(spacing: 8) {
                    Text("🔥").font(.system(size: 54)).opacity(summary.current >= 2 ? 1 : 0.35)
                    if summary.current >= 2 {
                        Text("\(summary.current) days").font(Theme.number(40, weight: .bold))
                        Text("without unnecessary spending").foregroundStyle(Theme.secondaryText)
                    } else {
                        Text(summary.current == 1 ? "Day 1" : "No streak right now").font(Theme.display(28))
                        Text(summary.current == 1
                            ? "Nothing that counts bought today. Make it through tomorrow too and a streak begins."
                            : "Something that counts was bought today. Tomorrow is a fresh start.")
                            .font(.subheadline)
                            .foregroundStyle(Theme.secondaryText)
                            .multilineTextAlignment(.center)
                    }
                    DayStrip(days: summary.recentDays)
                        .padding(.top, 10)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
            }

            Section("Records") {
                streakRow("Longest streak", summary.longest)
                streakRow("Most recent streak", summary.lastEnded)
                if let entry = summary.endedBy {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("What ended it").font(.footnote).foregroundStyle(Theme.secondaryText)
                        EntryRowLink(entry: entry, showBudget: ledger.budgets.count > 1)
                    }
                    .padding(.vertical, 2)
                }
            }

            Section {
                NavigationLink { StreakSettingsView() } label: {
                    Label("What doesn't count", systemImage: "slider.horizontal.3")
                }
            } footer: {
                Text("A streak is two or more days in a row without buying anything that counts. Bills, money you owe, wishlist savings, and anything you exclude here don't break it. Streaks are worked out from your purchases, so deleting or adding one updates them right away.")
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("No-spend streaks")
    }

    @ViewBuilder
    private func streakRow(_ title: String, _ streak: Streak?) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(streak.map { range($0) } ?? "None yet").font(.footnote).foregroundStyle(Theme.secondaryText)
            }
            Spacer()
            Text(streak.map { "\($0.length) days" } ?? "—").font(Theme.number(17, weight: .semibold))
        }
    }

    private func range(_ streak: Streak) -> String {
        let style = Date.FormatStyle.dateTime.month(.abbreviated).day()
        return "\(streak.start.formatted(style)) – \(streak.end.formatted(style))"
    }
}

/// The last 30 days as dots: filled for clean days, faint for days with spending that counts.
struct DayStrip: View {
    let days: [(day: Date, clean: Bool?)]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 15), spacing: 4) {
                ForEach(Array(days.enumerated()), id: \.offset) { _, day in
                    Circle()
                        .fill(day.clean == true ? Color.orange : Color.primary.opacity(day.clean == nil ? 0.04 : 0.14))
                        .frame(height: 14)
                        .accessibilityLabel("\(day.day.formatted(.dateTime.month().day())): \(day.clean == true ? "no spending" : (day.clean == nil ? "before you started" : "spending"))")
                }
            }
            HStack {
                Text("30 days ago")
                Spacer()
                Text("Today")
            }
            .font(.caption2)
            .foregroundStyle(Theme.secondaryText)
        }
    }
}

/// Choose budgets, categories and items that don't break a streak.
struct StreakSettingsView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Category.sortOrder) private var allCategories: [Category]
    @Query private var allBudgets: [Budget]
    @State private var rules = StreakRules.load()

    private var categories: [Category] { allCategories.filter { !$0.isTrashed } }
    private var budgets: [Budget] {
        allBudgets.filter { !$0.isTrashed }.sorted { ($0.sortOrder, $0.createdAt) < ($1.sortOrder, $1.createdAt) }
    }

    var body: some View {
        List {
            if budgets.count > 1 {
                Section {
                    ForEach(budgets) { budget in
                        Toggle(isOn: binding(budget.id, in: \.excludedBudgets)) {
                            Label { Text(budget.name) } icon: { Circle().fill(budget.color).frame(width: 10, height: 10) }
                        }
                    }
                } header: {
                    Text("Budgets that don't count")
                } footer: {
                    Text("Spending in these budgets never breaks a streak, like a business budget where spending isn't a bad thing.")
                }
            }
            Section {
                if categories.isEmpty {
                    Text("You don't have any categories yet.").foregroundStyle(Theme.secondaryText)
                }
                ForEach(categories) { category in
                    Toggle(isOn: binding(category.id, in: \.excludedCategories)) {
                        Label(category.name, systemImage: category.icon)
                    }
                    if !rules.excludedCategories.contains(category.id) {
                        ForEach(category.activeItems) { item in
                            Toggle(isOn: itemBinding(category, item.name)) {
                                Text(item.name).font(.subheadline)
                            }
                            .padding(.leading, 34)
                        }
                    }
                }
            } header: {
                Text("Categories and items that don't count")
            } footer: {
                Text("Turn on the essentials you can't avoid, like a whole category or single items such as gas or groceries. Buying them won't break your streak. Nothing is turned on to start with.")
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("What doesn't count")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: rules) { _, newRules in
            newRules.save()
            // The streak may be longer or shorter now, so plan its notifications again.
            Notifications.reschedule(context)
        }
    }

    private func binding(_ id: UUID, in path: WritableKeyPath<StreakRules, Set<UUID>>) -> Binding<Bool> {
        Binding(
            get: { rules[keyPath: path].contains(id) },
            set: { on in if on { rules[keyPath: path].insert(id) } else { rules[keyPath: path].remove(id) } }
        )
    }

    private func itemBinding(_ category: Category, _ item: String) -> Binding<Bool> {
        let key = StreakRules.itemKey(categoryID: category.id, item: item)
        return Binding(
            get: { rules.excludedItems.contains(key) },
            set: { on in if on { rules.excludedItems.insert(key) } else { rules.excludedItems.remove(key) } }
        )
    }
}

struct StreakTile: View {
    let ledger: Ledger
    @AppStorage(SettingsKey.streakExcludedCategories) private var excludedCategories = ""
    @AppStorage(SettingsKey.streakExcludedItems) private var excludedItems = ""
    @AppStorage(SettingsKey.streakExcludedBudgets) private var excludedBudgets = ""

    var body: some View {
        let _ = (excludedCategories, excludedItems, excludedBudgets)
        let summary = ledger.streakSummary(rules: StreakRules.load())
        FeatureTile(icon: "flame.fill", title: "No-spend streak", color: .orange) {
            if summary.current >= 2 {
                Text("🔥 \(summary.current) days").font(Theme.number(26, weight: .bold)).minimumScaleFactor(0.6).lineLimit(1)
                Text("Keep it going!").font(.caption).foregroundStyle(Theme.secondaryText)
            } else {
                Text(summary.current == 1 ? "Day 1" : "Not yet").font(Theme.number(24, weight: .bold))
                Text(summary.current == 1 ? "One more day starts a streak" : "Tomorrow's a fresh start")
                    .font(.caption).foregroundStyle(Theme.secondaryText)
            }
            if let longest = summary.longest {
                Text("Longest: \(longest.length) days").font(.caption.weight(.medium))
            }
        }
    }
}
