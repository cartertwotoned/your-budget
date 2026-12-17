import SwiftData
import SwiftUI

/// Add or edit a repeating bill, subscription, paycheck, money someone owes you, or a transfer between budgets.
struct RecurringEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var allBudgets: [Budget]
    @Query(sort: \Category.sortOrder) private var allCategories: [Category]
    @Query(sort: \Person.firstName) private var allPeople: [Person]
    @AppStorage(SettingsKey.featurePeople) private var peopleOn = false
    @AppStorage(SettingsKey.featureTax) private var taxOn = false
    @AppStorage(SettingsKey.taxRate) private var taxRate = 0.0

    private let existing: RecurringItem?
    private let kind: EntryKind
    @State private var name: String
    @State private var amount: Double?
    @State private var isVariable: Bool
    @State private var isAutomatic: Bool
    @State private var budgetID: UUID?
    /// Transfers: the budget the money goes to.
    @State private var transferToID: UUID?
    @State private var categoryID: UUID?
    @State private var itemName: String?
    @State private var personID: UUID?
    @State private var frequency: Frequency
    @State private var startDate: Date
    @State private var monthsInterval: Int
    @State private var endMode: EndMode
    @State private var endDate: Date
    @State private var paymentLimit: Int
    @State private var includeInEstimate: Bool
    @State private var addsTax: Bool
    @State private var remindersOn: Bool
    @State private var countsTowardSpending: Bool
    @State private var splitOn: Bool
    @State private var splitValues: [UUID: Double?]
    @State private var alert: AlertInfo?
    @State private var confirmDelete = false

    enum EndMode: Hashable { case never, onDate, afterPayments }

    struct AlertInfo: Identifiable {
        let id = UUID()
        let title: String
        let message: String
        let closesAfter: Bool
    }

    init(kind: EntryKind, budget: Budget? = nil, person: Person? = nil, transferTo: Budget? = nil) {
        existing = nil
        self.kind = kind
        _transferToID = State(initialValue: transferTo?.id)
        _name = State(initialValue: "")
        _amount = State(initialValue: nil)
        _isVariable = State(initialValue: false)
        // Bills default to automatic; money from other people defaults to check-off.
        _isAutomatic = State(initialValue: person == nil)
        _budgetID = State(initialValue: budget?.id)
        _personID = State(initialValue: person?.id)
        _frequency = State(initialValue: .monthly)
        _startDate = State(initialValue: Calendar.current.startOfDay(for: .now))
        _monthsInterval = State(initialValue: 3)
        _endMode = State(initialValue: .never)
        _endDate = State(initialValue: Calendar.current.date(byAdding: .year, value: 1, to: Calendar.current.startOfDay(for: .now))!)
        _paymentLimit = State(initialValue: 12)
        _includeInEstimate = State(initialValue: true)
        _addsTax = State(initialValue: false)
        _remindersOn = State(initialValue: true)
        _countsTowardSpending = State(initialValue: true)
        _splitOn = State(initialValue: false)
        _splitValues = State(initialValue: [:])
    }

    init(item: RecurringItem) {
        existing = item
        kind = item.kind
        _name = State(initialValue: item.name)
        _amount = State(initialValue: item.isVariable ? nil : item.amount)
        _isVariable = State(initialValue: item.isVariable)
        _isAutomatic = State(initialValue: item.isAutomatic)
        _budgetID = State(initialValue: item.budget?.id)
        _transferToID = State(initialValue: item.transferTo?.id)
        _categoryID = State(initialValue: item.activeCategory?.id)
        _itemName = State(initialValue: item.itemName)
        _personID = State(initialValue: item.activePerson?.id)
        _frequency = State(initialValue: item.frequency)
        _startDate = State(initialValue: item.startDate)
        _monthsInterval = State(initialValue: item.monthsInterval)
        _endMode = State(initialValue: item.paymentLimit > 0 ? .afterPayments : (item.endDate != nil ? .onDate : .never))
        _endDate = State(initialValue: item.endDate ?? Calendar.current.date(byAdding: .year, value: 1, to: item.startDate)!)
        _paymentLimit = State(initialValue: item.paymentLimit > 0 ? item.paymentLimit : 12)
        _includeInEstimate = State(initialValue: item.includeInEstimate)
        _addsTax = State(initialValue: item.addsTax)
        _remindersOn = State(initialValue: item.remindersOn)
        _countsTowardSpending = State(initialValue: item.countsTowardSpending)
        _splitOn = State(initialValue: item.isSplit)
        _splitValues = State(initialValue: item.split.mapValues { Optional($0) })
    }

    private var budgets: [Budget] {
        allBudgets.filter { !$0.isTrashed }.sorted { ($0.sortOrder, $0.createdAt) < ($1.sortOrder, $1.createdAt) }
    }
    private var categories: [Category] { allCategories.filter { !$0.isTrashed } }
    private var people: [Person] { allPeople.filter { !$0.isTrashed } }
    /// Transfers can only come from Full budgets (or the one an existing transfer already uses).
    private var fromChoices: [Budget] { isTransfer ? budgets.filter { $0.isFull || $0.id == existing?.budget?.id } : budgets }
    private var selectedBudget: Budget? { fromChoices.first { $0.id == budgetID } ?? fromChoices.first }
    private var transferChoices: [Budget] { budgets.filter { $0.id != selectedBudget?.id } }
    private var selectedTransferTo: Budget? { transferChoices.first { $0.id == transferToID } ?? transferChoices.first }
    private var selectedCategory: Category? { categories.first { $0.id == categoryID } }
    private var isIncome: Bool { kind == .income }
    private var isTransfer: Bool { kind == .transfer }
    private var isBill: Bool { kind == .expense }
    private var canBeAutomatic: Bool { !isVariable && frequency.hasDate }
    private var frequencies: [Frequency] { isTransfer ? Frequency.allCases.filter { $0 != .once } : Frequency.allCases }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(namePlaceholder, text: $name)
                        .textInputAutocapitalization(.words)
                    if !isVariable {
                        AmountField(value: $amount)
                            .font(.title2)
                    }
                    if !isTransfer {
                        ExplainedToggle(
                            title: "Amount changes each time",
                            explanation: isVariable
                                ? "You'll type in the amount every time you check it off. Before then you can enter an estimate; otherwise the app uses whatever it was last time ($0 until the first time)."
                                : "Turn on for things like an electricity bill or hourly pay, where the amount is different every time.",
                            isOn: $isVariable.animation()
                        )
                    }
                    if isBill && ((taxOn && taxRate > 0) || existing?.addsTax == true) {
                        ExplainedToggle(
                            title: "Add sales tax (\(Tax.rateText(taxRate)))",
                            explanation: addsTax
                                ? (isVariable
                                    ? "Tax is added to whatever amount you enter each time."
                                    : "Each charge counts as \(Money.format(Tax.total(amount ?? 0, rate: taxRate))) with tax. If you change the tax rate later, future charges use the new rate.")
                                : "Turn on if the price you typed is before tax, like subscriptions that show their pre-tax price.",
                            isOn: $addsTax
                        )
                    }
                }

                Section {
                    Picker("How often", selection: $frequency.animation()) {
                        ForEach(frequencies) { Text($0.label).tag($0) }
                    }
                    if frequency == .everyXMonths {
                        Stepper("Every \(monthsInterval) months", value: $monthsInterval, in: 2...11)
                    }
                    if frequency.hasDate {
                        DatePicker("Due date", selection: $startDate, displayedComponents: .date)
                    }
                } footer: {
                    Text(frequency.hasDate
                        ? "Pick the next (or most recent) due date. It repeats from there."
                        : "There's no set day. It shows up on your check-off list once every budget period, and counts when you check it off.")
                }

                if frequency != .once {
                    Section {
                        Picker("Ends", selection: $endMode.animation()) {
                            Text("Never").tag(EndMode.never)
                            Text("On a date").tag(EndMode.onDate)
                            Text("After a number of payments").tag(EndMode.afterPayments)
                        }
                        switch endMode {
                        case .never:
                            EmptyView()
                        case .onDate:
                            DatePicker("Last payment on or before", selection: $endDate, in: startDate..., displayedComponents: .date)
                        case .afterPayments:
                            Stepper("\(paymentLimit) payment\(paymentLimit == 1 ? "" : "s")", value: $paymentLimit, in: 1...600)
                        }
                    } footer: {
                        Text(endFooter)
                    }
                }

                Section {
                    ExplainedToggle(
                        title: isTransfer ? "Move automatically" : (isIncome ? "Add automatically" : "Pay automatically"),
                        explanation: automaticExplanation,
                        isOn: Binding(
                            get: { canBeAutomatic && isAutomatic },
                            set: { newValue in withAnimation { isAutomatic = newValue } }
                        )
                    )
                    .disabled(!canBeAutomatic)
                    if !isAutomatic || !canBeAutomatic, frequency.hasDate {
                        ExplainedToggle(
                            title: "Remind me on the due date",
                            explanation: isTransfer
                                ? "You'll get a notification reminding you to move it."
                                : (isIncome
                                    ? "You'll get a notification asking if the money came in."
                                    : "You'll get a notification asking if you've paid it."),
                            isOn: $remindersOn
                        )
                    }
                    if isBill {
                        ExplainedToggle(
                            title: "Include in my estimate",
                            explanation: "Counts toward \"Estimated\" before it's paid, so you can see what this period will really cost. Turn off for things you only pay some of the time.",
                            isOn: $includeInEstimate
                        )
                    }
                }

                if isTransfer {
                    transferSection
                } else {
                Section("Where it goes") {
                    if budgets.count > 1 && !(isIncome && splitOn) {
                        Picker("Budget", selection: Binding(get: { selectedBudget?.id }, set: { budgetID = $0 })) {
                            ForEach(budgets) { Text($0.name).tag(Optional($0.id)) }
                        }
                    }
                    if !isIncome {
                        Picker("Category", selection: $categoryID) {
                            Text("Other").tag(UUID?.none)
                            ForEach(categories) { category in
                                Label(category.name, systemImage: category.icon).tag(Optional(category.id))
                            }
                        }
                        .onChange(of: categoryID) { _, _ in itemName = nil }
                        if let category = selectedCategory, !category.activeItems.isEmpty {
                            Picker("Item", selection: $itemName) {
                                Text("None").tag(String?.none)
                                ForEach(category.activeItems) { Text($0.name).tag(Optional($0.name)) }
                            }
                        }
                    }
                    if peopleOn && !people.isEmpty {
                        Picker(isIncome ? "Who pays you" : "Who you pay", selection: $personID) {
                            Text("Nobody").tag(UUID?.none)
                            ForEach(people) { Text($0.firstName).tag(Optional($0.id)) }
                        }
                    }
                    if isIncome {
                        if splitOn && budgets.count > 1 || selectedBudget?.isFull == true {
                            ExplainedToggle(
                                title: "Add to my spending money",
                                explanation: countsTowardSpending
                                    ? (splitOn && budgets.count > 1
                                        ? "Increases what you can spend in any Full budgets it's split into. Basic budgets just show it on its own line."
                                        : "Increases how much you can spend in \(selectedBudget?.name ?? "this budget").")
                                    : "Only tracked, so you remember to collect it. It won't change how much you can spend.",
                                isOn: $countsTowardSpending
                            )
                        } else {
                            Explanation("\(selectedBudget?.name ?? "This budget") is a Basic budget, so this income is shown on its own line and doesn't change your spending limit.")
                        }
                    }
                }
                }

                if isIncome && budgets.count > 1 {
                    splitSection
                }

                if existing != nil {
                    Section {
                        Button("Delete", role: .destructive) { confirmDelete = true }
                    } footer: {
                        Text("Anything already logged from this stays in your history. Deleted items go to Recently Deleted in Settings.")
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .fontWeight(.semibold)
                        .disabled(!canSave)
                }
            }
            .alert(item: $alert) { info in
                Alert(title: Text(info.title), message: Text(info.message), dismissButton: .default(Text("OK")) {
                    if info.closesAfter { dismiss() }
                })
            }
            .confirmationDialog("Delete \"\(name)\"?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    if let existing { Store.trash(existing) }
                    Store.save(context)
                    dismiss()
                }
            }
        }
    }

    private var title: String {
        if isTransfer { return existing == nil ? "Repeating transfer" : "Edit transfer" }
        switch (existing == nil, isIncome) {
        case (true, false): return "New bill"
        case (true, true): return "Expected income"
        case (false, false): return "Edit bill"
        case (false, true): return "Edit income"
        }
    }

    private var namePlaceholder: String {
        if isTransfer { return "Name (optional), like \"Savings\"" }
        return isIncome ? "Name, like \"Paycheck\" or \"Rent from Alex\"" : "Name, like \"Netflix\" or \"Phone bill\""
    }

    /// From and to, for transfers.
    private var transferSection: some View {
        Section {
            Picker("From", selection: Binding(get: { selectedBudget?.id }, set: { budgetID = $0 })) {
                ForEach(fromChoices) { Text($0.name).tag(Optional($0.id)) }
            }
            Picker("To", selection: Binding(get: { selectedTransferTo?.id }, set: { transferToID = $0 })) {
                ForEach(transferChoices) { Text($0.name).tag(Optional($0.id)) }
            }
        } header: {
            Text("Where it goes")
        } footer: {
            if fromChoices.isEmpty {
                Text("Only Full budgets can move money out. Make one of your budgets a Full budget first.")
            } else if let from = selectedBudget, let to = selectedTransferTo {
                Text("Moving money isn't spending or income. Each time, it lowers what's left in \(from.name) and raises it in \(to.name)\(to.isFull ? "" : " (as a Basic budget, its limit goes up for that period)"). If \(from.name) doesn't have enough left, it still moves and \(from.name) shows as over budget.")
            } else {
                Text("You need at least two budgets to move money between them.")
            }
        }
    }

    private var automaticExplanation: String {
        if isTransfer {
            if !frequency.hasDate { return "Transfers without a set date have to be checked off, so they can't be automatic." }
            return isAutomatic
                ? "Moves on its own on each date, like an automatic transfer to savings."
                : "Only moves once you check it off, so you decide each time. Good if you move the money yourself at your bank."
        }
        if isVariable { return "Amounts that change have to be typed in, so they can't be automatic." }
        if !frequency.hasDate { return "Items without a set date have to be checked off, so they can't be automatic." }
        if isIncome {
            return isAutomatic
                ? "Added for you on each due date, like a salary that always arrives."
                : "You check it off when the money actually arrives. Good for money from other people."
        }
        return isAutomatic
            ? "Counts on its own on each due date. Use this for things that are charged without you doing anything, like subscriptions."
            : "Only counts once you check it off, so it only affects the periods you actually pay it. Good for bills you pay by hand or only some months."
    }

    private var draftRecurrence: Recurrence {
        Recurrence(
            frequency: frequency,
            start: startDate,
            monthsInterval: monthsInterval,
            endDate: endMode == .onDate ? endDate : nil,
            paymentLimit: endMode == .afterPayments ? paymentLimit : nil
        )
    }

    private var endFooter: String {
        switch endMode {
        case .never:
            return "Useful for things with an end, like a financing plan or a contract. Choose when the last payment is."
        case .onDate, .afterPayments:
            let rule = selectedBudget?.periodRule
            let recurrence = draftRecurrence
            guard let last = recurrence.lastDate(budgetRule: rule) else { return "" }
            let left = recurrence.remainingCount(from: .now, budgetRule: rule) ?? 0
            let counting = endMode == .afterPayments ? " Counting starts with the due date above." : ""
            if left == 0 { return "The last payment was \(last.formatted(date: .abbreviated, time: .omitted)), so this has ended.\(counting)" }
            return "Last payment: \(last.formatted(date: .abbreviated, time: .omitted)). \(left) payment\(left == 1 ? "" : "s") left, including any due today.\(counting) After that it stops counting and stays in your list marked \"Ended\"."
        }
    }

    private var canSave: Bool {
        (isTransfer || !name.trimmingCharacters(in: .whitespaces).isEmpty)
            && (isVariable || (amount ?? 0) > 0)
            && selectedBudget != nil
            && (!isTransfer || selectedTransferTo != nil)
    }

    // MARK: - Split

    private var splitSection: some View {
        Section {
            ExplainedToggle(
                title: "Split between budgets",
                explanation: "Divide this income between your budgets by percentage, like 50% to Personal and 50% to Business.",
                isOn: $splitOn.animation()
            )
            if splitOn {
                ForEach(budgets) { budget in
                    HStack {
                        Circle().fill(budget.color).frame(width: 10, height: 10)
                        Text(budget.name)
                        Spacer()
                        TextField("0", value: Binding(
                            get: { splitValues[budget.id] ?? nil },
                            set: { splitValues[budget.id] = $0 }
                        ), format: .number)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 70)
                        Text("%").foregroundStyle(Theme.secondaryText)
                    }
                }
                HStack {
                    Text("Total")
                    Spacer()
                    Text("\(SplitMath.format(splitTotal))%")
                        .foregroundStyle(abs(splitTotal - 100) < 0.01 ? Theme.income : Theme.secondaryText)
                        .monospacedDigit()
                }
                .font(.subheadline.weight(.semibold))
            }
        } footer: {
            if splitOn {
                Text("Percentages need to add up to 100%. If you're up to 15% short, the app shares the gap evenly between the budgets you've filled in. Leave a budget empty or at 0 to leave it out.")
            }
        }
    }

    private var splitTotal: Double {
        budgets.reduce(0) { $0 + ((splitValues[$1.id] ?? nil) ?? 0) }
    }

    // MARK: - Save

    private func save() {
        guard let budget = selectedBudget else { return }
        var finalSplit: [UUID: Double] = [:]
        var notice: String?

        if isIncome && splitOn && budgets.count > 1 {
            let values = budgets.map { (splitValues[$0.id] ?? nil) ?? 0 }
            switch SplitMath.normalize(values) {
            case .error(let message):
                alert = AlertInfo(title: "Check the percentages", message: message, closesAfter: false)
                return
            case .ok(let adjusted, let addedEach):
                for (index, b) in budgets.enumerated() where adjusted[index] > 0 {
                    finalSplit[b.id] = adjusted[index]
                }
                if addedEach > 0 {
                    notice = "Your percentages added up to \(SplitMath.format(values.reduce(0, +)))%, so we added \(SplitMath.format(addedEach))% to each budget to make 100%."
                }
            }
        }

        let item = existing ?? RecurringItem(kind: kind, name: name, amount: amount ?? 0, budget: budget)
        let wasAutomatic = existing?.isAutomatic ?? false
        let oldSchedule = existing?.recurrence
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        item.name = isTransfer && trimmed.isEmpty ? "To \(selectedTransferTo?.name ?? "another budget")" : trimmed
        item.amount = isVariable ? 0 : (amount ?? 0)
        item.isVariable = isTransfer ? false : isVariable
        item.isAutomatic = canBeAutomatic && isAutomatic
        item.frequency = frequency
        item.startDate = Calendar.current.startOfDay(for: startDate)
        item.monthsInterval = monthsInterval
        item.endDate = frequency != .once && endMode == .onDate ? Calendar.current.startOfDay(for: endDate) : nil
        item.paymentLimit = frequency != .once && endMode == .afterPayments ? paymentLimit : 0
        item.includeInEstimate = isBill ? includeInEstimate : true
        item.addsTax = isBill ? addsTax : false
        item.remindersOn = remindersOn
        item.countsTowardSpending = isIncome ? countsTowardSpending : true
        item.category = isBill ? selectedCategory : nil
        item.itemName = isBill ? itemName : nil
        item.person = isTransfer ? nil : people.first { $0.id == personID }
        item.transferTo = isTransfer ? selectedTransferTo : nil
        item.split = finalSplit
        // With a split, the first budget that gets a share is the "main" one.
        if let main = budgets.first(where: { (finalSplit[$0.id] ?? 0) > 0 }) {
            item.budget = main
        } else {
            item.budget = budget
        }
        if item.isAutomatic && (existing == nil || !wasAutomatic) {
            item.lastPostedThrough = Store.startOfPosting(for: item)
        }
        if let oldSchedule, oldSchedule != item.recurrence {
            // Payments already made follow the item to its new due dates.
            Store.relinkPayments(item, context: context)
        }
        if existing == nil { context.insert(item) }
        Store.save(context)

        if let notice {
            alert = AlertInfo(title: "Split adjusted", message: notice, closesAfter: true)
        } else {
            dismiss()
        }
    }
}
