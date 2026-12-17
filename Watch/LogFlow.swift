import SwiftUI
import WatchKit

enum LogRoute: Hashable {
    case spentOn
    case items(WatchPayload.SpendingCategory)
    case budget
    case logged(WatchPayload.Log)
}

/// Logging a purchase: type the amount, pick what it was for, done.
struct LogFlow: View {
    @Environment(WatchStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var path: [LogRoute] = []
    @State private var amountText = ""
    @State private var addTax = false
    @State private var budgetID: String?

    private var amount: Double { Double(amountText) ?? 0 }

    var body: some View {
        NavigationStack(path: $path) {
            Keypad(text: $amountText) { path.append(.spentOn) }
                .navigationDestination(for: LogRoute.self) { route in
                    switch route {
                    case .spentOn:
                        SpentOnList(amount: amount, addTax: $addTax, budgetID: budgetID, onPick: log)
                    case .items(let category):
                        ItemList(category: category, onPick: log)
                    case .budget:
                        BudgetPicker(budgetID: $budgetID)
                    case .logged(let log):
                        LoggedView(log: log) { dismiss() }
                    }
                }
        }
        .onAppear {
            if budgetID == nil { budgetID = store.defaultBudget?.id }
            #if DEBUG
            switch WatchDebug.screen {
            case "spentOn": amountText = "9.44"; path = [.spentOn]
            case "items":
                amountText = "9.44"
                if let food = store.categories.first(where: { !$0.items.isEmpty }) { path = [.spentOn, .items(food)] }
            case "logged":
                amountText = "9.44"
                log(store.categories.first, nil)
            default: break
            }
            #endif
        }
    }

    private func log(_ category: WatchPayload.SpendingCategory?, _ item: WatchPayload.SpendingItem?) {
        let log = store.log(amount: amount, addTax: addTax, category: category, item: item, budgetID: budgetID)
        path.append(.logged(log))
    }
}

// MARK: - Amount

struct Keypad: View {
    @Environment(WatchStore.self) private var store
    @Binding var text: String
    var onNext: () -> Void

    private let rows = [["1", "2", "3"], ["4", "5", "6"], ["7", "8", "9"], [".", "0", "⌫"]]

    var body: some View {
        VStack(spacing: 4) {
            Text(store.symbol + (text.isEmpty ? "0" : text))
                .font(.system(.title2, design: .rounded).weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(text.isEmpty ? .secondary : .primary)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .frame(maxWidth: .infinity)
                .accessibilityLabel("Amount")
                .accessibilityValue(text.isEmpty ? "0" : text)
            ForEach(rows, id: \.self) { row in
                HStack(spacing: 4) {
                    ForEach(row, id: \.self) { key in
                        Button { press(key) } label: {
                            Group {
                                if key == "⌫" {
                                    Image(systemName: "delete.left")
                                } else {
                                    Text(key)
                                }
                            }
                            .font(.system(.title3, design: .rounded).weight(.medium))
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(Color.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 8))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(key == "⌫" ? "Delete" : (key == "." ? "Point" : key))
                    }
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Next", action: onNext)
                    .disabled((Double(text) ?? 0) <= 0)
            }
        }
    }

    private func press(_ key: String) {
        switch key {
        case "⌫":
            if !text.isEmpty { text.removeLast() }
        case ".":
            if !text.contains(".") { text = (text.isEmpty ? "0" : text) + "." }
        default:
            let parts = text.split(separator: ".", omittingEmptySubsequences: false)
            if parts.count == 2 {
                guard parts[1].count < 2 else { return }
            } else {
                guard text.count < 7 else { return }
                if text == "0" { text = "" }
            }
            text += key
        }
    }
}

// MARK: - What it was for

struct SpentOnList: View {
    @Environment(WatchStore.self) private var store
    var amount: Double
    @Binding var addTax: Bool
    var budgetID: String?
    var onPick: (WatchPayload.SpendingCategory?, WatchPayload.SpendingItem?) -> Void

    var body: some View {
        List {
            Section {
                if (store.snapshot?.budgets.count ?? 0) > 1 {
                    NavigationLink(value: LogRoute.budget) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Budget")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Text(store.snapshot?.budgets.first { $0.id == budgetID }?.name ?? "")
                                .lineLimit(1)
                        }
                    }
                }
                if store.taxRate > 0 {
                    Toggle(isOn: $addTax) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Add tax (\(WatchMoney.rateText(store.taxRate)))")
                            if addTax {
                                Text("Total " + store.money(WatchMoney.cents(amount * (1 + store.taxRate / 100))))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            Section("Spent on") {
                ForEach(store.categories) { category in
                    if category.items.isEmpty {
                        Button { onPick(category, nil) } label: {
                            CategoryLabel(name: category.name, icon: category.icon, dark: category.dark)
                        }
                    } else {
                        NavigationLink(value: LogRoute.items(category)) {
                            CategoryLabel(name: category.name, icon: category.icon, dark: category.dark)
                        }
                    }
                }
                Button { onPick(nil, nil) } label: {
                    CategoryLabel(name: "Other", icon: "ellipsis.circle.fill", dark: 0x7A7A7A)
                }
            }
        }
        .navigationTitle(store.money(amount))
    }
}

/// A category's items, like Fast food and Groceries in Food.
struct ItemList: View {
    var category: WatchPayload.SpendingCategory
    var onPick: (WatchPayload.SpendingCategory?, WatchPayload.SpendingItem?) -> Void

    var body: some View {
        List {
            Button { onPick(category, nil) } label: {
                CategoryLabel(name: category.name, icon: category.icon, dark: category.dark, detail: "Whole category")
            }
            ForEach(category.items) { item in
                Button { onPick(category, item) } label: {
                    CategoryLabel(name: item.name, icon: category.icon, dark: category.dark)
                }
            }
        }
        .navigationTitle(category.name)
    }
}

struct CategoryLabel: View {
    var name: String
    var icon: String
    var dark: UInt32
    var detail: String?

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(WidgetShared.hex(dark))
                .frame(width: 26, height: 26)
                .background(WidgetShared.hex(dark).opacity(0.2), in: Circle())
            VStack(alignment: .leading, spacing: 1) {
                Text(name)
                    .lineLimit(2)
                if let detail {
                    Text(detail)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}

struct BudgetPicker: View {
    @Environment(WatchStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Binding var budgetID: String?

    var body: some View {
        List(store.snapshot?.budgets ?? [], id: \.id) { budget in
            Button {
                budgetID = budget.id
                dismiss()
            } label: {
                HStack {
                    Text(budget.name)
                        .lineLimit(1)
                    Spacer()
                    if budget.id == budgetID {
                        Image(systemName: "checkmark")
                            .foregroundStyle(.tint)
                    }
                }
            }
        }
        .navigationTitle("Budget")
    }
}

// MARK: - Done

struct LoggedView: View {
    @Environment(WatchStore.self) private var store
    var log: WatchPayload.Log
    var onDone: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 6) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 38))
                    .foregroundStyle(.tint)
                Text("Logged \(store.money(log.total))")
                    .font(.headline)
                    .multilineTextAlignment(.center)
                Text("for \(log.label)")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                if let budget = budget, let left = store.leftText(in: budget) {
                    Text(left)
                        .font(.footnote)
                        .multilineTextAlignment(.center)
                }
                if store.pending.contains(where: { $0.id == log.id }) && !store.phoneReachable {
                    Text("Waiting for iPhone. It's added as soon as your iPhone is nearby.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                Button("Done", action: onDone)
                    .buttonStyle(.borderedProminent)
                    .padding(.top, 4)
                Button("Undo", role: .destructive) {
                    store.undo(log)
                    onDone()
                }
            }
        }
        .navigationBarBackButtonHidden(true)
        .onAppear { WKInterfaceDevice.current().play(.success) }
    }

    private var budget: WidgetSnapshot.Card? {
        let id = log.budgetID?.uuidString ?? store.snapshot?.budgets.first?.id
        return store.snapshot?.budgets.first { $0.id == id }
    }
}
