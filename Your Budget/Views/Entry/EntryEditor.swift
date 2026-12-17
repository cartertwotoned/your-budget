import SwiftData
import SwiftUI

/// Log or edit spending or income.
struct EntryEditor: View {
    @Environment(LedgerStore.self) private var ledgerStore
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var allBudgets: [Budget]
    @Query(sort: \Category.sortOrder) private var allCategories: [Category]
    @Query(sort: \Person.firstName) private var allPeople: [Person]
    @AppStorage(SettingsKey.featurePeople) private var peopleOn = false
    @AppStorage(SettingsKey.featureTax) private var taxOn = false

    private let existing: Entry?
    @State private var kind: EntryKind
    @State private var amount: Double?
    @State private var budgetID: UUID?
    @State private var categoryID: UUID?
    @State private var itemName: String?
    @State private var personID: UUID?
    @State private var note: String
    @State private var date: Date
    @State private var countsTowardSpending: Bool
    @State private var addTax: Bool
    /// Entries keep the rate they were logged with, even if the setting changes later.
    @State private var taxRate: Double
    @State private var confirmDelete = false
    /// New entries only: the "Re-log" tab, listing recent purchases to log again.
    @State private var showingRelog = false

    init(kind: EntryKind, budget: Budget? = nil, category: Category? = nil, person: Person? = nil, date: Date = .now) {
        existing = nil
        _kind = State(initialValue: kind)
        _amount = State(initialValue: nil)
        _budgetID = State(initialValue: budget?.id)
        _categoryID = State(initialValue: category?.id)
        _personID = State(initialValue: person?.id)
        _note = State(initialValue: "")
        _date = State(initialValue: date)
        _countsTowardSpending = State(initialValue: true)
        _addTax = State(initialValue: false)
        _taxRate = State(initialValue: Tax.rate)
    }

    /// A new purchase copied from an earlier one, dated now.
    init(relogging entry: Entry) {
        existing = nil
        _kind = State(initialValue: .expense)
        _amount = State(initialValue: entry.baseAmount)
        _budgetID = State(initialValue: entry.budget?.id)
        _categoryID = State(initialValue: entry.activeCategory?.id)
        _itemName = State(initialValue: entry.itemName)
        _personID = State(initialValue: entry.activePerson?.id)
        _note = State(initialValue: entry.note)
        _date = State(initialValue: .now)
        _countsTowardSpending = State(initialValue: true)
        _addTax = State(initialValue: entry.hasTax)
        _taxRate = State(initialValue: Tax.rate > 0 ? Tax.rate : entry.taxRate)
    }

    init(entry: Entry) {
        existing = entry
        _kind = State(initialValue: entry.kind)
        _amount = State(initialValue: entry.baseAmount)
        _budgetID = State(initialValue: entry.budget?.id)
        _categoryID = State(initialValue: entry.activeCategory?.id)
        _itemName = State(initialValue: entry.itemName)
        _personID = State(initialValue: entry.activePerson?.id)
        _note = State(initialValue: entry.note)
        _date = State(initialValue: entry.date)
        _countsTowardSpending = State(initialValue: entry.countsTowardSpending)
        _addTax = State(initialValue: entry.hasTax)
        _taxRate = State(initialValue: entry.hasTax ? entry.taxRate : Tax.rate)
    }

    private var budgets: [Budget] {
        allBudgets.filter { !$0.isTrashed }.sorted { ($0.sortOrder, $0.createdAt) < ($1.sortOrder, $1.createdAt) }
    }
    private var categories: [Category] { allCategories.filter { !$0.isTrashed } }
    private var people: [Person] { allPeople.filter { !$0.isTrashed } }
    private var selectedBudget: Budget? { budgets.first { $0.id == budgetID } ?? budgets.first }
    private var selectedCategory: Category? { categories.first { $0.id == categoryID } }
    private var showsTax: Bool { kind == .expense && ((taxOn && taxRate > 0) || existing?.hasTax == true) }
    private var appliesTax: Bool { showsTax && addTax && taxRate > 0 }
    private var total: Double? { amount.map { appliesTax ? Tax.total($0, rate: taxRate) : $0 } }
    /// Income dated in the future is an estimate until its day comes and the real amount is confirmed.
    /// A payment that checked off a bill or expected income (it stays tied to that due date).
    private var isLinkedPayment: Bool { existing?.recurringItem != nil }
    /// Income dated in the future is an estimate until its day comes and the real amount is confirmed.
    /// Payments that checked something off are real money, so they never become estimates.
    private var isFutureIncome: Bool { Entry.shouldBeEstimate(kind: kind, date: date, isLinkedPayment: isLinkedPayment) }
    private var isConfirming: Bool { existing?.isEstimate == true && !isFutureIncome }

    var body: some View {
        NavigationStack {
            Form {
                if existing == nil {
                    Section {
                        Picker("Type", selection: Binding(
                            get: { showingRelog ? Tab.relog : (kind == .income ? Tab.income : Tab.spending) },
                            set: { tab in
                                withAnimation {
                                    showingRelog = tab == .relog
                                    if tab != .relog { kind = tab == .income ? .income : .expense }
                                }
                            }
                        )) {
                            Text("Spending").tag(Tab.spending)
                            Text("Income").tag(Tab.income)
                            Text("Re-log").tag(Tab.relog)
                        }
                        .pickerStyle(.segmented)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                    }
                }
                if showingRelog {
                    relogSection
                } else {
                Section {
                    AmountField(value: $amount, large: true, autoFocus: existing == nil)
                        .padding(.vertical, 8)
                } footer: {
                    if let item = existing?.recurringItem {
                        if let due = existing?.occurrenceDate {
                            Text("This is the payment for \"\(item.name)\" due \(due.shortDay). Editing it here only changes this payment. To change when \(item.name) is due, edit it under Income or Bills on the budget's page.")
                        } else {
                            Text("This came from \"\(item.name)\". Editing it here only changes this one time.")
                        }
                    }
                }

                if showsTax {
                    Section {
                        Toggle("Add sales tax (\(Tax.rateText(taxRate)))", isOn: $addTax.animation())
                        if appliesTax, let amount, let total {
                            HStack {
                                Text("\(Money.format(amount)) + \(Money.format(total - amount)) tax")
                                    .foregroundStyle(Theme.secondaryText)
                                Spacer()
                                Text("= \(Money.format(total))").fontWeight(.semibold)
                            }
                            .font(.subheadline)
                        }
                    } footer: {
                        Text(addTax ? "The total with tax is what counts toward your budget." : "Check this if the price you typed doesn't include tax yet.")
                    }
                }

                if isFutureIncome || isConfirming {
                    Section {
                        Label {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(isConfirming ? "Confirm the real amount" : "This is an estimate").font(.subheadline.weight(.semibold))
                                Text(isConfirming
                                    ? "You estimated \(Money.format(existing?.amount ?? 0)). Change it to what you actually received, then tap Confirm. It counts once confirmed."
                                    : "The date is in the future, so this is saved as expected income. It isn't spendable yet. On \(date.shortDay) you'll be asked to confirm the real amount.")
                                    .font(.footnote)
                                    .foregroundStyle(Theme.secondaryText)
                            }
                        } icon: {
                            Image(systemName: isConfirming ? "checkmark.seal" : "clock.badge.questionmark").foregroundStyle(Theme.warning)
                        }
                    }
                }

                if budgets.count > 1 {
                    Section {
                        Picker("Budget", selection: Binding(get: { selectedBudget?.id }, set: { budgetID = $0 })) {
                            ForEach(budgets) { budget in
                                Text(budget.name).tag(Optional(budget.id))
                            }
                        }
                    }
                }

                if kind == .expense {
                    categorySection
                }

                if kind == .income, selectedBudget?.isFull == true {
                    Section {
                        ExplainedToggle(
                            title: "Add to my spending money",
                            explanation: countsTowardSpending
                                ? "This income increases how much you can spend in \(selectedBudget?.name ?? "this budget")."
                                : "This income is only tracked. Your spending money stays the same. Useful for money that's already set aside, like a roommate's share of rent.",
                            isOn: $countsTowardSpending
                        )
                    }
                } else if kind == .income {
                    Section {
                        Explanation("\(selectedBudget?.name ?? "This budget") is a Basic budget, so income is shown on its own line and doesn't change your spending limit.")
                    }
                }

                Section {
                    TextField(kind == .expense ? "What was it? (optional)" : "Where's it from? (optional)", text: $note)
                    if isLinkedPayment {
                        DatePicker("Date and time", selection: $date, in: ...Date.now)
                    } else {
                        DatePicker("Date and time", selection: $date)
                    }
                    if peopleOn && !people.isEmpty {
                        Picker("Person", selection: $personID) {
                            Text("None").tag(UUID?.none)
                            ForEach(people) { person in
                                Text(person.firstName).tag(Optional(person.id))
                            }
                        }
                    }
                }

                if existing != nil {
                    Section {
                        Button("Delete", role: .destructive) { confirmDelete = true }
                    } footer: {
                        Text("Deleted items go to Recently Deleted in Settings, where you can restore them.")
                    }
                }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isConfirming ? "Confirm" : "Save") { save() }
                        .fontWeight(.semibold)
                        .disabled(showingRelog || (amount ?? 0) <= 0 || selectedBudget == nil)
                }
            }
            .confirmationDialog("Delete this?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    if let existing { Store.trash(existing) }
                    Store.save(context)
                    dismiss()
                }
            }
        }
    }

    private enum Tab: Hashable { case spending, income, relog }

    /// Recent everyday purchases, newest first, without repeats. Tapping one fills in the form, dated now.
    private var relogSection: some View {
        let recent = Self.recentPurchases(ledgerStore.ledger)
        return Section {
            if recent.isEmpty {
                Text("Purchases you log will show up here, so you can log them again in one tap.")
                    .foregroundStyle(Theme.secondaryText)
            }
            ForEach(recent) { entry in
                Button { relog(entry) } label: {
                    EntryRow(entry: entry, showBudget: budgets.count > 1)
                }
                .buttonStyle(.plain)
            }
        } header: {
            Text("Recent purchases")
        } footer: {
            if !recent.isEmpty {
                Text("Tap one to log it again with today's date. You can change anything before saving.")
            }
        }
    }

    /// Up to 25 purchases that can be logged again, skipping ones that are the same as a newer one.
    static func recentPurchases(_ ledger: Ledger) -> [Entry] {
        var seen = Set<String>()
        var result: [Entry] = []
        for entry in ledger.entriesNewestFirst where entry.canRelog && entry.date <= ledger.now {
            let key = "\(entry.note)|\(entry.itemName ?? "")|\(entry.activeCategory?.id.uuidString ?? "")|\(entry.budget?.id.uuidString ?? "")|\(entry.baseAmount)"
            guard seen.insert(key).inserted else { continue }
            result.append(entry)
            if result.count == 25 { break }
        }
        return result
    }

    private func relog(_ entry: Entry) {
        withAnimation {
            kind = .expense
            amount = entry.baseAmount
            budgetID = entry.budget?.id
            categoryID = entry.activeCategory?.id
            itemName = entry.itemName
            personID = entry.activePerson?.id
            note = entry.note
            date = .now
            addTax = entry.hasTax
            taxRate = Tax.rate > 0 ? Tax.rate : entry.taxRate
            showingRelog = false
        }
    }

    private var title: String {
        if isConfirming { return "Confirm income" }
        if existing != nil { return kind == .expense ? "Edit spending" : "Edit income" }
        return kind == .expense ? "Log spending" : "Log income"
    }

    private var categorySection: some View {
        Section {
            FlowLayout(spacing: 8) {
                ForEach(categories) { category in
                    Chip(title: category.name, icon: category.icon, color: category.color, selected: categoryID == category.id) {
                        if categoryID == category.id {
                            categoryID = nil
                        } else {
                            categoryID = category.id
                        }
                        itemName = nil
                    }
                }
            }
            .padding(.vertical, 6)

            if let category = selectedCategory, !category.activeItems.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Item (optional)").font(.footnote).foregroundStyle(Theme.secondaryText)
                    FlowLayout(spacing: 8) {
                        ForEach(category.activeItems) { item in
                            Chip(title: item.name, color: category.color, selected: itemName == item.name) {
                                itemName = itemName == item.name ? nil : item.name
                            }
                        }
                    }
                }
                .padding(.vertical, 6)
            }
        } header: {
            Text("Category")
        } footer: {
            Text(selectedCategory == nil ? "Optional. Anything without a category is grouped under \"Other\"." : "Tap again to remove the category.")
        }
    }

    private func save() {
        guard let amount, amount > 0, let budget = selectedBudget else { return }
        let entry = existing ?? Entry(kind: kind, amount: amount, date: date, budget: budget)
        entry.kind = kind
        if appliesTax {
            entry.preTaxAmount = amount
            entry.taxRate = taxRate
            entry.amount = Tax.total(amount, rate: taxRate)
        } else {
            entry.amount = amount
            entry.taxRate = 0
            entry.preTaxAmount = 0
        }
        entry.isEstimate = isFutureIncome
        entry.date = date
        entry.budget = budget
        entry.note = note.trimmingCharacters(in: .whitespaces)
        entry.category = kind == .expense ? selectedCategory : nil
        entry.itemName = kind == .expense ? itemName : nil
        entry.person = people.first { $0.id == personID }
        if kind == .income {
            entry.countsTowardSpending = budget.isFull ? countsTowardSpending : true
        } else if existing?.isExpense != true {
            // Paying back tracked-only money owed keeps its setting when edited; everything else is spending.
            entry.countsTowardSpending = true
        }
        if existing == nil { context.insert(entry) }
        Store.save(context)
        dismiss()
    }
}

/// Every logged entry, grouped by day, with search and filters.
struct AllActivityView: View {
    @Environment(LedgerStore.self) private var ledgerStore
    @Environment(\.modelContext) private var context
    @Query private var budgets: [Budget]
    @State private var search = ""
    @State private var filter = ActivityFilter()

    private var activeBudgets: [Budget] {
        budgets.filter { !$0.isTrashed }.sorted { ($0.sortOrder, $0.createdAt) < ($1.sortOrder, $1.createdAt) }
    }

    private var visible: [Entry] {
        let ledger = ledgerStore.ledger
        let interval = filter.interval(budgets: activeBudgets, now: ledger.now)
        return ledger.entriesNewestFirst.filter { entry in
            guard filter.matches(entry, in: interval) else { return false }
            guard !search.isEmpty else { return true }
            return entry.displayTitle.localizedCaseInsensitiveContains(search)
                || entry.activeCategory.displayName.localizedCaseInsensitiveContains(search)
                || (entry.budget?.name.localizedCaseInsensitiveContains(search) ?? false)
                || (entry.itemName?.localizedCaseInsensitiveContains(search) ?? false)
        }
    }

    var body: some View {
        let list = visible
        let groups = Dictionary(grouping: list) { Calendar.current.startOfDay(for: $0.date) }
        let days = groups.keys.sorted(by: >)
        List {
            Section {
                ActivityFilterBar(filter: $filter)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
                if filter.isActive || !search.isEmpty {
                    Text(summary(list))
                        .font(.subheadline)
                        .foregroundStyle(Theme.secondaryText)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 4, leading: 4, bottom: 0, trailing: 0))
                }
            }
            if days.isEmpty {
                Text(search.isEmpty && !filter.isActive ? "Nothing logged yet." : "No matches.")
                    .foregroundStyle(Theme.secondaryText)
            }
            ForEach(days, id: \.self) { day in
                Section(day.formatted(.dateTime.weekday(.wide).month(.wide).day().year())) {
                    ForEach(groups[day] ?? []) { entry in
                        EntryRowLink(entry: entry, showBudget: activeBudgets.count > 1, budget: activeBudgets.first { $0.id == filter.budgetID })
                            .swipeActions {
                                Button(role: .destructive) {
                                    Store.trash(entry)
                                    Store.save(context)
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .searchable(text: $search, prompt: "Search activity")
        .navigationTitle("All activity")
    }

    /// "12 results · $186.40 spent · $50.00 income"
    private func summary(_ list: [Entry]) -> String {
        var parts = [list.count == 1 ? "1 result" : "\(list.count) results"]
        let spent = list.filter(\.isCountedSpending).reduce(0) { $0 + $1.countedAmount }
        let income = list.filter(\.isIncome).reduce(0) { $0 + $1.amount }
        if spent > 0.004 || income < 0.005 { parts.append("\(Money.format(spent)) spent") }
        if income > 0.004 { parts.append("\(Money.format(income)) income") }
        return parts.joined(separator: " · ")
    }
}
