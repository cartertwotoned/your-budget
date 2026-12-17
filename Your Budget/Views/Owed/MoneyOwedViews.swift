import SwiftData
import SwiftUI

/// Who a payment is with. With People on: a saved person, someone new (saved), or a one-time name
/// that isn't saved. With People off: just a typed name.
struct CounterpartyPicker: View {
    @Binding var personID: UUID?
    @Binding var typedName: String
    @Binding var mode: Mode
    @Query(sort: \Person.firstName) private var allPeople: [Person]
    @AppStorage(SettingsKey.featurePeople) private var peopleOn = false

    enum Mode: Hashable { case saved, new, oneTime }

    private var people: [Person] { allPeople.filter { !$0.isTrashed } }

    var body: some View {
        if peopleOn {
            Picker("Who", selection: Binding(
                get: { mode == .saved ? personID.map(Choice.person) ?? .none : (mode == .new ? .new : .oneTime) },
                set: { choice in
                    switch choice {
                    case .person(let id): mode = .saved; personID = id
                    case .new: mode = .new; personID = nil
                    case .oneTime: mode = .oneTime; personID = nil
                    case .none: mode = .saved; personID = nil
                    }
                }
            )) {
                Text("Choose…").tag(Choice.none)
                ForEach(people) { Text($0.firstName).tag(Choice.person($0.id)) }
                Text("Add someone new").tag(Choice.new)
                Text("Someone else (don't save)").tag(Choice.oneTime)
            }
            if mode != .saved {
                TextField(mode == .new ? "Their first name" : "Their name", text: $typedName)
                    .textInputAutocapitalization(.words)
            }
        } else {
            TextField("Their name", text: $typedName)
                .textInputAutocapitalization(.words)
        }
    }

    private enum Choice: Hashable { case none, person(UUID), new, oneTime }
}

/// Add or edit one-time money owed, in either direction.
struct MoneyOwedEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var allBudgets: [Budget]
    @AppStorage(SettingsKey.featurePeople) private var peopleOn = false

    private let existing: RecurringItem?
    @State private var owedToMe: Bool
    @State private var amount: Double?
    @State private var reason: String
    @State private var dueDate: Date
    @State private var budgetID: UUID?
    @State private var personID: UUID?
    @State private var typedName: String
    @State private var mode: CounterpartyPicker.Mode
    @State private var countsTowardSpending: Bool
    @State private var remindersOn: Bool
    @State private var confirmDelete = false

    init(owedToMe: Bool = true, person: Person? = nil, budget: Budget? = nil) {
        existing = nil
        _owedToMe = State(initialValue: owedToMe)
        _amount = State(initialValue: nil)
        _reason = State(initialValue: "")
        _dueDate = State(initialValue: Calendar.current.date(byAdding: .day, value: 7, to: Calendar.current.startOfDay(for: .now))!)
        _budgetID = State(initialValue: budget?.id)
        _personID = State(initialValue: person?.id)
        _typedName = State(initialValue: "")
        _mode = State(initialValue: .saved)
        _countsTowardSpending = State(initialValue: true)
        _remindersOn = State(initialValue: true)
    }

    init(item: RecurringItem) {
        existing = item
        _owedToMe = State(initialValue: item.isIncome)
        _amount = State(initialValue: item.amount)
        _reason = State(initialValue: item.name)
        _dueDate = State(initialValue: item.startDate)
        _budgetID = State(initialValue: item.budget?.id)
        _personID = State(initialValue: item.activePerson?.id)
        _typedName = State(initialValue: item.otherPartyName ?? "")
        _mode = State(initialValue: item.activePerson == nil && !(item.otherPartyName ?? "").isEmpty ? .oneTime : .saved)
        _countsTowardSpending = State(initialValue: item.countsTowardSpending)
        _remindersOn = State(initialValue: item.remindersOn)
    }

    private var budgets: [Budget] {
        allBudgets.filter { !$0.isTrashed }.sorted { ($0.sortOrder, $0.createdAt) < ($1.sortOrder, $1.createdAt) }
    }
    private var selectedBudget: Budget? { budgets.first { $0.id == budgetID } ?? budgets.first }
    /// Once money has moved, flipping the direction would turn those payments the wrong way round.
    private var hasPayments: Bool {
        (existing?.entries ?? []).contains { !$0.isTrashed }
    }

    private var hasWho: Bool {
        if peopleOn && mode == .saved { return personID != nil }
        return !typedName.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Direction", selection: $owedToMe) {
                        Text("They owe me").tag(true)
                        Text("I owe them").tag(false)
                    }
                    .pickerStyle(.segmented)
                    .disabled(hasPayments)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                } footer: {
                    if hasPayments {
                        Text("Payments have already been logged, so the direction can't change. Delete this and add it again if it was set up the wrong way.")
                    }
                }
                Section {
                    CounterpartyPicker(personID: $personID, typedName: $typedName, mode: $mode)
                    AmountField(value: $amount)
                        .font(.title2)
                    TextField("What it's for, like \"Concert tickets\"", text: $reason)
                        .textInputAutocapitalization(.sentences)
                    DatePicker("Due", selection: $dueDate, displayedComponents: .date)
                } footer: {
                    if peopleOn && mode == .oneTime {
                        Text("This name is only used here and isn't added to People.")
                    } else if peopleOn && mode == .new {
                        Text("They'll be added to People so you can pick them next time.")
                    }
                }

                Section {
                    if budgets.count > 1 {
                        Picker("Budget", selection: Binding(get: { selectedBudget?.id }, set: { budgetID = $0 })) {
                            ForEach(budgets) { Text($0.name).tag(Optional($0.id)) }
                        }
                    }
                    if owedToMe {
                        if selectedBudget?.isFull == true {
                            ExplainedToggle(
                                title: "Add to my spending money",
                                explanation: countsTowardSpending
                                    ? "When they pay you, it adds to what you can spend in \(selectedBudget?.name ?? "this budget")."
                                    : "Only tracked, so you remember to collect it. It won't change what you can spend.",
                                isOn: $countsTowardSpending
                            )
                        } else {
                            Explanation("\(selectedBudget?.name ?? "This budget") is a Basic budget, so when they pay you it's shown as income and doesn't change your spending limit.")
                        }
                    } else {
                        ExplainedToggle(
                            title: "Take from my spending money",
                            explanation: countsTowardSpending
                                ? "When you pay it, it counts as spending in \(selectedBudget?.name ?? "this budget"). Until then it's included in \"Estimated\"."
                                : "Only tracked, so you remember to pay it. Paying it won't change what you can spend, like when the money comes from somewhere else.",
                            isOn: $countsTowardSpending
                        )
                    }
                    ExplainedToggle(
                        title: "Remind me on the due date",
                        explanation: owedToMe ? "You'll be asked if they've paid you." : "You'll be asked if you've paid them.",
                        isOn: $remindersOn
                    )
                } footer: {
                    Text("It stays on your check-off list, even past the due date, until it's paid. Partial payments are fine.")
                }

                if existing != nil {
                    Section {
                        Button("Delete", role: .destructive) { confirmDelete = true }
                    } footer: {
                        Text("Payments already logged stay in your history. Deleted items go to Recently Deleted.")
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(existing == nil ? "Money owed" : "Edit money owed")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .fontWeight(.semibold)
                        .disabled(!hasWho || (amount ?? 0) <= 0 || selectedBudget == nil)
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

    private func save() {
        guard let amount, amount > 0, let budget = selectedBudget else { return }
        let name = typedName.trimmingCharacters(in: .whitespaces)
        var person: Person?
        var otherName: String?
        if peopleOn {
            switch mode {
            case .saved:
                person = (try? context.fetch(FetchDescriptor<Person>()))?.first { $0.id == personID }
            case .new:
                let created = Person(firstName: name, phone: "")
                context.insert(created)
                person = created
            case .oneTime:
                otherName = name
            }
        } else {
            // Keep a saved person if this was set up with People on; otherwise use the typed name.
            if let existingPerson = existing?.activePerson, name.isEmpty {
                person = existingPerson
            } else {
                otherName = name
            }
        }
        let item = existing ?? RecurringItem(kind: owedToMe ? .income : .expense, name: "", amount: amount, budget: budget)
        let oldDue = existing?.startDate
        Store.configureMoneyOwed(item, owedToMe: owedToMe, amount: amount, reason: reason, dueDate: dueDate, budget: budget,
                                 person: person, otherName: otherName, countsTowardSpending: countsTowardSpending, remindersOn: remindersOn)
        if let oldDue, !Calendar.current.isDate(oldDue, inSameDayAs: item.startDate) {
            // Partial payments made so far still count after the due date moves.
            Store.relinkPayments(item, context: context)
        }
        if existing == nil { context.insert(item) }
        Store.save(context)
        dismiss()
    }
}

/// Everything owed to you or by you that hasn't been fully paid yet.
struct MoneyOwedView: View {
    @Environment(LedgerStore.self) private var ledgerStore
    var person: Person? = nil
    @State private var adding = false
    @State private var checkingOff: Occurrence?
    @State private var editing: RecurringItem?

    var body: some View {
        let ledger = ledgerStore.ledger
        let open = MoneyOwed.open(ledger).filter { person == nil || $0.item.activePerson?.id == person?.id }
        let toMe = open.filter(\.item.isIncome)
        let byMe = open.filter { !$0.item.isIncome }
        let paid = MoneyOwed.recentlyPaid(ledger).filter { person == nil || $0.activePerson?.id == person?.id }
        List {
            Section {
                HStack {
                    total("Owed to you", MoneyOwed.remaining(toMe, ledger), Theme.income)
                    Divider()
                    total("You owe", MoneyOwed.remaining(byMe, ledger), .primary)
                }
                .padding(.vertical, 4)
            }
            section("Owed to you", toMe, ledger: ledger, empty: "Nobody owes you anything right now.")
            section("You owe", byMe, ledger: ledger, empty: "You don't owe anyone right now.")
            if !paid.isEmpty {
                Section("Paid") {
                    ForEach(paid) { item in
                        Button { editing = item } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.name).font(.body.weight(.medium))
                                    Text(item.counterpartyName ?? "").font(.footnote).foregroundStyle(Theme.secondaryText)
                                }
                                Spacer()
                                Label("Paid", systemImage: "checkmark.circle.fill")
                                    .font(.subheadline)
                                    .foregroundStyle(Theme.income)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("Money owed")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { adding = true } label: { Image(systemName: "plus") }
                    .accessibilityLabel("Add money owed")
            }
        }
        .sheet(isPresented: $adding) { MoneyOwedEditor(person: person) }
        .sheet(item: $checkingOff) { CheckOffSheet(occurrence: $0) }
        .sheet(item: $editing) { ItemEditor(item: $0) }
    }

    private func total(_ label: String, _ value: Double, _ color: Color) -> some View {
        VStack(spacing: 4) {
            Text(label).font(.caption).foregroundStyle(Theme.secondaryText)
            MoneyText(value).font(Theme.number(22, weight: .bold)).foregroundStyle(value > 0 ? color : Theme.secondaryText)
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private func section(_ title: String, _ list: [Occurrence], ledger: Ledger, empty: String) -> some View {
        Section(title) {
            if list.isEmpty {
                Text(empty).foregroundStyle(Theme.secondaryText)
            }
            ForEach(list) { occurrence in
                Button { checkingOff = occurrence } label: {
                    OccurrenceRow(occurrence: occurrence, ledger: ledger)
                }
                .buttonStyle(.plain)
                .swipeActions {
                    Button { editing = occurrence.item } label: { Label("Edit", systemImage: "pencil") }
                }
            }
        }
    }
}

enum MoneyOwed {
    /// Unpaid one-time debts (any date), plus this period's unpaid repeating payments with someone.
    static func open(_ ledger: Ledger) -> [Occurrence] {
        let oneTime = ledger.items.filter { $0.isOneTime && !$0.isAutomatic }.compactMap { item -> Occurrence? in
            let due = Calendar.current.startOfDay(for: item.startDate)
            return ledger.isPending(item, on: due) ? Occurrence(item: item, date: due) : nil
        }
        let repeating = ledger.checkOffList().filter { !$0.item.isOneTime && $0.item.counterpartyName != nil }
        return (oneTime + repeating).sorted { $0.date < $1.date }
    }

    /// Fully paid one-time debts from the last 30 days.
    static func recentlyPaid(_ ledger: Ledger) -> [RecurringItem] {
        let cutoff = ledger.now.addingTimeInterval(-30 * 24 * 3600)
        return ledger.items.filter { item in
            guard item.isOneTime else { return false }
            let due = Calendar.current.startOfDay(for: item.startDate)
            guard !ledger.isPending(item, on: due) else { return false }
            let lastPayment = ledger.linkedEntries(item, on: due).map(\.date).max() ?? .distantPast
            return lastPayment >= cutoff
        }
    }

    static func remaining(_ list: [Occurrence], _ ledger: Ledger) -> Double {
        list.reduce(0) { $0 + max(0, ledger.expectedAmount($1.item, on: $1.date) - ledger.paidSoFar($1.item, on: $1.date)) }
    }
}

/// Opens the right editor: the money owed editor for one-time debts with someone, otherwise the bill/income editor.
struct ItemEditor: View {
    let item: RecurringItem

    var body: some View {
        if item.isOneTime && item.counterpartyName != nil {
            MoneyOwedEditor(item: item)
        } else {
            RecurringEditor(item: item)
        }
    }
}
