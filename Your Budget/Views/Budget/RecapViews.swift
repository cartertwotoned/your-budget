import SwiftUI

/// A look back at one finished period of a budget: income (for Full budgets), spending, and where it went,
/// compared with the period before so it's easy to see where to cut back.
struct RecapView: View {
    @Environment(LedgerStore.self) private var ledgerStore
    let budget: Budget
    let period: DateInterval
    #if DEBUG
    @State private var debugLine = false
    #endif

    var body: some View {
        let ledger = ledgerStore.ledger
        let recap = ledger.recap(for: budget, period: period)
        ScrollView {
            VStack(spacing: 20) {
                summaryCard(recap)
                whereItWent(recap)
            }
            .padding(16)
        }
        .debugScrollAnchor()
        #if DEBUG
        // `-debugRecapLine 1` opens the first category in the recap.
        .onAppear {
            if UserDefaults.standard.string(forKey: "debugRecapLine") != nil {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { debugLine = true }
            }
        }
        .navigationDestination(isPresented: $debugLine) {
            if let line = recap.lines.first(where: { $0.category != nil }) {
                RecapDetailView(budget: budget, period: period, title: line.name, icon: line.icon, color: line.color,
                                total: line.amount, before: line.before, compare: compareText(recap), lineID: line.id)
            }
        }
        #endif
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle("\(period.recapName) recap")
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: - Summary

    private func summaryCard(_ recap: BudgetRecap) -> some View {
        let snapshot = recap.snapshot
        let over = snapshot.isOver
        return VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text(budget.name).font(.subheadline.weight(.medium)).foregroundStyle(Theme.secondaryText)
                Text(period.label).font(Theme.display(24))
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(over ? "Over budget by" : "Left over").font(.subheadline).foregroundStyle(over ? Theme.danger : Theme.secondaryText)
                MoneyText(abs(snapshot.remaining))
                    .font(Theme.number(36, weight: .bold))
                    .foregroundStyle(over ? Theme.danger : Theme.income)
                Text(sentence(snapshot))
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(spacing: 0) {
                if budget.isFull {
                    StatRow(label: "Income", value: snapshot.incomeTotal,
                            detail: snapshot.incomeTotal - snapshot.incomeCounted > 0.004 ? "\(Money.format(snapshot.incomeTotal - snapshot.incomeCounted)) of it was tracked only" : nil,
                            color: Theme.income)
                } else {
                    StatRow(label: "Budget", value: budget.amount, detail: nil)
                }
                if abs(snapshot.carry) > 0.004 {
                    Divider().padding(.leading, 4)
                    StatRow(label: "Rolled over", value: snapshot.carry, detail: snapshot.carry > 0 ? "Left over from before" : "Overspent before", signed: true)
                }
                if snapshot.transferredIn > 0.004 {
                    Divider().padding(.leading, 4)
                    StatRow(label: "Moved in", value: snapshot.transferredIn, detail: "From your other budgets", signed: true)
                }
                if snapshot.transferredOut > 0.004 {
                    Divider().padding(.leading, 4)
                    StatRow(label: "Moved out", value: -snapshot.transferredOut, detail: "To your other budgets", signed: true)
                }
                Divider().padding(.leading, 4)
                StatRow(label: "Spent", value: snapshot.spent, detail: nil)
            }
            .padding(.horizontal, 14)
            .background(Theme.cardRaised, in: RoundedRectangle(cornerRadius: Theme.smallRadius, style: .continuous))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private func sentence(_ snapshot: BudgetSnapshot) -> String {
        let spent = "You spent \(Money.format(snapshot.spent)) of \(Money.format(snapshot.available))."
        guard budget.rollover else { return spent }
        return snapshot.isOver
            ? spent + " The extra was taken off the next period."
            : spent + " What was left rolled into the next period."
    }

    // MARK: - Where it went

    @ViewBuilder
    private func whereItWent(_ recap: BudgetRecap) -> some View {
        let biggest = max(recap.bills, recap.lines.map(\.amount).max() ?? 0)
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(title: "Where it went")
            if let insight = insight(recap) {
                Label(insight, systemImage: "lightbulb")
                    .font(.subheadline)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .card(padding: 14)
            }
            VStack(spacing: 16) {
                if recap.bills < 0.005 && recap.lines.isEmpty {
                    Text("Nothing was spent this period.")
                        .font(.subheadline)
                        .foregroundStyle(Theme.secondaryText)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if recap.bills > 0.004 {
                    NavigationLink {
                        RecapDetailView(budget: budget, period: period, title: "Bills & subscriptions", icon: "repeat",
                                        color: Palette.color(2), total: recap.bills, before: recap.billsBefore,
                                        compare: compareText(recap), bills: true)
                    } label: {
                        RecapLineRow(icon: "repeat", color: Palette.color(2), name: "Bills & subscriptions",
                                     amount: recap.bills, fraction: biggest > 0 ? recap.bills / biggest : 0,
                                     before: recap.billsBefore, compare: compareText(recap))
                    }
                    .buttonStyle(.plain)
                }
                ForEach(recap.lines) { line in
                    NavigationLink {
                        RecapDetailView(budget: budget, period: period, title: line.name, icon: line.icon, color: line.color,
                                        total: line.amount, before: line.before, compare: compareText(recap), lineID: line.id,
                                        isSavings: line.isSavings)
                    } label: {
                        RecapLineRow(icon: line.icon, color: line.color, name: line.name, amount: line.amount,
                                     fraction: biggest > 0 ? line.amount / biggest : 0, before: line.before, compare: compareText(recap))
                    }
                    .buttonStyle(.plain)
                }
            }
            .card(padding: 16)
            Explanation("Bills and subscriptions are shown on their own, since they're the same every time. The categories below them are everyday spending: the best place to look for more room in your budget. Tap one to see what's in it.")
        }
    }

    /// "vs September" for monthly budgets, "vs last period" otherwise.
    private func compareText(_ recap: BudgetRecap) -> String {
        let name = recap.previous.recapName
        return name.contains("–") ? "vs last period" : "vs \(name)"
    }

    private func insight(_ recap: BudgetRecap) -> String? {
        let previousName = recap.previous.recapName.contains("–") ? "last period" : recap.previous.recapName
        if let line = recap.biggestIncrease, let change = line.change {
            return "\(line.name) is up \(Money.format(change)) from \(previousName). If you want more room next time, that's the first place to look."
        }
        let now = recap.lines.reduce(0) { $0 + $1.amount }
        let before = recap.lines.compactMap(\.before).reduce(0, +)
        if recap.lines.contains(where: { $0.before != nil }), before - now > 0.5 {
            return "You spent \(Money.format(before - now)) less on everyday things than \(previousName). Nice work."
        }
        return nil
    }
}

extension RecapLine {
    var name: String { isSavings ? "Wishlist savings" : category.displayName }
    var icon: String { isSavings ? "gift.fill" : category.iconName }
    var color: Color { isSavings ? Theme.savings : category.color }
}

/// One category (or bills) in a recap, with how it changed from the period before.
struct RecapLineRow: View {
    let icon: String
    let color: Color
    let name: String
    let amount: Double
    let fraction: Double
    let before: Double?
    let compare: String

    var body: some View {
        HStack(spacing: 12) {
            IconBadge(systemName: icon, color: color, size: 34)
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(name).font(.subheadline.weight(.medium))
                    Spacer()
                    MoneyText(amount).font(Theme.number(15, weight: .medium))
                    Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Theme.secondaryText)
                }
                ProgressBar(fraction: fraction, color: color)
                if let change = RecapChange(amount: amount, before: before, compare: compare) {
                    Text(change.text).font(.caption).foregroundStyle(change.color)
                }
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// "↑ $85 vs September", "↓ $20 vs September", "New this period" or "Same as September".
struct RecapChange {
    let text: String
    let color: Color

    init?(amount: Double, before: Double?, compare: String) {
        guard let before else { return nil }
        let change = amount - before
        if before < 0.005 && amount > 0.004 {
            text = "New this period"
            color = Theme.secondaryText
        } else if change > 0.5 {
            text = "↑ \(Money.format(change)) \(compare)"
            color = Theme.danger
        } else if change < -0.5 {
            text = "↓ \(Money.format(-change)) \(compare)"
            color = Theme.income
        } else {
            text = "About the same \(compare)"
            color = Theme.secondaryText
        }
    }
}

/// Everything in one recap line: a breakdown by item (or by bill), then each purchase, largest first.
struct RecapDetailView: View {
    @Environment(LedgerStore.self) private var ledgerStore
    /// nil for every budget together (the year in review).
    let budget: Budget?
    let period: DateInterval
    let title: String
    let icon: String
    let color: Color
    let total: Double
    let before: Double?
    let compare: String
    var lineID: String? = nil
    var bills = false
    var isSavings = false

    var body: some View {
        let entries = ledgerStore.ledger.recapEntries(for: budget, period: period, lineID: lineID, bills: bills)
        let groups = breakdown(entries)
        ScrollView {
            VStack(spacing: 20) {
                VStack(spacing: 10) {
                    IconBadge(systemName: icon, color: color, size: 52)
                    Text(title).font(Theme.display(24))
                    MoneyText(total).font(Theme.number(30, weight: .bold))
                    if let change = RecapChange(amount: total, before: before, compare: compare) {
                        Text(change.text).font(.subheadline).foregroundStyle(change.color)
                    }
                    Text(budget == nil ? "\(period.label) · All budgets" : period.label).font(.caption).foregroundStyle(Theme.secondaryText)
                }
                .frame(maxWidth: .infinity)
                .card()

                if groups.count > 1 {
                    VStack(alignment: .leading, spacing: 12) {
                        SectionTitle(title: bills ? "By bill" : "By item")
                        VStack(spacing: 14) {
                            ForEach(groups, id: \.name) { group in
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack {
                                        Text(group.name).font(.subheadline.weight(.medium))
                                        Spacer()
                                        MoneyText(group.amount).font(Theme.number(15, weight: .medium))
                                    }
                                    ProgressBar(fraction: total > 0 ? group.amount / total : 0, color: color)
                                }
                                .accessibilityElement(children: .combine)
                            }
                        }
                        .card(padding: 16)
                    }
                }

                VStack(alignment: .leading, spacing: 12) {
                    SectionTitle(title: bills ? "Payments" : "Purchases", trailing: "\(entries.count)")
                    VStack(spacing: 14) {
                        ForEach(entries) { EntryRowLink(entry: $0, showBudget: budget == nil && ledgerStore.ledger.budgets.count > 1, budget: budget) }
                    }
                    .card(padding: 16)
                    if !bills && !isSavings {
                        Explanation("Largest first. Bills and subscriptions in this category are counted under \"Bills & subscriptions\" instead.")
                    }
                }
            }
            .padding(16)
        }
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }

    /// Totals by item (like Groceries vs Fast food), or by bill name.
    private func breakdown(_ entries: [Entry]) -> [(name: String, amount: Double)] {
        guard !isSavings else { return [] }
        var totals: [String: Double] = [:]
        for entry in entries {
            let name = bills ? (entry.recurringItem?.name ?? entry.displayTitle) : (entry.itemName.flatMap { $0.isEmpty ? nil : $0 } ?? "No item")
            totals[name, default: 0] += entry.countedAmount
        }
        return totals.map { (name: $0.key, amount: $0.value) }.sorted { $0.amount > $1.amount }
    }
}

/// On a budget's page: opens the recap for a finished period.
struct RecapCard: View {
    @Environment(\.accent) private var accent
    let budget: Budget
    let period: DateInterval
    /// True on the current period, for the first few days after the last one ended.
    var isNew = false

    var body: some View {
        NavigationLink {
            RecapView(budget: budget, period: period)
        } label: {
            HStack(spacing: 14) {
                IconBadge(systemName: "chart.bar.doc.horizontal", color: accent.color, size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(isNew ? "Your \(period.recapName) recap is ready" : "See the \(period.recapName) recap")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text(budget.isFull ? "Income, spending and where it went" : "Spending and where it went")
                        .font(.footnote)
                        .foregroundStyle(Theme.secondaryText)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.secondaryText)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .card(padding: 16)
    }
}
