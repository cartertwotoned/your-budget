import SwiftData
import SwiftUI

/// Shared look for the small tiles on Home: a titled card the same size as a budget tile.
struct FeatureTile<Content: View>: View {
    let icon: String
    let title: String
    let color: Color
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.caption.weight(.bold)).foregroundStyle(color)
                Text(title).font(.subheadline.weight(.semibold)).lineLimit(1)
            }
            content()
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, minHeight: 172, alignment: .topLeading)
        .card(padding: 14)
        .accessibilityElement(children: .combine)
    }
}

/// "New budget" or "Turn on more features".
struct DashedTile: View {
    let icon: String
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 10) {
                Image(systemName: icon).font(.title2.weight(.semibold))
                Text(title).font(.subheadline.weight(.medium)).multilineTextAlignment(.center)
            }
            .foregroundStyle(Theme.secondaryText)
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 200)
            .background(
                RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                    .strokeBorder(Theme.hairline, style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
            )
        }
        .buttonStyle(.plain)
    }
}

/// Shows the wishlist item closest to being paid for, or a summary of the list.
struct WishlistTile: View {
    let ledger: Ledger

    var body: some View {
        let open = ledger.openWishlist
        let saving = open.filter { $0.savingMode != .off && $0.totalPrice > 0 }
        let closest = saving.max { ledger.progress($0) < ledger.progress($1) }
        FeatureTile(icon: "gift.fill", title: "Wishlist", color: Theme.savings) {
            if let item = closest {
                RingView(outer: [RingSegment(id: "saved", color: Theme.savings, value: max(0, ledger.saved(item)))], total: item.totalPrice, lineWidth: 8) {
                    Text("\(Int((ledger.progress(item) * 100).rounded()))%")
                        .font(Theme.number(16, weight: .bold))
                }
                .frame(width: 74)
                .frame(maxWidth: .infinity)
                Text(item.name).font(.footnote.weight(.semibold)).lineLimit(1)
                HStack(spacing: 3) {
                    MoneyText(ledger.saved(item), compact: true)
                    Text("of")
                    MoneyText(item.totalPrice, compact: true)
                }
                .font(.caption)
                .foregroundStyle(Theme.secondaryText)
            } else if open.isEmpty {
                Text("Nothing on it yet").font(.subheadline).foregroundStyle(Theme.secondaryText)
                Text("Add things you want and save up for them.").font(.caption).foregroundStyle(Theme.secondaryText)
            } else {
                Text("\(open.count)").font(Theme.number(30, weight: .bold))
                Text(open.count == 1 ? "item" : "items").font(.subheadline).foregroundStyle(Theme.secondaryText)
                MoneyText(open.reduce(0) { $0 + $1.totalPrice }, compact: true)
                    .font(.caption).foregroundStyle(Theme.secondaryText)
            }
        }
    }
}

struct MoneyOwedTile: View {
    let ledger: Ledger

    var body: some View {
        let open = MoneyOwed.open(ledger)
        let toMe = MoneyOwed.remaining(open.filter(\.item.isIncome), ledger)
        let byMe = MoneyOwed.remaining(open.filter { !$0.item.isIncome }, ledger)
        FeatureTile(icon: "arrow.left.arrow.right", title: "Money owed", color: Palette.color(9)) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Owed to you").font(.caption).foregroundStyle(Theme.secondaryText)
                MoneyText(toMe, compact: true)
                    .font(Theme.number(24, weight: .bold))
                    .foregroundStyle(toMe > 0 ? Theme.income : .primary)
                    .minimumScaleFactor(0.6).lineLimit(1)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("You owe").font(.caption).foregroundStyle(Theme.secondaryText)
                MoneyText(byMe, compact: true)
                    .font(Theme.number(18, weight: .semibold))
                    .minimumScaleFactor(0.6).lineLimit(1)
            }
            let overdue = open.filter { ledger.isOverdue($0) }.count
            if overdue > 0 {
                Text("\(overdue) overdue").font(.caption.weight(.semibold)).foregroundStyle(Theme.danger)
            }
        }
    }
}

struct PaycheckTile: View {
    let occurrence: Occurrence
    let ledger: Ledger

    var body: some View {
        let days = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: ledger.now), to: occurrence.date).day ?? 0
        FeatureTile(icon: "banknote.fill", title: "Next paycheck", color: Theme.income) {
            Text(days <= 0 ? "Today" : (days == 1 ? "Tomorrow" : "\(days) days"))
                .font(Theme.number(28, weight: .bold))
                .minimumScaleFactor(0.6).lineLimit(1)
            Text(occurrence.item.name).font(.footnote.weight(.semibold)).lineLimit(1)
            Text(occurrence.date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))
                .font(.caption).foregroundStyle(Theme.secondaryText)
            let amount = ledger.expectedAmount(occurrence.item, on: occurrence.date)
            if amount > 0 {
                MoneyText(amount, signed: true).font(.caption.weight(.medium)).foregroundStyle(Theme.income)
            }
        }
    }
}

/// Bills due in the next 7 days.
struct BillsTile: View {
    let ledger: Ledger

    var body: some View {
        let bills = UpcomingBills.next7Days(ledger)
        let total = bills.reduce(0) { $0 + ledger.expectedAmount($1.item, on: $1.date) }
        FeatureTile(icon: "repeat", title: "Bills this week", color: Palette.color(2)) {
            if bills.isEmpty {
                Text("None").font(Theme.number(26, weight: .bold))
                Text("Nothing due in the next 7 days").font(.caption).foregroundStyle(Theme.secondaryText)
            } else {
                MoneyText(total, compact: true)
                    .font(Theme.number(26, weight: .bold))
                    .minimumScaleFactor(0.6).lineLimit(1)
                Text(bills.count == 1 ? "1 bill" : "\(bills.count) bills").font(.subheadline).foregroundStyle(Theme.secondaryText)
                if let next = bills.first {
                    Text("Next: \(next.item.name), \(next.date.formatted(.dateTime.weekday(.abbreviated)))")
                        .font(.caption).foregroundStyle(Theme.secondaryText).lineLimit(2)
                }
            }
        }
    }
}

enum UpcomingBills {
    static func next7Days(_ ledger: Ledger) -> [Occurrence] {
        let today = Calendar.current.startOfDay(for: ledger.now)
        let window = DateInterval(start: today, end: today.addingTimeInterval(7 * 24 * 3600))
        return ledger.pendingOccurrences(in: window).filter { $0.item.isExpense && $0.item.includeInEstimate }
    }
}

/// Every bill due in the next 30 days, across all budgets.
struct UpcomingBillsView: View {
    @Environment(LedgerStore.self) private var ledgerStore
    @State private var checkingOff: Occurrence?
    @State private var editing: RecurringItem?

    var body: some View {
        let ledger = ledgerStore.ledger
        let today = Calendar.current.startOfDay(for: ledger.now)
        let bills = ledger.pendingOccurrences(in: DateInterval(start: today, end: today.addingTimeInterval(30 * 24 * 3600)))
            .filter { $0.item.isExpense }
        let groups = Dictionary(grouping: bills) { $0.date }
        List {
            if bills.isEmpty {
                ContentUnavailableView("No bills coming up", systemImage: "checkmark.circle", description: Text("Nothing is due in the next 30 days."))
                    .listRowBackground(Color.clear)
            }
            ForEach(groups.keys.sorted(), id: \.self) { day in
                Section(day.formatted(.dateTime.weekday(.wide).month(.wide).day())) {
                    ForEach(groups[day] ?? []) { occurrence in
                        Button {
                            if occurrence.item.isAutomatic { editing = occurrence.item } else { checkingOff = occurrence }
                        } label: {
                            ComingUpRow(occurrence: occurrence, ledger: ledger)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("Upcoming bills")
        .sheet(item: $checkingOff) { CheckOffSheet(occurrence: $0) }
        .sheet(item: $editing) { ItemEditor(item: $0) }
    }
}
