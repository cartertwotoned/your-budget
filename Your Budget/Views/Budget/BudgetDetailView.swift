import SwiftData
import SwiftUI

struct BudgetDetailView: View {
    @Environment(LedgerStore.self) private var ledgerStore
    let budget: Budget
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var budgets: [Budget]
    @Query private var items: [RecurringItem]
    @Query private var estimates: [OccurrenceEstimate]
    @Query(sort: \Category.sortOrder) private var categories: [Category]
    @AppStorage(SettingsKey.featureCategoryBudgets) private var categoryBudgetsOn = false
    @AppStorage(SettingsKey.featureBills) private var billsOn = false

    @State private var periodOffset = 0
    @State private var editing = false
    @State private var editingLimits = false
    @State private var addingBill = false
    @State private var addingIncome = false
    @State private var addingTransfer = false
    @State private var addingScheduledTransfer = false
    @State private var editingItem: RecurringItem?
    @State private var checkingOff: Occurrence?
    @State private var editingEntry: Entry?
    #if DEBUG
    @State private var debugRecap = false
    #endif

    private var ledger: Ledger { ledgerStore.ledger }

    private var period: DateInterval {
        let rule = budget.periodRule
        var current = rule.interval(containing: .now)
        if periodOffset < 0 {
            for _ in 0..<(-periodOffset) { current = rule.interval(containing: current.start.addingTimeInterval(-1)) }
        } else if periodOffset > 0 {
            for _ in 0..<periodOffset { current = rule.interval(containing: current.end) }
        }
        return current
    }

    var body: some View {
        let ledger = ledger
        let snapshot = ledger.snapshot(for: budget, period: period)
        ScrollViewReader { proxy in
        ScrollView {
            VStack(spacing: 20) {
                if budget.isTrashed {
                    Text("This budget was deleted.").foregroundStyle(Theme.secondaryText)
                } else {
                    headerCard(snapshot, ledger: ledger)
                    if periodOffset < 0 {
                        RecapCard(budget: budget, period: period)
                    } else if periodOffset == 0, let last = ledger.recapReady(for: budget) {
                        RecapCard(budget: budget, period: last, isNew: true)
                    }
                    if periodOffset == 0 { checkOffSection(ledger) }
                    if periodOffset >= 0 { comingUpSection(ledger).id("comingUp") }
                    categorySection(snapshot, ledger: ledger).id("categories")
                    incomeSection(ledger).id("income")
                    billsSection(ledger)
                    transfersSection(ledger).id("transfers")
                    activitySection(ledger)
                }
            }
            .padding(16)
        }
        #if DEBUG
        .onAppear {
            // Screenshot testing: `-debugScrollTo comingUp` or `categories`.
            if let target = UserDefaults.standard.string(forKey: "debugScrollTo") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { proxy.scrollTo(target, anchor: .top) }
            }
            if let offset = UserDefaults.standard.string(forKey: "debugPeriodOffset").flatMap(Int.init) { periodOffset = offset }
            // `-debugRecap 1` opens the recap for the period being shown (or the last one).
            if UserDefaults.standard.string(forKey: "debugRecap") != nil {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { debugRecap = true }
            }
        }
        .navigationDestination(isPresented: $debugRecap) {
            RecapView(budget: budget, period: periodOffset < 0 ? period : ledger.previousPeriod(of: budget, before: period))
        }
        #endif
        }
        .debugScrollAnchor()
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle(budget.name)
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Edit") { editing = true }
            }
        }
        .sheet(isPresented: $editing) {
            BudgetEditor(budget: budget, onDelete: { dismiss() })
        }
        .sheet(isPresented: $editingLimits) { CategoryLimitsEditor(budget: budget) }
        .sheet(isPresented: $addingBill) { RecurringEditor(kind: .expense, budget: budget) }
        .sheet(isPresented: $addingIncome) { RecurringEditor(kind: .income, budget: budget) }
        .sheet(isPresented: $addingTransfer) { TransferEditor(from: budget) }
        .sheet(isPresented: $addingScheduledTransfer) { RecurringEditor(kind: .transfer, budget: budget) }
        .sheet(item: $editingItem) { ItemEditor(item: $0) }
        .sheet(item: $checkingOff) { CheckOffSheet(occurrence: $0) }
        .sheet(item: $editingEntry) { EntryEditor(entry: $0) }
    }

    /// Full budgets looking ahead: expected income stands in for the budget, clearly marked as projected.
    private var isProjected: Bool { periodOffset > 0 && budget.isFull }

    // MARK: - Header

    private func headerCard(_ snapshot: BudgetSnapshot, ledger: Ledger) -> some View {
        VStack(spacing: 18) {
            HStack {
                Button { periodOffset -= 1 } label: {
                    Image(systemName: "chevron.left").frame(width: 36, height: 36)
                }
                .accessibilityLabel("Previous period")
                Spacer()
                VStack(spacing: 2) {
                    Text(snapshot.period.label).font(.headline)
                    Text(periodOffset == 0 ? snapshot.period.resetText() : (periodOffset < 0 ? "Past period" : "Future period"))
                        .font(.caption).foregroundStyle(Theme.secondaryText)
                }
                Spacer()
                Button { periodOffset += 1 } label: {
                    Image(systemName: "chevron.right").frame(width: 36, height: 36)
                }
                .accessibilityLabel("Next period")
            }
            .foregroundStyle(.primary)

            let total = isProjected ? snapshot.available + snapshot.expectedIncome : snapshot.available
            RingView(outer: snapshot.categories.ringSegments, total: total, lineWidth: 18) {
                RingCenter(
                    remaining: total - snapshot.spent,
                    total: total,
                    isOver: snapshot.spent > total + 0.004,
                    large: true,
                    label: isProjected ? "Projected" : nil
                )
            }
            .id(periodOffset)
            .frame(maxWidth: 240)

            if periodOffset == 0 {
                PaceLine(pace: DailyPace.make(remaining: snapshot.remaining, upcoming: snapshot.upcoming, period: snapshot.period, now: ledger.now))
            }

            if isProjected {
                Label("Projected from expected income: salaries, your estimates, or what you got last time. It becomes real once the money arrives.", systemImage: "sparkles")
                    .font(.caption)
                    .foregroundStyle(Theme.secondaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            if periodOffset != 0 {
                Button("Back to current period") { periodOffset = 0 }
                    .font(.subheadline.weight(.medium))
            }

            StatsGrid(
                spent: snapshot.spent,
                estimated: snapshot.estimated,
                showEstimate: ledger.items(for: budget).contains(where: \.isExpense),
                income: snapshot.incomeTotal,
                expectedIncome: snapshot.expectedIncome,
                carry: snapshot.carry,
                transfers: snapshot.transfersNet,
                afterExpected: periodOffset == 0 ? snapshot.afterExpected : nil,
                spendableExpectedIncome: snapshot.spendableExpectedIncome
            )

            Text(budget.isFull
                ? "Full budget: what you can spend is the income you've received this period\(budget.rollover ? ", plus anything rolled over" : "")."
                : "Basic budget: a \(Money.format(budget.amount)) spending limit. \(budget.periodRule.summary).")
                .font(.caption)
                .foregroundStyle(Theme.secondaryText)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .card()
    }

    // MARK: - Check off

    @ViewBuilder
    private func checkOffSection(_ ledger: Ledger) -> some View {
        let list = ledger.checkOffList().filter { ledger.share(of: $0.item, for: budget) > 0 && $0.date <= ledger.now }
        let toConfirm = ledger.estimatesToConfirm().filter { $0.budget?.id == budget.id }
        if !list.isEmpty || !toConfirm.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                SectionTitle(title: "To check off")
                VStack(spacing: 14) {
                    ForEach(toConfirm) { entry in
                        Button { editingEntry = entry } label: {
                            EstimateEntryRow(entry: entry, needsConfirming: true)
                        }
                        .buttonStyle(.plain)
                    }
                    ForEach(list) { occurrence in
                        Button { checkingOff = occurrence } label: {
                            OccurrenceRow(occurrence: occurrence, ledger: ledger)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .card(padding: 16)
                Explanation("These only count once you check them off. Anything not checked off by the end of the period won't count.")
            }
        }
    }

    // MARK: - Coming up

    /// Bills and income still to come in the period being viewed.
    @ViewBuilder
    private func comingUpSection(_ ledger: Ledger) -> some View {
        let occurrences = ledger.pendingOccurrences(in: period)
            .filter { $0.date > ledger.now && ledger.involves($0.item, budget) }
        let estimated = ledger.estimatedIncome
            .filter { $0.budget?.id == budget.id && $0.date > ledger.now && period.containsHalfOpen($0.date) }
        if !occurrences.isEmpty || !estimated.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                SectionTitle(title: "Coming up")
                VStack(spacing: 14) {
                    ForEach(estimated) { entry in
                        Button { editingEntry = entry } label: {
                            EstimateEntryRow(entry: entry, needsConfirming: false)
                        }
                        .buttonStyle(.plain)
                    }
                    ForEach(occurrences) { occurrence in
                        Button {
                            if occurrence.item.isAutomatic {
                                editingItem = occurrence.item
                            } else {
                                checkingOff = occurrence
                            }
                        } label: {
                            ComingUpRow(occurrence: occurrence, share: occurrence.item.isTransfer ? 1 : ledger.share(of: occurrence.item, for: budget), budget: budget, ledger: ledger)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .card(padding: 16)
                Explanation("Amounts that change show your estimate, or what it was last time. Tap one to enter an estimate.")
            }
        }
    }

    // MARK: - Categories

    @ViewBuilder
    private func categorySection(_ snapshot: BudgetSnapshot, ledger: Ledger) -> some View {
        let limited = categoryBudgetsOn ? (budget.limits ?? []).filter { $0.category.map { !$0.isTrashed } ?? false } : []
        let limitedIDs = Set(limited.compactMap { $0.category?.id })
        let unlimited = snapshot.categories.filter { !limitedIDs.contains($0.category?.id ?? UUID()) }
        if !snapshot.categories.isEmpty || categoryBudgetsOn {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    SectionTitle(title: "Categories")
                    if categoryBudgetsOn {
                        Button("Set limits") { editingLimits = true }
                            .font(.subheadline.weight(.medium))
                    }
                }
                VStack(spacing: 16) {
                    let sortedLimits = limited.sorted { ($0.category?.sortOrder ?? 0) < ($1.category?.sortOrder ?? 0) }
                    ForEach(sortedLimits) { limit in
                        if let category = limit.category {
                            let allowance = ledger.categoryAllowance(limit, budget: budget, period: snapshot.period)
                            CategoryLimitRow(
                                category: category,
                                spent: ledger.spent(in: category, budget: budget, period: snapshot.period),
                                limit: allowance.total,
                                carry: allowance.carry,
                                rollsOver: limit.rollover
                            )
                        }
                    }
                    ForEach(unlimited) { spend in
                        CategorySpendRow(spend: spend, total: snapshot.spent)
                    }
                    if snapshot.categories.isEmpty && limited.isEmpty {
                        Text(categoryBudgetsOn ? "Tap \"Set limits\" to give categories their own budget." : "No spending yet this period.")
                            .font(.subheadline)
                            .foregroundStyle(Theme.secondaryText)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .card(padding: 16)
            }
        }
    }

    // MARK: - Income and bills

    /// Paychecks and money owed to you. Shown for Full budgets, or whenever there's something in it.
    @ViewBuilder
    private func incomeSection(_ ledger: Ledger) -> some View {
        let list = ledger.items(for: budget).filter { $0.isIncome && !$0.isOneTime }.sortedForList()
        if !list.isEmpty || budget.isFull || billsOn {
            itemSection(
                title: "Income",
                list: list,
                ledger: ledger,
                empty: budget.isFull
                    ? "Add your paychecks here so the app knows when money is coming in."
                    : "Add income you expect regularly, like a paycheck or rent from a roommate. In a Basic budget it's shown on its own line.",
                addLabel: "Add expected income"
            ) { addingIncome = true }
        }
    }

    /// Bills and subscriptions. Only shown when "Bills & repeating income" is on.
    @ViewBuilder
    private func billsSection(_ ledger: Ledger) -> some View {
        if billsOn {
            let list = ledger.items(for: budget).filter { $0.isExpense && !$0.isOneTime }.sortedForList()
            itemSection(
                title: "Bills",
                list: list,
                ledger: ledger,
                empty: "Add bills and subscriptions so they count automatically or remind you to check them off.",
                addLabel: "Add a bill or subscription"
            ) { addingBill = true }
        }
    }

    /// Money moved to or from other budgets on a schedule. Shown when there's more than one budget and this
    /// one can send money (it's Full) or already has transfers.
    @ViewBuilder
    private func transfersSection(_ ledger: Ledger) -> some View {
        let list = ledger.transfers(for: budget).sortedForList()
        if ledger.budgets.count > 1 && (budget.isFull || !list.isEmpty) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    SectionTitle(title: "Transfers")
                    if budget.isFull {
                        Menu {
                            Button { addingTransfer = true } label: { Label("Move money now", systemImage: "arrow.triangle.swap") }
                            Button { addingScheduledTransfer = true } label: { Label("Repeating transfer", systemImage: "repeat") }
                        } label: {
                            Image(systemName: "plus.circle.fill").font(.title2)
                        }
                        .accessibilityLabel("Move money")
                    }
                }
                VStack(spacing: 14) {
                    if list.isEmpty {
                        Text("Move money to another budget, once or on a schedule. Like putting part of each paycheck into savings.")
                            .font(.subheadline)
                            .foregroundStyle(Theme.secondaryText)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    ForEach(list) { item in
                        Button { editingItem = item } label: {
                            RecurringRow(item: item, budget: budget, ledger: ledger)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .card(padding: 16)
            }
        }
    }

    private func itemSection(title: String, list: [RecurringItem], ledger: Ledger, empty: String, addLabel: String, add: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                SectionTitle(title: title)
                Button(action: add) {
                    Image(systemName: "plus.circle.fill").font(.title2)
                }
                .accessibilityLabel(addLabel)
            }
            VStack(spacing: 14) {
                if list.isEmpty {
                    Text(empty)
                        .font(.subheadline)
                        .foregroundStyle(Theme.secondaryText)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                ForEach(list) { item in
                    Button { editingItem = item } label: {
                        RecurringRow(item: item, share: ledger.share(of: item, for: budget), ledger: ledger)
                    }
                    .buttonStyle(.plain)
                }
            }
            .card(padding: 16)
        }
    }

    // MARK: - Activity

    private func activitySection(_ ledger: Ledger) -> some View {
        let list = ledger.entries(for: budget, in: period)
        return VStack(alignment: .leading, spacing: 12) {
            SectionTitle(title: "Activity", trailing: list.isEmpty ? nil : "\(list.count)")
            VStack(spacing: 14) {
                if list.isEmpty {
                    Text("Nothing logged in this period.")
                        .font(.subheadline)
                        .foregroundStyle(Theme.secondaryText)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                ForEach(list) { entry in
                    EntryRowLink(entry: entry, budget: budget)
                }
            }
            .card(padding: 16)
        }
    }
}

extension Array where Element == RecurringItem {
    /// Alphabetical, with ended items last.
    func sortedForList(now: Date = .now) -> [RecurringItem] {
        sorted { ($0.hasEnded(now: now) ? 1 : 0, $0.name) < ($1.hasEnded(now: now) ? 1 : 0, $1.name) }
    }
}

struct CategorySpendRow: View {
    let spend: CategorySpend
    let total: Double

    var body: some View {
        HStack(spacing: 12) {
            IconBadge(systemName: spend.icon, color: spend.color, size: 34)
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(spend.name).font(.subheadline.weight(.medium))
                    Spacer()
                    MoneyText(spend.amount).font(Theme.number(15, weight: .medium))
                }
                ProgressBar(fraction: total > 0 ? spend.amount / total : 0, color: spend.color)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

struct CategoryLimitRow: View {
    let category: Category
    let spent: Double
    let limit: Double
    var carry: Double = 0
    var rollsOver = false

    var body: some View {
        let over = spent > limit + 0.004
        HStack(spacing: 12) {
            IconBadge(systemName: category.icon, color: category.color, size: 34)
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(category.name).font(.subheadline.weight(.medium))
                    Spacer()
                    HStack(spacing: 3) {
                        MoneyText(spent, compact: true)
                            .foregroundStyle(over ? Theme.danger : .primary)
                        Text("of").foregroundStyle(Theme.secondaryText)
                        MoneyText(limit, compact: true).foregroundStyle(Theme.secondaryText)
                    }
                    .font(Theme.number(15, weight: .medium))
                }
                ProgressBar(fraction: limit > 0 ? spent / limit : 1, color: over ? Theme.danger : category.color)
                Text(over ? "\(Money.format(spent - limit)) over. Try cutting back here." : "\(Money.format(limit - spent)) left")
                    .font(.caption)
                    .foregroundStyle(over ? Theme.danger : Theme.secondaryText)
                if rollsOver && abs(carry) > 0.004 {
                    Label(carry > 0 ? "Includes \(Money.format(carry)) saved from earlier" : "\(Money.format(-carry)) taken off for overspending earlier",
                          systemImage: "arrow.uturn.forward")
                        .font(.caption)
                        .foregroundStyle(Theme.secondaryText)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// An upcoming bill or income in "Coming up".
struct ComingUpRow: View {
    @Environment(\.accent) private var accent
    let occurrence: Occurrence
    var share: Double = 1
    /// The budget being looked at, so transfers show whether money is coming in or going out.
    var budget: Budget? = nil
    let ledger: Ledger

    var body: some View {
        let item = occurrence.item
        let estimate = ledger.estimate(item, on: occurrence.date)
        let amount = ledger.expectedAmount(item, on: occurrence.date) * share
        HStack(spacing: 12) {
            Circle()
                .strokeBorder(item.tint, lineWidth: 2)
                .frame(width: 14, height: 14)
                .frame(width: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name).font(.body.weight(.medium)).lineLimit(1)
                Text(subtitle(hasEstimate: estimate != nil)).font(.footnote).foregroundStyle(Theme.secondaryText).lineLimit(1)
            }
            Spacer()
            if item.isVariable && estimate == nil && amount < 0.005 {
                Text("Tap to estimate").font(.subheadline).foregroundStyle(accent.color)
            } else {
                VStack(alignment: .trailing, spacing: 2) {
                    FlowAmount(amount: amount, flow: item.flow(in: budget), tint: item.tint)
                        .font(Theme.number(15, weight: .medium))
                    if item.isVariable {
                        Text(estimate != nil ? "Estimate" : "Last time").font(.caption2).foregroundStyle(Theme.secondaryText)
                    }
                }
            }
        }
        .contentShape(Rectangle())
    }

    private func subtitle(hasEstimate: Bool) -> String {
        var parts = [occurrence.date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())]
        if let direction = occurrence.item.transferDirectionText(in: budget), direction != occurrence.item.name { parts.append(direction) }
        parts.append(occurrence.item.isAutomatic ? "Automatic" : "Check off")
        return parts.joined(separator: " · ")
    }
}

/// Income logged ahead of time, shown until its real amount is confirmed.
struct EstimateEntryRow: View {
    let entry: Entry
    let needsConfirming: Bool

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: needsConfirming ? "checkmark.seal" : "clock")
                .font(.body.weight(.semibold))
                .foregroundStyle(needsConfirming ? Theme.warning : Theme.income)
                .frame(width: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.displayTitle).font(.body.weight(.medium)).lineLimit(1)
                Text(needsConfirming ? "Estimate · Tap to confirm the real amount" : "Estimate · \(entry.date.shortDay)")
                    .font(.footnote).foregroundStyle(Theme.secondaryText).lineLimit(1)
            }
            Spacer()
            MoneyText(entry.amount, signed: true)
                .font(Theme.number(15, weight: .medium))
                .foregroundStyle(Theme.secondaryText)
        }
        .contentShape(Rectangle())
    }
}

struct ProgressBar: View {
    let fraction: Double
    let color: Color

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.08))
                Capsule().fill(color).frame(width: geo.size.width * min(1, max(0, fraction)))
            }
        }
        .frame(height: 6)
    }
}

struct RecurringRow: View {
    let item: RecurringItem
    var share: Double = 1
    /// The budget being looked at, so transfers show whether money is coming in or going out.
    var budget: Budget? = nil
    let ledger: Ledger

    var body: some View {
        HStack(spacing: 12) {
            IconBadge(systemName: item.iconName, color: item.tint, size: 34)
            .opacity(item.hasEnded() ? 0.45 : 1)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name).font(.body.weight(.medium)).lineLimit(1)
                    .foregroundStyle(item.hasEnded() ? Theme.secondaryText : .primary)
                Text(subtitle).font(.footnote).foregroundStyle(Theme.secondaryText).lineLimit(2)
            }
            Spacer()
            if item.isVariable {
                Text("Varies").font(.subheadline).foregroundStyle(Theme.secondaryText)
            } else {
                FlowAmount(amount: item.amount * share, flow: item.flow(in: budget), tint: item.tint, muted: item.hasEnded())
                    .font(Theme.number(15, weight: .medium))
            }
        }
        .contentShape(Rectangle())
    }

    private var subtitle: String {
        if item.hasEnded(), let last = item.lastDueDate {
            return "Ended · last payment \(last.formatted(.dateTime.month(.abbreviated).day().year()))"
        }
        var parts = [item.recurrence.summary]
        if let direction = item.transferDirectionText(in: budget), direction != item.name { parts.insert(direction, at: 0) }
        if item.isTransfer && ledger.transferTarget(item) == nil { parts.append("Paused until \(item.transferTo.transferName) is restored") }
        parts.append(item.isAutomatic ? "Automatic" : "Check off")
        if let last = item.lastDueDate {
            let left = item.recurrence.remainingCount(from: ledger.now, budgetRule: item.budget?.periodRule) ?? 0
            parts.append("Ends \(last.formatted(.dateTime.month(.abbreviated).year())) · \(left) left")
        }
        if item.addsTax && !item.isIncome { parts.append("+ tax") }
        if let person = item.activePerson { parts.append(person.firstName) }
        if item.isSplit, share < 1 { parts.append("\(SplitMath.format(share * 100))% share") }
        if !item.isTransfer && !item.countsTowardSpending { parts.append("Tracked only") }
        return parts.joined(separator: " · ")
    }
}
