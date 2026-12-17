import SwiftData
import SwiftUI

// MARK: - List

struct WishlistView: View {
    @Environment(LedgerStore.self) private var ledgerStore
    @Environment(\.modelContext) private var context
    @Query private var items: [RecurringItem]
    @Query(sort: \WishlistItem.createdAt) private var wishlist: [WishlistItem]
    @State private var adding = false
    @State private var addingMoney: WishlistItem?
    @State private var buying: WishlistItem?

    var body: some View {
        let ledger = ledgerStore.ledger
        let open = ledger.openWishlist
        let bought = ledger.wishlist.filter(\.isBought).sorted { ($0.boughtAt ?? .distantPast) > ($1.boughtAt ?? .distantPast) }
        List {
            if open.isEmpty {
                ContentUnavailableView {
                    Label("Your wishlist is empty", systemImage: "gift")
                } description: {
                    Text("Add things you want to buy to see how they'd fit your budget, and save up for them a little at a time.")
                } actions: {
                    Button("Add an item") { adding = true }
                }
                .listRowBackground(Color.clear)
            } else {
                Section {
                    ForEach(open) { item in
                        NavigationLink { WishlistItemView(item: item) } label: {
                            WishlistRow(item: item, ledger: ledger)
                        }
                        .swipeActions(edge: .trailing) {
                            Button { buying = item } label: { Label("Bought", systemImage: "checkmark") }
                                .tint(Theme.income)
                            if item.savingMode != .off {
                                Button { addingMoney = item } label: { Label("Add money", systemImage: "plus") }
                                    .tint(Theme.savings)
                            }
                        }
                    }
                } footer: {
                    Text("Swipe left on an item to add money to it or mark it as bought.")
                }
            }
            if !bought.isEmpty {
                Section {
                    ForEach(bought) { item in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.name).font(.body.weight(.medium))
                                Text("Bought \(item.boughtAt?.shortDay ?? "")").font(.footnote).foregroundStyle(Theme.secondaryText)
                            }
                            Spacer()
                            Label("Bought", systemImage: "checkmark.circle.fill")
                                .font(.subheadline)
                                .foregroundStyle(Theme.income)
                        }
                    }
                } header: {
                    Text("Bought")
                } footer: {
                    Text("Bought items stay here for 30 days. The purchase itself stays in your activity.")
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("Wishlist")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { adding = true } label: { Image(systemName: "plus") }
                    .accessibilityLabel("Add to wishlist")
            }
        }
        .sheet(isPresented: $adding) { WishlistEditor(item: nil) }
        .sheet(item: $addingMoney) { AddWishlistMoneySheet(item: $0) }
        .sheet(item: $buying) { BuyWishlistSheet(item: $0) }
    }
}

struct WishlistRow: View {
    let item: WishlistItem
    let ledger: Ledger

    var body: some View {
        let saved = ledger.saved(item)
        HStack(spacing: 12) {
            ZStack {
                Circle().stroke(Theme.savings.opacity(0.18), lineWidth: 4)
                Circle()
                    .trim(from: 0, to: ledger.progress(item))
                    .stroke(Theme.savings, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Image(systemName: item.activeCategory.iconName)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(item.activeCategory.color)
            }
            .frame(width: 38, height: 38)
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline) {
                    Text(item.name).font(.body.weight(.medium)).lineLimit(1)
                    Spacer(minLength: 8)
                    MoneyText(item.totalPrice, compact: true)
                        .font(Theme.number(15, weight: .medium))
                }
                Text(subtitle(saved: saved))
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryText)
                    .lineLimit(1)
                if let impact = ledger.leftAfterBuying(item) {
                    Text("Buy now: \(Money.compact(impact.before)) → \(Money.compact(impact.after)) left")
                        .font(.caption)
                        .foregroundStyle(impact.after < 0 ? Theme.danger : Theme.secondaryText)
                        .lineLimit(1)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func subtitle(saved: Double) -> String {
        if item.savingMode == .off { return item.budget?.name ?? "" }
        var parts = ["\(Money.compact(saved)) saved"]
        if item.paused {
            parts.append("Paused")
        } else if ledger.remaining(item) < 0.005 {
            parts.append("Ready to buy")
        } else if let finish = ledger.estimatedFinish(item) {
            parts.append("done around \(finish.formatted(.dateTime.month(.abbreviated).day()))")
        }
        return parts.joined(separator: " · ")
    }
}

// MARK: - Item page

struct WishlistItemView: View {
    @Environment(LedgerStore.self) private var ledgerStore
    let item: WishlistItem
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Query private var wishlist: [WishlistItem]
    @State private var editing = false
    @State private var addingMoney = false
    @State private var buying = false
    @State private var confirmDelete = false

    var body: some View {
        let ledger = ledgerStore.ledger
        let saved = ledger.saved(item)
        let history = ledger.wishlistHistory(item)
        ScrollView {
            VStack(spacing: 20) {
                VStack(spacing: 16) {
                    if item.savingMode != .off {
                        RingView(outer: [RingSegment(id: "saved", color: Theme.savings, value: max(0, saved))], total: item.totalPrice, lineWidth: 16) {
                            VStack(spacing: 4) {
                                Text("Saved").font(.subheadline).foregroundStyle(Theme.secondaryText)
                                MoneyText(saved).font(Theme.number(30, weight: .bold)).minimumScaleFactor(0.5).lineLimit(1)
                                HStack(spacing: 3) { Text("of"); MoneyText(item.totalPrice, compact: true) }
                                    .font(.subheadline).foregroundStyle(Theme.secondaryText)
                            }
                        }
                        .frame(maxWidth: 220)
                    } else {
                        MoneyText(item.totalPrice).font(Theme.number(40, weight: .bold))
                    }
                    if item.addsTax && Tax.rate > 0 {
                        Text("\(Money.format(item.price)) + \(Tax.rateText(Tax.rate)) tax").font(.caption).foregroundStyle(Theme.secondaryText)
                    }

                    VStack(spacing: 0) {
                        if let impact = ledger.leftAfterBuying(item) {
                            StatRow(label: "If you buy it now", value: impact.after,
                                    detail: "Left to spend in \(item.budget?.name ?? ""), from \(Money.format(impact.before))",
                                    color: impact.after < 0 ? Theme.danger : .primary)
                        }
                        if item.savingMode != .off {
                            Divider()
                            StatRow(label: "Still needed", value: ledger.remaining(item), detail: savingDescription(ledger))
                        }
                    }
                    .padding(.horizontal, 14)
                    .background(Theme.cardRaised, in: RoundedRectangle(cornerRadius: Theme.smallRadius, style: .continuous))

                    HStack(spacing: 12) {
                        if item.savingMode != .off {
                            actionButton("Add money", icon: "plus.circle.fill", color: Theme.savings) { addingMoney = true }
                        }
                        actionButton("I bought it", icon: "checkmark.circle.fill", color: Theme.income) { buying = true }
                    }
                }
                .card()

                if item.url != nil || !item.notes.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        if let url = item.url {
                            Button { openURL(url) } label: {
                                Label(url.host() ?? item.link, systemImage: "safari")
                                    .lineLimit(1)
                            }
                        }
                        if !item.notes.isEmpty {
                            Text(item.notes).foregroundStyle(.primary.opacity(0.85))
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .card(padding: 16)
                }

                if !history.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        SectionTitle(title: "Savings")
                        VStack(spacing: 12) {
                            ForEach(history) { entry in
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(entry.displayTitle).font(.subheadline.weight(.medium))
                                        Text(entry.date.shortDay).font(.caption).foregroundStyle(Theme.secondaryText)
                                    }
                                    Spacer()
                                    MoneyText(entry.wishlistAllocations[item.id] ?? 0, signed: true)
                                        .font(Theme.number(15, weight: .medium))
                                }
                            }
                        }
                        .card(padding: 16)
                    }
                }

                Button("Remove from wishlist", role: .destructive) { confirmDelete = true }
                    .padding(.top, 4)
            }
            .padding(16)
        }
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle(item.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) { Button("Edit") { editing = true } }
        }
        .sheet(isPresented: $editing) { WishlistEditor(item: item) }
        .sheet(isPresented: $addingMoney) { AddWishlistMoneySheet(item: item) }
        .sheet(isPresented: $buying) { BuyWishlistSheet(item: item) }
        .confirmationDialog("Remove \"\(item.name)\"?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Remove", role: .destructive) {
                Store.trashWishlistItem(item, context: context)
                dismiss()
            }
        } message: {
            Text(saved > 0.004
                ? "The \(Money.format(saved)) saved for it goes back into \(item.budget?.name ?? "your budget"). You can restore it from Recently Deleted for 30 days."
                : "You can restore it from Recently Deleted for 30 days.")
        }
    }

    private func savingDescription(_ ledger: Ledger) -> String {
        switch item.savingMode {
        case .off: return ""
        case .manual: return "Saving only when you add money"
        case .everyPeriod, .everyPaycheck, .byDate:
            if item.paused { return "Saving is paused" }
            var text = item.savingMode == .byDate
                ? "Saving toward \(item.targetDate?.shortDay ?? "your date")"
                : "\(Money.format(item.contribution)) \(item.savingMode == .everyPaycheck ? "every paycheck" : "every budget period")"
            if let finish = ledger.estimatedFinish(item) {
                text += " · done around \(finish.formatted(.dateTime.month(.abbreviated).day().year()))"
            }
            return text
        }
    }

    private func actionButton(_ title: String, icon: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .foregroundStyle(color)
                .background(color.opacity(0.14), in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Editor

/// Picks a category, or an item inside one, for what something will be logged as.
struct SpentOnPicker: View {
    @Binding var categoryID: UUID?
    @Binding var itemName: String?
    @Query(sort: \Category.sortOrder) private var allCategories: [Category]

    var body: some View {
        Picker("Spent on", selection: Binding(
            get: { tag(for: categoryID, itemName) },
            set: { newValue in
                let parts = newValue.split(separator: "|", maxSplits: 1).map(String.init)
                categoryID = parts.first.flatMap { UUID(uuidString: $0) }
                itemName = parts.count > 1 ? parts[1] : nil
            }
        )) {
            Text("Other").tag("")
            ForEach(allCategories.filter { !$0.isTrashed }) { category in
                Text(category.name).tag(tag(for: category.id, nil))
                ForEach(category.activeItems) { item in
                    Text("   \(item.name)").tag(tag(for: category.id, item.name))
                }
            }
        }
    }

    private func tag(for id: UUID?, _ item: String?) -> String {
        guard let id else { return "" }
        return item.map { "\(id.uuidString)|\($0)" } ?? id.uuidString
    }
}

struct WishlistEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var allBudgets: [Budget]
    @Query private var allItems: [RecurringItem]
    @Query(sort: \Category.sortOrder) private var categories: [Category]
    @AppStorage(SettingsKey.featureTax) private var taxOn = false
    @AppStorage(SettingsKey.taxRate) private var taxRate = 0.0

    private let existing: WishlistItem?
    @State private var name: String
    @State private var price: Double?
    @State private var addsTax: Bool
    @State private var budgetID: UUID?
    @State private var categoryID: UUID?
    @State private var itemName: String?
    @State private var notes: String
    @State private var link: String
    @State private var savingOn: Bool
    @State private var mode: SavingMode
    @State private var contribution: Double?
    @State private var targetDate: Date
    @State private var paycheckID: UUID?
    @State private var paused: Bool

    init(item: WishlistItem?, prefillName: String = "", prefillPrice: Double? = nil) {
        existing = item
        _name = State(initialValue: item?.name ?? prefillName)
        _price = State(initialValue: item?.price ?? prefillPrice)
        _addsTax = State(initialValue: item?.addsTax ?? false)
        _budgetID = State(initialValue: item?.budget?.id)
        _categoryID = State(initialValue: item?.activeCategory?.id)
        _itemName = State(initialValue: item?.itemName)
        _notes = State(initialValue: item?.notes ?? "")
        _link = State(initialValue: item?.link ?? "")
        let mode = item?.savingMode ?? .off
        _savingOn = State(initialValue: mode != .off)
        _mode = State(initialValue: mode == .off ? .everyPeriod : mode)
        _contribution = State(initialValue: (item?.contribution ?? 0) > 0 ? item?.contribution : nil)
        _targetDate = State(initialValue: item?.targetDate ?? Calendar.current.date(byAdding: .month, value: 3, to: .now)!)
        _paycheckID = State(initialValue: item?.paycheckID)
        _paused = State(initialValue: item?.paused ?? false)
    }

    private var budgets: [Budget] {
        allBudgets.filter { !$0.isTrashed }.sorted { ($0.sortOrder, $0.createdAt) < ($1.sortOrder, $1.createdAt) }
    }
    private var selectedBudget: Budget? { budgets.first { $0.id == budgetID } ?? budgets.first }
    private var paychecks: [RecurringItem] {
        allItems.filter { $0.isIncome && !$0.isTrashed && !$0.isOneTime && $0.counterpartyName == nil && $0.budget?.id == selectedBudget?.id }
    }
    private var canSave: Bool {
        guard !name.trimmingCharacters(in: .whitespaces).isEmpty, (price ?? 0) > 0, selectedBudget != nil else { return false }
        guard savingOn else { return true }
        switch mode {
        case .everyPeriod: return (contribution ?? 0) > 0
        case .everyPaycheck: return (contribution ?? 0) > 0 && paycheckID != nil
        case .byDate: return targetDate > .now
        case .manual, .off: return true
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("What do you want?", text: $name)
                        .textInputAutocapitalization(.sentences)
                    AmountField(value: $price).font(.title2)
                    if (taxOn && taxRate > 0) || existing?.addsTax == true {
                        Toggle("Price is before tax (add \(Tax.rateText(taxRate)))", isOn: $addsTax)
                    }
                }

                Section {
                    if budgets.count > 1 {
                        Picker("Budget", selection: Binding(get: { selectedBudget?.id }, set: { budgetID = $0 })) {
                            ForEach(budgets) { Text($0.name).tag(Optional($0.id)) }
                        }
                    }
                    SpentOnPicker(categoryID: $categoryID, itemName: $itemName)
                } footer: {
                    Text("Where the purchase is logged when you buy it.")
                }

                Section("Link and notes (optional)") {
                    TextField("Website link", text: $link)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("Notes", text: $notes, axis: .vertical)
                        .lineLimit(2...5)
                }

                Section {
                    ExplainedToggle(
                        title: "Save for this",
                        explanation: "Set money aside a little at a time. Each time, it's taken from your budget and added to this item, so when you buy it, the saved part doesn't count again.",
                        isOn: $savingOn.animation()
                    )
                    if savingOn {
                        Picker("How it saves", selection: $mode.animation()) {
                            ForEach([SavingMode.everyPeriod, .everyPaycheck, .byDate, .manual]) { Text($0.label).tag($0) }
                        }
                        switch mode {
                        case .everyPeriod:
                            amountRow
                        case .everyPaycheck:
                            if paychecks.isEmpty {
                                Explanation("\(selectedBudget?.name ?? "This budget") has no repeating paycheck yet. Add one under Income on the budget's page, or pick another way to save.")
                            } else {
                                Picker("Paycheck", selection: $paycheckID) {
                                    Text("Choose…").tag(UUID?.none)
                                    ForEach(paychecks) { Text($0.name).tag(Optional($0.id)) }
                                }
                                amountRow
                            }
                        case .byDate:
                            DatePicker("Have it by", selection: $targetDate, in: Date()..., displayedComponents: .date)
                        case .manual, .off:
                            EmptyView()
                        }
                        if existing != nil && mode.isScheduled {
                            ExplainedToggle(title: "Pause saving", explanation: "Stops new contributions. What's saved stays saved.", isOn: $paused)
                        }
                    }
                } footer: {
                    if savingOn { Text(savingFooter) }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(existing == nil ? "Add to wishlist" : "Edit item")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).fontWeight(.semibold).disabled(!canSave)
                }
            }
            .onChange(of: budgetID) { _, _ in paycheckID = nil }
        }
    }

    private var amountRow: some View {
        HStack {
            Text("Each time")
            Spacer()
            AmountField(value: $contribution)
                .multilineTextAlignment(.trailing)
                .frame(width: 140)
        }
    }

    private var savingFooter: String {
        switch mode {
        case .everyPeriod: return "At the start of each budget period, this amount moves from your budget to this item until it's paid for. It starts with the next period. The last one only takes what's left."
        case .everyPaycheck: return "On each payday, this amount moves from your budget to this item until it's paid for. It starts with the next paycheck."
        case .byDate: return "The app works out how much to set aside each budget period so it's ready by this date, and adjusts if you add money yourself."
        case .manual: return "Nothing happens on its own. Tap \"Add money\" on the item whenever you want to put money toward it."
        case .off: return ""
        }
    }

    private func save() {
        guard let price, let budget = selectedBudget else { return }
        let item = existing ?? WishlistItem(name: name, price: price, budget: budget)
        let oldMode = existing?.savingMode ?? .off
        let newMode: SavingMode = savingOn ? mode : .off
        item.name = name.trimmingCharacters(in: .whitespaces)
        item.price = price
        item.addsTax = addsTax
        if existing != nil {
            Store.moveWishlistItem(item, to: budget, context: context)
        } else {
            item.budget = budget
        }
        item.category = categories.first { $0.id == categoryID }
        item.itemName = itemName
        item.notes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        item.link = link.trimmingCharacters(in: .whitespaces)
        item.savingMode = newMode
        item.contribution = contribution ?? 0
        item.targetDate = newMode == .byDate ? Calendar.current.startOfDay(for: targetDate) : nil
        item.paycheckID = newMode == .everyPaycheck ? paycheckID : nil
        item.paused = newMode.isScheduled ? paused : false
        // Turning on a schedule (or switching schedules) starts fresh from now. It's never backdated.
        if newMode.isScheduled && (oldMode != newMode || existing == nil) {
            item.savingStart = .now
            item.lastSavedThrough = nil
        }
        if existing == nil { context.insert(item) }
        Store.returnWishlistExcess(item, context: context)
        Store.checkWishlistGoals(context)
        Store.save(context)
        dismiss()
    }
}

// MARK: - Add money and buy

struct AddWishlistMoneySheet: View {
    let item: WishlistItem
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var amount: Double?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    AmountField(value: $amount, large: true, autoFocus: true)
                        .padding(.vertical, 6)
                } footer: {
                    Text("This is taken from \(item.budget?.name ?? "your budget") now and set aside for \(item.name). It shows in your activity as \"Saving for \(item.name)\".")
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Add money")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        if let amount { Store.addToWishlistSavings(item, amount: amount, context: context) }
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .disabled((amount ?? 0) <= 0)
                }
            }
        }
        .presentationDetents([.medium])
    }
}

struct BuyWishlistSheet: View {
    @Environment(LedgerStore.self) private var ledgerStore
    let item: WishlistItem
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var wishlist: [WishlistItem]
    @State private var price: Double?
    @State private var date = Date()
    @State private var loaded = false

    var body: some View {
        let ledger = ledgerStore.ledger
        let saved = max(0, ledger.saved(item))
        let total = item.addsTax && Tax.rate > 0 ? Tax.total(price ?? 0, rate: Tax.rate) : (price ?? 0)
        let fromSavings = min(saved, total)
        NavigationStack {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Did you buy \(item.name)?").font(Theme.display(24))
                        Text("Confirm what you paid and it's logged as a purchase.").font(.subheadline).foregroundStyle(Theme.secondaryText)
                    }
                    .padding(.horizontal, 4)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }
                Section {
                    AmountField(value: $price, large: true)
                        .padding(.vertical, 6)
                    DatePicker("Bought", selection: $date, in: ...Date.now)
                } footer: {
                    if item.addsTax && Tax.rate > 0 {
                        Text("Before tax. With \(Tax.rateText(Tax.rate)) tax it's \(Money.format(total)).")
                    }
                }
                if saved > 0.004 {
                    Section {
                        StatRow(label: "From savings", value: fromSavings, detail: "Already set aside, so it doesn't count again", color: Theme.savings)
                        StatRow(label: "From this period", value: max(0, total - fromSavings), detail: "Counts toward \(item.budget?.name ?? "your budget") now")
                        if saved - fromSavings > 0.004 {
                            StatRow(label: "Goes back to your budget", value: saved - fromSavings, detail: "Saved more than it cost", color: Theme.income)
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Log purchase") {
                        if let price { Store.buyWishlistItem(item, price: price, date: date, context: context) }
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .disabled((price ?? 0) <= 0)
                }
            }
            .onAppear {
                guard !loaded else { return }
                loaded = true
                price = item.price
            }
        }
    }
}

/// Shows how a "Saving for…" entry was split between wishlist items.
struct SavingsEntrySheet: View {
    let entry: Entry
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var wishlist: [WishlistItem]
    @State private var confirmDelete = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(entry.wishlistAllocations.sorted { $0.value > $1.value }, id: \.key) { id, amount in
                        HStack {
                            Text(wishlist.first { $0.id == id }?.name ?? "Removed item")
                            Spacer()
                            MoneyText(amount, signed: true).font(Theme.number(16, weight: .medium))
                        }
                    }
                } header: {
                    Text(entry.date.formatted(date: .abbreviated, time: .shortened))
                } footer: {
                    Text(entry.amount < 0
                        ? "Money that was set aside and has gone back into \(entry.budget?.name ?? "your budget")."
                        : "Money moved from \(entry.budget?.name ?? "your budget") to your wishlist. It counts as spending now, so buying the item later won't count it again.")
                }
                Section {
                    Button("Undo this", role: .destructive) { confirmDelete = true }
                } footer: {
                    Text(entry.amount < 0 ? "The money goes back to the wishlist item." : "The money goes back into your budget and comes off the items above.")
                }
            }
            .navigationTitle(entry.displayTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .confirmationDialog("Undo this?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Undo", role: .destructive) {
                    Store.trash(entry)
                    Store.checkWishlistGoals(context)
                    Store.save(context)
                    dismiss()
                }
            }
        }
    }
}
