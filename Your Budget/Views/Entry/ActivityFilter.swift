import SwiftData
import SwiftUI

/// Narrows a list of activity (or the calendar) to one budget, category, type and date range.
struct ActivityFilter: Equatable {
    enum Kind: String, CaseIterable, Identifiable {
        case all, spending, income, transfers
        var id: String { rawValue }
        var label: String {
            switch self {
            case .all: "Everything"
            case .spending: "Spending"
            case .income: "Income"
            case .transfers: "Transfers"
            }
        }
    }

    enum When: String, CaseIterable, Identifiable {
        case any, thisPeriod, thisMonth, lastMonth, thisYear, custom
        var id: String { rawValue }
        var label: String {
            switch self {
            case .any: "Any time"
            case .thisPeriod: "This period"
            case .thisMonth: "This month"
            case .lastMonth: "Last month"
            case .thisYear: "This year"
            case .custom: "Custom…"
            }
        }
    }

    /// "Other" is spending without a category.
    static let otherCategory = "other"

    var budgetID: UUID?
    /// A category's UUID string, or `otherCategory`.
    var categoryID: String?
    var kind: Kind = .all
    var when: When = .any
    var customStart = Calendar.current.date(byAdding: .month, value: -1, to: Calendar.current.startOfDay(for: .now))!
    var customEnd = Calendar.current.startOfDay(for: .now)

    var isActive: Bool { budgetID != nil || categoryID != nil || kind != .all || when != .any }

    /// The dates to show, if limited. "This period" follows the chosen budget (or the first one).
    func interval(budgets: [Budget], now: Date = .now) -> DateInterval? {
        let cal = Calendar.current
        switch when {
        case .any: return nil
        case .thisPeriod:
            let budget = budgets.first { $0.id == budgetID } ?? budgets.first
            return budget?.currentPeriod(now: now)
        case .thisMonth: return cal.dateInterval(of: .month, for: now)
        case .lastMonth: return cal.dateInterval(of: .month, for: cal.date(byAdding: .month, value: -1, to: now)!)
        case .thisYear: return cal.dateInterval(of: .year, for: now)
        case .custom:
            let start = cal.startOfDay(for: min(customStart, customEnd))
            let end = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: max(customStart, customEnd)))!
            return DateInterval(start: start, end: end)
        }
    }

    func matches(_ entry: Entry, in interval: DateInterval? = nil) -> Bool {
        if let interval, !interval.containsHalfOpen(entry.date) { return false }
        if let budgetID, entry.budget?.id != budgetID && entry.transferTo?.id != budgetID { return false }
        switch kind {
        case .all: break
        case .spending: if !entry.isExpense { return false }
        case .income: if !entry.isIncome { return false }
        case .transfers: if !entry.isTransfer { return false }
        }
        if let categoryID {
            guard entry.isExpense, !entry.isWishlistSavings else { return false }
            return (entry.activeCategory?.id.uuidString ?? Self.otherCategory) == categoryID
        }
        return true
    }

    /// For upcoming bills, income and transfers on the calendar.
    func matches(_ item: RecurringItem) -> Bool {
        if let budgetID, item.budget?.id != budgetID && item.transferTo?.id != budgetID && item.split[budgetID] == nil { return false }
        switch kind {
        case .all: break
        case .spending: if !item.isExpense { return false }
        case .income: if !item.isIncome { return false }
        case .transfers: if !item.isTransfer { return false }
        }
        if let categoryID {
            guard item.isExpense else { return false }
            return (item.activeCategory?.id.uuidString ?? Self.otherCategory) == categoryID
        }
        return true
    }
}

/// Chips for each part of the filter, in a row that scrolls sideways.
struct ActivityFilterBar: View {
    @Binding var filter: ActivityFilter
    /// The calendar picks its own dates, so it hides the date chip.
    var showsDates = true
    @Environment(\.accent) private var accent
    @Query private var allBudgets: [Budget]
    @Query(sort: \Category.sortOrder) private var allCategories: [Category]
    @State private var choosingDates = false

    private var budgets: [Budget] {
        allBudgets.filter { !$0.isTrashed }.sorted { ($0.sortOrder, $0.createdAt) < ($1.sortOrder, $1.createdAt) }
    }
    private var categories: [Category] { allCategories.filter { !$0.isTrashed } }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                if budgets.count > 1 {
                    Menu {
                        Picker("Budget", selection: $filter.budgetID) {
                            Text("All budgets").tag(UUID?.none)
                            ForEach(budgets) { Text($0.name).tag(Optional($0.id)) }
                        }
                    } label: {
                        chip(budgets.first { $0.id == filter.budgetID }?.name ?? "All budgets", active: filter.budgetID != nil)
                    }
                }
                Menu {
                    Picker("Category", selection: $filter.categoryID) {
                        Text("All categories").tag(String?.none)
                        ForEach(categories) { Label($0.name, systemImage: $0.icon).tag(Optional($0.id.uuidString)) }
                        Text("Other").tag(Optional(ActivityFilter.otherCategory))
                    }
                } label: {
                    chip(categoryName ?? "All categories", active: filter.categoryID != nil)
                }
                Menu {
                    Picker("Type", selection: $filter.kind) {
                        ForEach(ActivityFilter.Kind.allCases) { Text($0.label).tag($0) }
                    }
                } label: {
                    chip(filter.kind.label, active: filter.kind != .all)
                }
                if showsDates {
                    Menu {
                        Picker("When", selection: Binding(get: { filter.when }, set: { newValue in
                            filter.when = newValue
                            if newValue == .custom { choosingDates = true }
                        })) {
                            ForEach(ActivityFilter.When.allCases) { Text($0.label).tag($0) }
                        }
                    } label: {
                        chip(dateLabel, active: filter.when != .any)
                    }
                }
                if filter.isActive {
                    Button("Clear") { filter = ActivityFilter() }
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(accent.color)
                        .padding(.horizontal, 6)
                }
            }
            .padding(.vertical, 2)
        }
        .sheet(isPresented: $choosingDates) {
            NavigationStack {
                Form {
                    DatePicker("From", selection: $filter.customStart, displayedComponents: .date)
                    DatePicker("To", selection: $filter.customEnd, displayedComponents: .date)
                }
                .scrollContentBackground(.hidden)
                .background(Theme.background)
                .navigationTitle("Dates")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("Done") { choosingDates = false }.fontWeight(.semibold) }
                }
            }
            .presentationDetents([.medium])
        }
    }

    private var categoryName: String? {
        guard let id = filter.categoryID else { return nil }
        if id == ActivityFilter.otherCategory { return "Other" }
        return categories.first { $0.id.uuidString == id }?.name
    }

    private var dateLabel: String {
        guard filter.when == .custom else { return filter.when.label }
        let style = Date.FormatStyle.dateTime.month(.abbreviated).day()
        return "\(filter.customStart.formatted(style)) – \(filter.customEnd.formatted(style))"
    }

    private func chip(_ title: String, active: Bool) -> some View {
        HStack(spacing: 4) {
            Text(title).lineLimit(1)
            Image(systemName: "chevron.down").font(.caption2.weight(.semibold))
        }
        .font(.subheadline.weight(.medium))
        .foregroundStyle(active ? .white : .primary)
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(active ? AnyShapeStyle(accent.fill) : AnyShapeStyle(Theme.card), in: Capsule())
        .overlay(Capsule().strokeBorder(Theme.hairline, lineWidth: active ? 0 : 1))
    }
}
