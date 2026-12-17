import SwiftData
import SwiftUI

/// A whole year at a glance, for every budget together or one at a time.
struct YearRecapView: View {
    @Environment(LedgerStore.self) private var ledgerStore
    @AppStorage(SettingsKey.featureStreaks) private var streaksOn = false
    let year: Int
    @State private var budgetID: UUID?

    var body: some View {
        let ledger = ledgerStore.ledger
        let budget = ledger.budgets.first { $0.id == budgetID }
        let recap = ledger.yearRecap(year, budget: budget)
        ScrollView {
            VStack(spacing: 20) {
                if ledger.budgets.count > 1 {
                    Picker("Budget", selection: $budgetID) {
                        Text("All budgets").tag(UUID?.none)
                        ForEach(ledger.budgets) { Text($0.name).tag(Optional($0.id)) }
                    }
                    .pickerStyle(.menu)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                summaryCard(recap, budget: budget)
                if recap.hasData {
                    monthsCard(recap)
                    whereItWent(recap, budget: budget)
                    extras(recap, ledger: ledger, budget: budget)
                }
            }
            .padding(16)
        }
        .debugScrollAnchor()
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle("\(String(year)) in review")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var isThisYear: Bool { year == Calendar.current.component(.year, from: ledgerStore.ledger.now) }

    // MARK: - Summary

    private func summaryCard(_ recap: YearRecap, budget: Budget?) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text(budget?.name ?? "All budgets").font(.subheadline.weight(.medium)).foregroundStyle(Theme.secondaryText)
                Text(isThisYear ? "Your \(String(year)) so far" : "Your \(String(year))").font(Theme.display(26))
            }
            if recap.hasData {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Spent").font(.subheadline).foregroundStyle(Theme.secondaryText)
                    MoneyText(recap.spent).font(Theme.number(36, weight: .bold))
                }
                VStack(spacing: 0) {
                    StatRow(label: "Income", value: recap.income, detail: nil, color: Theme.income)
                    if budget == nil {
                        if recap.movedIn > 0.004 {
                            Divider().padding(.leading, 4)
                            StatRow(label: "Moved between budgets", value: recap.movedIn, detail: "Like putting money into savings")
                        }
                    } else {
                        if recap.movedIn > 0.004 {
                            Divider().padding(.leading, 4)
                            StatRow(label: "Moved in", value: recap.movedIn, detail: "From your other budgets", signed: true)
                        }
                        if recap.movedOut > 0.004 {
                            Divider().padding(.leading, 4)
                            StatRow(label: "Moved out", value: -recap.movedOut, detail: "To your other budgets", signed: true)
                        }
                    }
                    if recap.wishlistSaved > 0.004 {
                        Divider().padding(.leading, 4)
                        StatRow(label: "Set aside for your wishlist", value: recap.wishlistSaved, detail: nil, color: Theme.savings)
                    }
                }
                .padding(.horizontal, 14)
                .background(Theme.cardRaised, in: RoundedRectangle(cornerRadius: Theme.smallRadius, style: .continuous))
            } else {
                Text("Nothing was logged in \(String(year))\(budget.map { " in \($0.name)" } ?? "").")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    // MARK: - Months

    private func monthsCard(_ recap: YearRecap) -> some View {
        let most = max(recap.months.max() ?? 0, 0.01)
        let symbols = Calendar.current.veryShortMonthSymbols
        return VStack(alignment: .leading, spacing: 12) {
            SectionTitle(title: "Month by month")
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .bottom, spacing: 6) {
                    ForEach(0..<12, id: \.self) { index in
                        let value = recap.months[index]
                        VStack(spacing: 6) {
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(index + 1 == recap.biggestMonth ? AnyShapeStyle(Theme.warning) : AnyShapeStyle(Palette.color(1)))
                                .frame(height: max(3, 110 * value / most))
                                .opacity(value > 0.004 ? 1 : 0.25)
                            Text(symbols[index]).font(.caption2).foregroundStyle(Theme.secondaryText)
                        }
                        .frame(maxWidth: .infinity)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("\(Calendar.current.monthSymbols[index]): \(Money.format(value))")
                    }
                }
                .frame(height: 132, alignment: .bottom)
                if let month = recap.biggestMonth {
                    Text("You spent the most in \(Calendar.current.monthSymbols[month - 1]): \(Money.format(recap.months[month - 1])).")
                        .font(.subheadline)
                        .foregroundStyle(Theme.secondaryText)
                }
            }
            .card(padding: 16)
        }
    }

    // MARK: - Where it went

    private func whereItWent(_ recap: YearRecap, budget: Budget?) -> some View {
        let biggest = max(recap.bills, recap.lines.map(\.amount).max() ?? 0)
        let compare = "vs \(String(year - 1))"
        return VStack(alignment: .leading, spacing: 12) {
            SectionTitle(title: "Where it went")
            if let line = recap.biggestIncrease, let change = line.change {
                Label("\(line.name) is up \(Money.format(change)) from \(String(year - 1)). If you want more room next year, that's the first place to look.", systemImage: "lightbulb")
                    .font(.subheadline)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .card(padding: 14)
            }
            VStack(spacing: 16) {
                if recap.bills > 0.004 {
                    NavigationLink {
                        RecapDetailView(budget: budget, period: recap.interval, title: "Bills & subscriptions", icon: "repeat",
                                        color: Palette.color(2), total: recap.bills, before: recap.billsBefore, compare: compare, bills: true)
                    } label: {
                        RecapLineRow(icon: "repeat", color: Palette.color(2), name: "Bills & subscriptions", amount: recap.bills,
                                     fraction: biggest > 0 ? recap.bills / biggest : 0, before: recap.billsBefore, compare: compare)
                    }
                    .buttonStyle(.plain)
                }
                ForEach(recap.lines) { line in
                    NavigationLink {
                        RecapDetailView(budget: budget, period: recap.interval, title: line.name, icon: line.icon, color: line.color,
                                        total: line.amount, before: line.before, compare: compare, lineID: line.id, isSavings: line.isSavings)
                    } label: {
                        RecapLineRow(icon: line.icon, color: line.color, name: line.name, amount: line.amount,
                                     fraction: biggest > 0 ? line.amount / biggest : 0, before: line.before, compare: compare)
                    }
                    .buttonStyle(.plain)
                }
            }
            .card(padding: 16)
        }
    }

    // MARK: - Extras

    @ViewBuilder
    private func extras(_ recap: YearRecap, ledger: Ledger, budget: Budget?) -> some View {
        let streak = streaksOn && budget == nil ? ledger.longestStreak(in: recap.interval, rules: StreakRules.load()) : 0
        if streak >= 2 || !recap.bought.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                SectionTitle(title: "Highlights")
                VStack(alignment: .leading, spacing: 14) {
                    if streak >= 2 {
                        Label("Longest no-spend streak: \(streak) days", systemImage: "flame.fill")
                            .foregroundStyle(.primary)
                            .labelStyle(TintedIconLabel(color: .orange))
                    }
                    if !recap.bought.isEmpty {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(recap.bought.count == 1 ? "Bought 1 thing from your wishlist" : "Bought \(recap.bought.count) things from your wishlist")
                                Text(recap.bought.map(\.name).joined(separator: ", "))
                                    .font(.footnote)
                                    .foregroundStyle(Theme.secondaryText)
                            }
                        } icon: {
                            Image(systemName: "gift.fill").foregroundStyle(Theme.savings)
                        }
                    }
                }
                .font(.subheadline)
                .frame(maxWidth: .infinity, alignment: .leading)
                .card(padding: 16)
            }
        }
    }
}

private struct TintedIconLabel: LabelStyle {
    let color: Color
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 8) {
            configuration.icon.foregroundStyle(color)
            configuration.title
        }
    }
}

/// Every year with something logged, newest first.
struct YearListView: View {
    @Environment(LedgerStore.self) private var ledgerStore

    var body: some View {
        let ledger = ledgerStore.ledger
        let thisYear = Calendar.current.component(.year, from: ledger.now)
        List {
            Section {
                ForEach(ledger.recapYears, id: \.self) { year in
                    NavigationLink {
                        YearRecapView(year: year)
                    } label: {
                        HStack {
                            Text(String(year))
                            Spacer()
                            if year == thisYear { Text("So far").foregroundStyle(Theme.secondaryText) }
                        }
                    }
                }
            } footer: {
                Text("A look back at each year: what you spent and earned, month by month, and where it went.")
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("Year in review")
    }
}

/// On Home from December 26 to January 31: the year that's ending (or just ended).
struct YearReviewCard: View {
    @Environment(\.accent) private var accent
    let year: Int

    var body: some View {
        NavigationLink {
            YearRecapView(year: year)
        } label: {
            HStack(spacing: 14) {
                IconBadge(systemName: "sparkles", color: accent.color, size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Your \(String(year)) in review").font(.body.weight(.semibold)).foregroundStyle(.primary)
                    Text("What you spent, month by month, and where it went").font(.footnote).foregroundStyle(Theme.secondaryText)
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
