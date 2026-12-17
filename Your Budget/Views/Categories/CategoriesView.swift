import SwiftData
import SwiftUI

struct CategoriesView: View {
    @Environment(LedgerStore.self) private var ledgerStore
    @Environment(\.modelContext) private var context
    @Query(sort: \Category.sortOrder) private var allCategories: [Category]
    @Query private var budgets: [Budget]
    @AppStorage(SettingsKey.featureCategoryBudgets) private var categoryBudgetsOn = false
    @State private var adding = false
    @State private var limitsBudget: Budget?

    private var categories: [Category] { allCategories.filter { !$0.isTrashed } }

    var body: some View {
        let ledger = ledgerStore.ledger
        let month = OverviewWindow.month.interval()
        let spending = ledger.categoryBreakdown(in: month)
        NavigationStack {
            List {
                Section {
                    ForEach(categories) { category in
                        NavigationLink {
                            CategoryDetailView(category: category)
                        } label: {
                            CategoryRow(
                                category: category,
                                spent: spending.first { $0.category?.id == category.id }?.amount ?? 0
                            )
                        }
                    }
                    .onDelete(perform: delete)
                    .onMove(perform: move)

                    HStack(spacing: 12) {
                        IconBadge(systemName: Optional<Category>.none.iconName, color: Theme.other)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Other").font(.body.weight(.medium))
                            Text("Anything without a category").font(.footnote).foregroundStyle(Theme.secondaryText)
                        }
                        Spacer()
                        MoneyText(spending.first { $0.category == nil }?.amount ?? 0)
                            .font(Theme.number(15, weight: .medium))
                            .foregroundStyle(Theme.secondaryText)
                    }
                } footer: {
                    Text("Amounts are what you've spent this month across all budgets. These started as suggestions. Rename, recolor, delete, or add your own. Swipe left to delete, or tap Edit to reorder.")
                }

                let active = budgets.filter { !$0.isTrashed }.sorted { ($0.sortOrder, $0.createdAt) < ($1.sortOrder, $1.createdAt) }
                if !active.isEmpty {
                    Section {
                        CategoryLimitsButton(budgets: active) { limitsBudget = $0 }
                    } footer: {
                        Text(categoryBudgetsOn
                            ? "Give a category its own spending limit inside a budget, like $400 for Food."
                            : "Category limits are off. Set a limit, like $400 for Food, and they turn on. You can turn them off again in Settings → Features.")
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Categories")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { EditButton() }
                ToolbarItem(placement: .primaryAction) {
                    Button { adding = true } label: { Image(systemName: "plus") }
                        .accessibilityLabel("New category")
                }
            }
            .sheet(isPresented: $adding) { CategoryEditor(category: nil) }
            .sheet(item: $limitsBudget) { CategoryLimitsEditor(budget: $0) }
        }
    }

    private func delete(_ offsets: IndexSet) {
        for index in offsets { Store.trashLong(categories[index]) }
        Store.save(context)
    }

    private func move(from source: IndexSet, to destination: Int) {
        var ordered = categories
        ordered.move(fromOffsets: source, toOffset: destination)
        for (index, category) in ordered.enumerated() { category.sortOrder = index }
        try? context.save()
    }
}

/// Opens a budget's category limits. With more than one budget, asks which one first.
/// Turns category limits on when they're off.
struct CategoryLimitsButton: View {
    let budgets: [Budget]
    let open: (Budget) -> Void
    @AppStorage(SettingsKey.featureCategoryBudgets) private var categoryBudgetsOn = false

    var body: some View {
        let title = categoryBudgetsOn ? "Set category limits" : "Turn on category limits"
        if budgets.count == 1, let only = budgets.first {
            Button { open(only) } label: { Label(title, systemImage: "slider.horizontal.3") }
        } else {
            Menu {
                Section("Which budget?") {
                    ForEach(budgets) { budget in
                        Button(budget.name) { open(budget) }
                    }
                }
            } label: {
                Label(title, systemImage: "slider.horizontal.3")
            }
        }
    }
}

struct CategoryRow: View {
    let category: Category
    let spent: Double

    var body: some View {
        HStack(spacing: 12) {
            IconBadge(systemName: category.icon, color: category.color)
            VStack(alignment: .leading, spacing: 2) {
                Text(category.name).font(.body.weight(.medium))
                let items = category.activeItems
                Text(items.isEmpty ? "No items" : items.map(\.name).joined(separator: ", "))
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryText)
                    .lineLimit(1)
            }
            Spacer()
            MoneyText(spent)
                .font(Theme.number(15, weight: .medium))
                .foregroundStyle(spent > 0 ? .primary : Theme.secondaryText)
        }
    }
}

struct CategoryDetailView: View {
    let category: Category
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var budgets: [Budget]
    @AppStorage(SettingsKey.featureCategoryBudgets) private var categoryBudgetsOn = false
    @State private var editing = false
    @State private var newItem = ""
    @State private var renaming: CategoryItem?
    @State private var renameText = ""
    @State private var limitsBudget: Budget?

    var body: some View {
        List {
            Section {
                HStack(spacing: 14) {
                    IconBadge(systemName: category.icon, color: category.color, size: 52)
                    Text(category.name).font(Theme.display(26))
                    Spacer()
                }
                .listRowBackground(Color.clear)
            }

            Section {
                ForEach(category.activeItems) { item in
                    Text(item.name)
                        .swipeActions {
                            Button(role: .destructive) {
                                Store.trashLong(item)
                                Store.save(context)
                            } label: { Label("Delete", systemImage: "trash") }
                            Button {
                                renameText = item.name
                                renaming = item
                            } label: { Label("Rename", systemImage: "pencil") }
                        }
                }
                .onMove { source, destination in
                    var ordered = category.activeItems
                    ordered.move(fromOffsets: source, toOffset: destination)
                    for (index, item) in ordered.enumerated() { item.sortOrder = index }
                    try? context.save()
                }
                HStack {
                    TextField("Add an item", text: $newItem)
                        .onSubmit(addItem)
                    Button("Add", action: addItem)
                        .disabled(newItem.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            } header: {
                Text("Items")
            } footer: {
                Text("Items are optional details you can pick when logging, like \"Groceries\" inside Food. Swipe an item to rename or delete it.")
            }

            if categoryBudgetsOn {
                Section {
                    let active = budgets.filter { !$0.isTrashed }
                    ForEach(active) { budget in
                        Button { limitsBudget = budget } label: {
                            HStack {
                                Circle().fill(budget.color).frame(width: 10, height: 10)
                                Text(budget.name).foregroundStyle(.primary)
                                Spacer()
                                if let limit = budget.limit(for: category) {
                                    MoneyText(limit.amount).foregroundStyle(Theme.secondaryText)
                                } else {
                                    Text("No limit").foregroundStyle(Theme.secondaryText)
                                }
                                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Theme.secondaryText)
                            }
                            .contentShape(Rectangle())
                        }
                    }
                } header: {
                    Text("Limits")
                } footer: {
                    Text("Each budget can give this category its own limit. Tap a budget to change its limits.")
                }
            }

            Section {
                Button("Delete category", role: .destructive) {
                    Store.trashLong(category)
                    Store.save(context)
                    dismiss()
                }
            } footer: {
                Text("Spending in this category will show as \"Other\". If you restore it from Recently Deleted within 30 days, everything moves back.")
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) { Button("Edit") { editing = true } }
        }
        .sheet(isPresented: $editing) { CategoryEditor(category: category) }
        .sheet(item: $limitsBudget) { CategoryLimitsEditor(budget: $0) }
        .alert("Rename item", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $renameText)
            Button("Save") {
                let trimmed = renameText.trimmingCharacters(in: .whitespaces)
                if !trimmed.isEmpty { renaming?.name = trimmed }
                try? context.save()
                renaming = nil
            }
            Button("Cancel", role: .cancel) { renaming = nil }
        }
    }

    private func addItem() {
        let trimmed = newItem.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        let item = CategoryItem(name: trimmed, sortOrder: (category.activeItems.map(\.sortOrder).max() ?? -1) + 1)
        item.category = category
        context.insert(item)
        try? context.save()
        newItem = ""
    }
}

struct CategoryEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var allCategories: [Category]

    private let existing: Category?
    @State private var name: String
    @State private var colorIndex: Int
    @State private var icon: String

    init(category: Category?) {
        existing = category
        _name = State(initialValue: category?.name ?? "")
        _colorIndex = State(initialValue: category?.colorIndex ?? 0)
        _icon = State(initialValue: category?.icon ?? "tag.fill")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 14) {
                        IconBadge(systemName: icon, color: Palette.color(colorIndex), size: 44)
                        TextField("Category name", text: $name)
                            .font(.title3)
                            .textInputAutocapitalization(.words)
                    }
                }
                Section("Color") { PalettePicker(selection: $colorIndex) }
                Section("Icon") { IconPicker(selection: $icon, color: Palette.color(colorIndex)) }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle(existing == nil ? "New category" : "Edit category")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .fontWeight(.semibold)
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }

    private func save() {
        let category = existing ?? Category(name: name, colorIndex: colorIndex, icon: icon, sortOrder: (allCategories.map(\.sortOrder).max() ?? -1) + 1)
        category.name = name.trimmingCharacters(in: .whitespaces)
        category.colorIndex = colorIndex
        category.icon = icon
        if existing == nil { context.insert(category) }
        try? context.save()
        dismiss()
    }
}
