import SwiftData
import SwiftUI

/// Everything waiting to be checked off in each budget's current period.
struct CheckOffListView: View {
    @Environment(LedgerStore.self) private var ledgerStore
    @Environment(\.dismiss) private var dismiss
    @Query private var budgets: [Budget]
    @Query private var estimates: [OccurrenceEstimate]
    @State private var selected: Occurrence?

    var body: some View {
        let ledger = ledgerStore.ledger
        let list = ledger.checkOffList()
        let due = list.filter { $0.date <= ledger.now }
        let later = list.filter { $0.date > ledger.now }
        let toConfirm = ledger.estimatesToConfirm()
        NavigationStack {
            List {
                if list.isEmpty && toConfirm.isEmpty {
                    ContentUnavailableView("All caught up", systemImage: "checkmark.circle", description: Text("Nothing is waiting to be checked off right now."))
                        .listRowBackground(Color.clear)
                }
                if !toConfirm.isEmpty {
                    Section {
                        ForEach(toConfirm) { EntryRowLink(entry: $0, showBudget: ledger.budgets.count > 1) }
                    } header: {
                        Text("Confirm income")
                    } footer: {
                        Text("You logged these ahead of time as estimates. Tap one to enter what you actually received. It counts once confirmed.")
                    }
                }
                if !due.isEmpty {
                    Section {
                        ForEach(due) { row($0, ledger: ledger) }
                    } header: {
                        Text("Ready to check off")
                    } footer: {
                        Text("Tap one to mark it as paid or received. If something didn't happen this time, just leave it. Anything not checked off by the end of the period won't count.")
                    }
                }
                if !later.isEmpty {
                    Section("Later this period") {
                        ForEach(later) { row($0, ledger: ledger) }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("To check off")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .sheet(item: $selected) { CheckOffSheet(occurrence: $0) }
        }
    }

    private func row(_ occurrence: Occurrence, ledger: Ledger) -> some View {
        Button { selected = occurrence } label: {
            OccurrenceRow(occurrence: occurrence, ledger: ledger)
        }
        .buttonStyle(.plain)
    }
}

struct OccurrenceRow: View {
    let occurrence: Occurrence
    let ledger: Ledger

    var body: some View {
        let item = occurrence.item
        let paid = ledger.paidSoFar(item, on: occurrence.date)
        HStack(spacing: 12) {
            Image(systemName: "circle")
                .font(.title3)
                .foregroundStyle(item.tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name).font(.body.weight(.medium))
                Text(subtitle(paid: paid)).font(.footnote)
                    .foregroundStyle(ledger.isOverdue(occurrence) ? Theme.danger : Theme.secondaryText)
            }
            Spacer()
            if item.isVariable, let estimate = ledger.estimate(item, on: occurrence.date) {
                VStack(alignment: .trailing, spacing: 2) {
                    MoneyText(item.isIncome ? estimate.amount : -estimate.amount, signed: item.isIncome)
                        .font(Theme.number(16, weight: .medium))
                        .foregroundStyle(Theme.secondaryText)
                    Text("Estimate").font(.caption2).foregroundStyle(Theme.secondaryText)
                }
            } else if item.isVariable {
                Text("Varies").font(.subheadline).foregroundStyle(Theme.secondaryText)
            } else {
                // Money owed shows what's still outstanding after partial payments.
                let amount = item.isOwed ? max(0, ledger.expectedAmount(item, on: occurrence.date) - paid) : ledger.expectedAmount(item, on: occurrence.date)
                FlowAmount(amount: amount, flow: item.flow(in: nil), tint: item.tint)
                    .font(Theme.number(16, weight: .medium))
            }
        }
        .contentShape(Rectangle())
    }

    private func subtitle(paid: Double) -> String {
        var parts: [String] = []
        if ledger.isOverdue(occurrence) {
            parts.append("Overdue since \(occurrence.date.shortDay)")
        } else if occurrence.item.frequency.hasDate {
            parts.append("Due \(occurrence.date.shortDay)")
        } else {
            parts.append("Anytime this period")
        }
        if let name = occurrence.item.counterpartyName { parts.append(name) }
        if let direction = occurrence.item.transferDirectionText(in: nil) {
            parts.append(direction)
        } else if let budget = occurrence.item.budget, ledger.budgets.count > 1 {
            parts.append(budget.name)
        }
        if paid > 0 { parts.append("\(Money.format(paid)) \(occurrence.item.isIncome ? "received" : (occurrence.item.isTransfer ? "moved" : "paid")) so far") }
        return parts.joined(separator: " · ")
    }
}

/// Mark one bill or income as paid/received, with an amount.
struct CheckOffSheet: View {
    @Environment(LedgerStore.self) private var ledgerStore
    let occurrence: Occurrence
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var estimates: [OccurrenceEstimate]
    @AppStorage(SettingsKey.featurePeople) private var peopleOn = false
    @AppStorage(SettingsKey.messageTemplate) private var template = MessageTemplate.defaultText

    @State private var amount: Double?
    @State private var date = Date()
    @State private var expectRest = true
    @State private var showMessage = false
    @State private var snoozed = false
    @State private var didLoad = false
    /// Lets someone log the real amount early, before the due date.
    @State private var loggingEarly = false

    private var item: RecurringItem { occurrence.item }
    private var ledger: Ledger { ledgerStore.ledger }
    private var stillExpected: Double {
        max(0, item.amount - ledger.paidSoFar(item, on: occurrence.date))
    }
    /// Money owed (to or by someone) can be paid in parts.
    private var isPartial: Bool {
        item.isOwed && !item.isVariable && (amount ?? 0) > 0 && (amount ?? 0) < stillExpected - 0.004
    }
    /// Before the due date, amounts that change are entered as an estimate.
    private var isEstimateMode: Bool { item.isVariable && occurrence.date > .now && !loggingEarly }
    private var existingEstimate: OccurrenceEstimate? { ledger.estimate(item, on: occurrence.date) }
    private var addsTax: Bool { !item.isIncome && item.addsTax && Tax.rate > 0 }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(question).font(Theme.display(24))
                        Text(detail).font(.subheadline).foregroundStyle(Theme.secondaryText)
                    }
                    .padding(.vertical, 6)
                    .padding(.horizontal, 4)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }

                if isEstimateMode {
                    Section {
                        Label {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("This is an estimate").font(.subheadline.weight(.semibold))
                                Text("It's used for \"Expected income\" and your estimates, but isn't spendable. On \(occurrence.date.shortDay) you'll be asked for the real amount.")
                                    .font(.footnote)
                                    .foregroundStyle(Theme.secondaryText)
                            }
                        } icon: {
                            Image(systemName: "clock.badge.questionmark").foregroundStyle(Theme.warning)
                        }
                    }
                } else if item.isVariable, let existingEstimate {
                    Section {
                        Label("You estimated \(Money.format(existingEstimate.amount)). Change it to the real amount if it's different.", systemImage: "pencil.and.list.clipboard")
                            .font(.subheadline)
                    }
                }

                Section {
                    AmountField(value: $amount, large: true)
                        .padding(.vertical, 6)
                    if addsTax, let amount, amount > 0 {
                        HStack {
                            Text("\(Money.format(amount)) + \(Money.format(Tax.total(amount, rate: Tax.rate) - amount)) tax")
                                .foregroundStyle(Theme.secondaryText)
                            Spacer()
                            Text("= \(Money.format(Tax.total(amount, rate: Tax.rate)))").fontWeight(.semibold)
                        }
                        .font(.subheadline)
                    }
                    if !isEstimateMode {
                        // Money that has changed hands can't be dated in the future.
                        DatePicker(item.isIncome ? "Received" : (item.isTransfer ? "Moved" : "Paid"), selection: $date, in: ...Date.now)
                    }
                } footer: {
                    if isEstimateMode {
                        Text("Your best guess is fine. You can change it anytime before then.")
                    } else if item.isVariable {
                        Text("This amount changes each time, so type in what it was\(addsTax ? ", before tax" : "").")
                    } else if item.isOwed && ledger.paidSoFar(item, on: occurrence.date) > 0 {
                        Text("\(Money.format(ledger.paidSoFar(item, on: occurrence.date))) of \(Money.format(item.amount)) has already been \(item.isIncome ? "received" : "paid").")
                    }
                }

                if isPartial {
                    Section {
                        ExplainedToggle(
                            title: item.isIncome ? "Expect the rest later" : "I'll pay the rest later",
                            explanation: expectRest
                                ? "This stays on your check-off list until the remaining \(Money.format(stillExpected - (amount ?? 0))) is \(item.isIncome ? "received" : "paid")."
                                : "This will be marked as done, even though it's less than the full amount.",
                            isOn: $expectRest
                        )
                    }
                }

                if isEstimateMode {
                    Section {
                        Button {
                            Store.setEstimate(amount, for: occurrence, context: context)
                            dismiss()
                        } label: {
                            Text("Save estimate").font(.headline).frame(maxWidth: .infinity)
                        }
                        .disabled((amount ?? 0) <= 0)
                        if existingEstimate != nil {
                            Button("Remove estimate", role: .destructive) {
                                Store.setEstimate(nil, for: occurrence, context: context)
                                dismiss()
                            }
                            .frame(maxWidth: .infinity)
                        }
                        Button("Already \(item.isIncome ? "received" : "paid")? Log the real amount") {
                            withAnimation { loggingEarly = true }
                            date = .now
                        }
                        .frame(maxWidth: .infinity)
                    }
                } else {
                    Section {
                        Button {
                            guard let amount, amount > 0 else { return }
                            Store.checkOff(occurrence, amount: amount, date: date, closes: !(isPartial && expectRest), context: context)
                            dismiss()
                        } label: {
                            Text(item.isIncome ? "Mark as received" : (item.isTransfer ? "Mark as moved" : "Mark as paid"))
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                        }
                        .disabled((amount ?? 0) <= 0)

                        if occurrence.date <= .now {
                            Button {
                                Notifications.snooze(occurrence, ledger: ledger)
                                snoozed = true
                            } label: {
                                Text(snoozed ? "We'll ask again tomorrow" : "Not yet, remind me tomorrow")
                                    .frame(maxWidth: .infinity)
                            }
                            .disabled(snoozed)
                        }

                        if canText {
                            Button {
                                showMessage = true
                            } label: {
                                Label("Text \(item.activePerson?.firstName ?? "")", systemImage: "message.fill")
                                    .frame(maxWidth: .infinity)
                            }
                        }
                    } footer: {
                        if canText {
                            Text("Opens Messages with a reminder already written. You can change the wording in Settings → Text message.")
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .scrollDismissesKeyboard(.interactively)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            .onAppear {
                guard !didLoad else { return }
                didLoad = true
                if !item.isVariable {
                    amount = item.isOwed ? stillExpected : item.amount
                } else if let existingEstimate {
                    amount = existingEstimate.amount
                }
                date = .now
            }
            .sheet(isPresented: $showMessage) {
                if let person = item.activePerson {
                    MessageComposer(
                        recipients: [person.phone],
                        body: MessageTemplate.fill(template, name: person.firstName, amount: Money.format(stillExpected), reason: item.name, date: occurrence.date)
                    )
                    .ignoresSafeArea()
                }
            }
        }
    }

    private var canText: Bool {
        peopleOn && item.isIncome && !(item.activePerson?.phone.isEmpty ?? true)
    }

    private var question: String {
        if isEstimateMode {
            return item.isIncome ? "Estimate your paycheck" : "Estimate \(item.name)"
        }
        if item.isTransfer { return "Did you move \(Money.format(stillExpected)) to \(item.transferTo.transferName)?" }
        if item.isIncome {
            if item.isVariable { return "Log your paycheck" }
            if let name = item.counterpartyName { return "Did \(name) pay you \(Money.format(stillExpected))?" }
            return "Did you receive \(item.name)?"
        }
        if let name = item.counterpartyName { return "Did you pay \(name) \(Money.format(stillExpected))?" }
        return "Did you pay \(item.name)?"
    }

    private var detail: String {
        let when = ledger.isOverdue(occurrence)
            ? "Overdue since \(occurrence.date.shortDay)"
            : (item.frequency.hasDate ? "Due \(occurrence.date.shortDay)" : "Anytime this period")
        if item.counterpartyName != nil { return "\(item.name) · \(when)" }
        if item.isTransfer { return "\(item.name) · From \(item.budget.transferName) · \(when)" }
        return when
    }
}
