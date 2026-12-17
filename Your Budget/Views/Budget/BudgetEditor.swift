import SwiftData
import SwiftUI

/// Create or edit a budget.
struct BudgetEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var allBudgets: [Budget]

    private let existing: Budget?
    @State private var name: String
    @State private var colorIndex: Int
    @State private var type: BudgetType
    @State private var amount: Double?
    @State private var rule: PeriodRule
    @State private var rollover: Bool
    @State private var startingBalance: Double?
    @State private var confirmDelete = false
    var onDelete: (() -> Void)?

    init(budget: Budget?, onDelete: (() -> Void)? = nil) {
        existing = budget
        self.onDelete = onDelete
        _name = State(initialValue: budget?.name ?? "")
        _colorIndex = State(initialValue: budget?.colorIndex ?? 1)
        _type = State(initialValue: budget?.type ?? .basic)
        _amount = State(initialValue: budget.map { $0.amount > 0 ? $0.amount : nil } ?? nil)
        var defaultRule = PeriodRule()
        defaultRule.anchor = Calendar.current.startOfDay(for: .now)
        _rule = State(initialValue: budget?.periodRule ?? defaultRule)
        _rollover = State(initialValue: budget?.rollover ?? false)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name, like \"Personal\" or \"Business\"", text: $name)
                        .textInputAutocapitalization(.words)
                } header: {
                    Text("Name")
                }

                Section("Color") {
                    PalettePicker(selection: $colorIndex)
                }

                Section {
                    Picker("Type", selection: $type.animation()) {
                        ForEach(BudgetType.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    if type == .basic {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Spending limit")
                            AmountField(value: $amount)
                                .font(.title2)
                        }
                    }
                } header: {
                    Text("Budget type")
                } footer: {
                    Text(type == .basic
                        ? "Basic: you set a spending limit. Income you log is shown on its own line and doesn't change the limit."
                        : "Full: your income is your budget. Each paycheck you receive adds to what you can spend. Set up your paychecks under \"Income\" on the budget's page.")
                }

                if asksForStartingBalance {
                    Section {
                        AmountField(value: $startingBalance)
                            .font(.title2)
                    } header: {
                        Text("How much do you have to spend right now?")
                    } footer: {
                        Text("Optional. Like the money in your account today. It's added as income called \"Starting balance\", so you're not shown as over budget while you wait for your next paycheck.")
                    }
                }

                PeriodEditor(rule: $rule)

                Section {
                    ExplainedToggle(
                        title: "Roll over leftovers",
                        explanation: rollover
                            ? "Money you don't spend is added to the next period, and overspending is taken out of it. This starts from the current period."
                            : "Each period starts fresh, no matter what happened last time.",
                        isOn: $rollover
                    )
                }

                if existing != nil {
                    Section {
                        Button("Delete budget", role: .destructive) { confirmDelete = true }
                    } footer: {
                        Text("The budget and everything in it go to Recently Deleted for 30 days, where you can restore them.")
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: type) { _, newType in
                // Full budgets work like an account, so leftovers carry forward by default.
                if newType == .full && existing?.type != .full { rollover = true }
            }
            .navigationTitle(existing == nil ? "New budget" : "Edit budget")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .fontWeight(.semibold)
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || (type == .basic && (amount ?? 0) <= 0))
                }
            }
            .confirmationDialog("Delete \"\(existing?.name ?? "")\"?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete budget", role: .destructive) {
                    if let existing { Store.trashLong(existing) }
                    Store.save(context)
                    dismiss()
                    onDelete?()
                }
            }
        }
    }

    private func save() {
        let budget = existing ?? Budget(name: name, type: type, amount: amount ?? 0)
        budget.name = name.trimmingCharacters(in: .whitespaces)
        budget.colorIndex = colorIndex
        // Type, limit, periods and rollover (keeping what has rolled over so far when they change).
        Store.updateBudget(budget, type: type, amount: amount ?? 0, rule: rule, rollover: rollover, context: context)
        if existing == nil {
            budget.sortOrder = (allBudgets.map(\.sortOrder).max() ?? 0) + 1
            context.insert(budget)
        }
        if asksForStartingBalance {
            Store.addStartingBalance(startingBalance, to: budget, context: context)
        }
        Store.save(context)
        dismiss()
    }

    /// Asked when making a Full budget, or switching a Basic budget to Full.
    private var asksForStartingBalance: Bool {
        type == .full && existing?.type != .full
    }
}

/// All the ways a budget's periods can be laid out.
struct PeriodEditor: View {
    @Binding var rule: PeriodRule

    var body: some View {
        Section {
            Picker("Length", selection: $rule.kind.animation()) {
                ForEach(PeriodKind.allCases) { Text($0.label).tag($0) }
            }

            switch rule.kind {
            case .weekly:
                weekdayPicker("Every")
            case .biweekly:
                DatePicker("Starting on", selection: $rule.anchor, displayedComponents: .date)
            case .monthly:
                Picker("Start day", selection: $rule.monthlyRule.animation()) {
                    Text("A date").tag(MonthlyRule.dayOfMonth)
                    Text("A weekday").tag(MonthlyRule.nthWeekday)
                }
                .pickerStyle(.segmented)
                if rule.monthlyRule == .dayOfMonth {
                    Picker("Day of the month", selection: $rule.dayOfMonth) {
                        ForEach(1...31, id: \.self) { Text(PeriodRule.dayWithSuffix($0)).tag($0) }
                    }
                } else {
                    Picker("Which", selection: $rule.ordinal) {
                        ForEach([1, 2, 3, 4, -1], id: \.self) { Text(PeriodRule.ordinalWord($0).capitalized).tag($0) }
                    }
                    weekdayPicker("Weekday")
                }
            case .yearly:
                DatePicker("Starts on", selection: $rule.anchor, displayedComponents: .date)
            case .custom:
                Stepper("Every \(rule.customCount) \(rule.customUnit.label.lowercased())", value: $rule.customCount, in: 1...365)
                Picker("Unit", selection: $rule.customUnit) {
                    ForEach(CustomUnit.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                DatePicker("Starting on", selection: $rule.anchor, displayedComponents: .date)
            }
        } header: {
            Text("Budget period")
        } footer: {
            Text("\(rule.summary). Current period: \(rule.interval(containing: .now).label).")
        }
    }

    private func weekdayPicker(_ title: String) -> some View {
        Picker(title, selection: $rule.weekday) {
            ForEach(1...7, id: \.self) { Text(PeriodRule.weekdayName($0)).tag($0) }
        }
    }
}

/// Set spending limits for categories inside one budget.
struct CategoryLimitsEditor: View {
    let budget: Budget
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Category.sortOrder) private var allCategories: [Category]
    @State private var values: [UUID: Double?] = [:]
    @State private var rollovers: [UUID: Bool] = [:]
    @State private var loaded = false

    private var categories: [Category] { allCategories.filter { !$0.isTrashed } }
    private var total: Double { values.values.reduce(0) { $0 + ($1 ?? 0) } }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(categories) { category in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 12) {
                                IconBadge(systemName: category.icon, color: category.color, size: 30)
                                Text(category.name)
                                Spacer()
                                AmountField("No limit", value: Binding(
                                    get: { values[category.id] ?? nil },
                                    set: { values[category.id] = $0 }
                                ))
                                .multilineTextAlignment(.trailing)
                                .frame(width: 120)
                            }
                            if ((values[category.id] ?? nil) ?? 0) > 0 {
                                Toggle(isOn: Binding(
                                    get: { rollovers[category.id] ?? false },
                                    set: { rollovers[category.id] = $0 }
                                )) {
                                    Text("Roll over leftovers").font(.subheadline)
                                }
                                .padding(.leading, 42)
                            }
                        }
                    }
                } footer: {
                    Text("Leave a category empty for no limit. Limits start over with each new budget period.\n\nWith \"Roll over leftovers\" on, money you don't spend in that category is added to its next limit, and overspending is taken off it. It starts from the current period. It only changes the category's limit, not the budget's total.")
                }

                if budget.type == .basic && total > budget.amount + 0.004 {
                    Section {
                        Label {
                            Text("Your category limits add up to \(Money.format(total)), which is more than this budget's \(Money.format(budget.amount)). That's allowed, but you'd go over your budget if you hit every limit.")
                                .font(.subheadline)
                        } icon: {
                            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.warning)
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Category limits")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }.fontWeight(.semibold)
                }
            }
            .onAppear {
                guard !loaded else { return }
                loaded = true
                for limit in budget.limits ?? [] {
                    if let category = limit.category {
                        values[category.id] = limit.amount
                        rollovers[category.id] = limit.rollover
                    }
                }
            }
        }
    }

    private func save() {
        // Worked out before anything changes, so rollover kept through a new amount uses the old one.
        let ledger = Store.ledger(context)
        for category in categories {
            let value = (values[category.id] ?? nil) ?? 0
            let rollover = rollovers[category.id] ?? false
            var limit = budget.limit(for: category)
            if value <= 0 {
                if let limit { context.delete(limit) }
                continue
            }
            if limit == nil {
                let created = CategoryLimit(amount: value, budget: budget, category: category)
                context.insert(created)
                limit = created
            }
            guard let limit else { continue }
            Store.updateCategoryLimit(limit, amount: value, rollover: rollover, ledger: ledger)
        }
        // Setting a limit (for example from the Categories tab) turns category limits on.
        if categories.contains(where: { ((values[$0.id] ?? nil) ?? 0) > 0 }) {
            UserDefaults.standard.set(true, forKey: SettingsKey.featureCategoryBudgets)
        }
        Store.save(context)
        dismiss()
    }
}
