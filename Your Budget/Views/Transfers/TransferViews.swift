import SwiftData
import SwiftUI

/// Which way money moves, seen from one budget. Without a budget, a transfer is just "between" two.
enum MoneyFlow {
    case incoming, outgoing, between
}

extension Optional where Wrapped == Budget {
    /// A transfer's other budget, or "a deleted budget" once it's gone.
    var transferName: String {
        guard let budget = self, !budget.isTrashed else { return "a deleted budget" }
        return budget.name
    }
}

extension Entry {
    func flow(in budget: Budget?) -> MoneyFlow {
        if isIncome { return .incoming }
        guard isTransfer else { return .outgoing }
        guard let budget else { return .between }
        return transferTo?.id == budget.id ? .incoming : .outgoing
    }

    /// "Personal → Savings", or seen from one of the two budgets, "Moved to Savings" / "Moved from Personal".
    func transferTitle(in budget: Budget?) -> String {
        switch flow(in: budget) {
        case .incoming: "Moved from \(self.budget.transferName)"
        case .outgoing: "Moved to \(transferTo.transferName)"
        case .between: "\(self.budget.transferName) → \(transferTo.transferName)"
        }
    }

    var tint: Color {
        if isWishlistSavings { return Theme.savings }
        if isIncome { return Theme.income }
        if isTransfer { return Theme.transfer }
        return activeCategory.color
    }

    var iconName: String {
        if isWishlistSavings { return "gift.fill" }
        if isIncome { return "arrow.down.left" }
        if isTransfer { return "arrow.triangle.swap" }
        return activeCategory.iconName
    }
}

extension RecurringItem {
    func flow(in budget: Budget?) -> MoneyFlow {
        if isIncome { return .incoming }
        guard isTransfer else { return .outgoing }
        guard let budget else { return .between }
        return transferTo?.id == budget.id ? .incoming : .outgoing
    }

    var tint: Color {
        if isIncome { return Theme.income }
        if isTransfer { return Theme.transfer }
        return activeCategory.color
    }

    var iconName: String {
        if isIncome { return "arrow.down.left" }
        if isTransfer { return "arrow.triangle.swap" }
        return activeCategory.iconName
    }

    /// For transfers seen from one budget: "To Savings" or "From Personal".
    func transferDirectionText(in budget: Budget?) -> String? {
        guard isTransfer else { return nil }
        switch flow(in: budget) {
        case .incoming: return "From \(self.budget.transferName)"
        case .outgoing: return "To \(transferTo.transferName)"
        case .between: return "\(self.budget.transferName) → \(transferTo.transferName)"
        }
    }
}

/// An amount with a + or − depending on which way it moves. Transfers seen from outside both budgets have no sign.
struct FlowAmount: View {
    let amount: Double
    let flow: MoneyFlow
    var tint: Color = Theme.income
    var muted = false

    var body: some View {
        MoneyText(flow == .outgoing ? -amount : amount, signed: flow != .between)
            .foregroundStyle(muted || flow == .between ? Theme.secondaryText : (flow == .incoming ? tint : .primary))
    }
}

/// Move money from a Full budget to another budget, once (or edit one that was moved).
struct TransferEditor: View {
    @Environment(LedgerStore.self) private var ledgerStore
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var allBudgets: [Budget]

    private let existing: Entry?
    @State private var amount: Double?
    @State private var fromID: UUID?
    @State private var toID: UUID?
    @State private var date: Date
    @State private var note: String
    @State private var confirmDelete = false

    init(from: Budget? = nil, to: Budget? = nil) {
        existing = nil
        _amount = State(initialValue: nil)
        _fromID = State(initialValue: from?.id)
        _toID = State(initialValue: to?.id)
        _date = State(initialValue: .now)
        _note = State(initialValue: "")
    }

    init(entry: Entry) {
        existing = entry
        _amount = State(initialValue: entry.amount)
        _fromID = State(initialValue: entry.budget?.id)
        _toID = State(initialValue: entry.transferTo?.id)
        _date = State(initialValue: entry.date)
        _note = State(initialValue: entry.note)
    }

    private var budgets: [Budget] {
        allBudgets.filter { !$0.isTrashed }.sorted { ($0.sortOrder, $0.createdAt) < ($1.sortOrder, $1.createdAt) }
    }
    /// Only Full budgets can move money out (plus the one an existing transfer already came from).
    private var senders: [Budget] { budgets.filter { $0.isFull || $0.id == existing?.budget?.id } }
    private var from: Budget? { senders.first { $0.id == fromID } ?? senders.first }
    private var receivers: [Budget] { budgets.filter { $0.id != from?.id } }
    private var to: Budget? { receivers.first { $0.id == toID } ?? receivers.first }
    private var isLinkedPayment: Bool { existing?.recurringItem != nil }

    var body: some View {
        NavigationStack {
            Form {
                if senders.isEmpty || receivers.isEmpty {
                    Section {
                        Explanation(senders.isEmpty
                            ? "Only Full budgets can move money out, since their money comes from income you've received. Make one of your budgets a Full budget first."
                            : "You need at least two budgets to move money between them.")
                    }
                } else {
                    Section {
                        AmountField(value: $amount, large: true, autoFocus: existing == nil)
                            .padding(.vertical, 8)
                    } footer: {
                        if let item = existing?.recurringItem, let due = existing?.occurrenceDate {
                            Text("This is the transfer for \"\(item.name)\" due \(due.shortDay). Editing it here only changes this one.")
                        }
                    }

                    Section {
                        Picker("From", selection: Binding(get: { from?.id }, set: { fromID = $0 })) {
                            ForEach(senders) { Text($0.name).tag(Optional($0.id)) }
                        }
                        Picker("To", selection: Binding(get: { to?.id }, set: { toID = $0 })) {
                            ForEach(receivers) { Text($0.name).tag(Optional($0.id)) }
                        }
                    } footer: {
                        Text(explanation)
                    }

                    if existing == nil, let amount, amount > 0, let from, let to {
                        previewSection(amount: amount, from: from, to: to)
                    }

                    Section {
                        TextField("What's it for? (optional)", text: $note)
                        if isLinkedPayment {
                            DatePicker("Date and time", selection: $date, in: ...Date.now)
                        } else {
                            DatePicker("Date and time", selection: $date)
                        }
                    }

                    if existing != nil {
                        Section {
                            Button("Delete", role: .destructive) { confirmDelete = true }
                        } footer: {
                            Text("The money goes back to \(from?.name ?? "the budget it came from"). Deleted items go to Recently Deleted in Settings.")
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(existing == nil ? "Move money" : "Edit transfer")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(existing == nil ? "Move" : "Save") { save() }
                        .fontWeight(.semibold)
                        .disabled((amount ?? 0) <= 0 || from == nil || to == nil)
                }
            }
            .confirmationDialog("Delete this transfer?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    if let existing { Store.trash(existing) }
                    Store.save(context)
                    dismiss()
                }
            }
        }
    }

    private var explanation: String {
        guard let from, let to else { return "" }
        let base = "Moving money isn't spending or income. It lowers what's left in \(from.name) and raises it in \(to.name)."
        if to.isFull { return base }
        return base + " \(to.name) is a Basic budget, so its limit goes up for the period the money arrives in."
    }

    /// What's left in both budgets before and after, for the period the transfer lands in.
    private func previewSection(amount: Double, from: Budget, to: Budget) -> some View {
        let ledger = ledgerStore.ledger
        let fromLeft = ledger.snapshot(for: from, period: from.periodRule.interval(containing: date)).remaining
        let toLeft = ledger.snapshot(for: to, period: to.periodRule.interval(containing: date)).remaining
        return Section {
            previewRow(from.name, before: fromLeft, after: fromLeft - amount)
            previewRow(to.name, before: toLeft, after: toLeft + amount)
            if amount > fromLeft + 0.004 {
                Label {
                    Text(fromLeft > 0
                        ? "That's more than the \(Money.format(fromLeft)) left in \(from.name). You can still move it, but \(from.name) will show as over budget."
                        : "\(from.name) has nothing left this period. You can still move it, but it will show as over budget.")
                        .font(.subheadline)
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.warning)
                }
            }
        } header: {
            Text("Left to spend")
        }
    }

    private func previewRow(_ name: String, before: Double, after: Double) -> some View {
        HStack {
            Text(name)
            Spacer()
            MoneyText(before).foregroundStyle(Theme.secondaryText)
            Image(systemName: "arrow.right").font(.caption).foregroundStyle(Theme.secondaryText)
            MoneyText(after).fontWeight(.semibold).foregroundStyle(after < -0.004 ? Theme.danger : .primary)
        }
        .font(.subheadline)
        .accessibilityElement(children: .combine)
    }

    private func save() {
        guard let amount, amount > 0, let from, let to else { return }
        if let existing {
            existing.amount = amount
            existing.budget = from
            existing.transferTo = to
            existing.date = date
            existing.note = note.trimmingCharacters(in: .whitespaces)
        } else {
            Store.transfer(amount, from: from, to: to, date: date, note: note, context: context)
        }
        Store.save(context)
        dismiss()
    }
}
