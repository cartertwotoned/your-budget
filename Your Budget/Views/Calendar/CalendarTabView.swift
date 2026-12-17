import SwiftData
import SwiftUI

/// What appears on one calendar day.
struct DayInfo {
    var entries: [Entry] = []
    var upcoming: [Occurrence] = []
    /// Income logged ahead of time, not yet confirmed.
    var estimated: [Entry] = []
    /// Scheduled wishlist savings still to come.
    var savings: [PlannedSaving] = []
    /// Where this day sits in a no-spend streak, if it's part of one.
    var streak: StreakPosition?
    var resets: [Budget] = []

    /// Dots in display order: purchases, then income, then upcoming items.
    var dots: [(color: Color, hollow: Bool)] {
        entries.filter { !$0.isIncome }.map { ($0.tint, false) }
            + entries.filter(\.isIncome).map { _ in (Theme.income, false) }
            + upcoming.map { ($0.item.tint, true) }
            + estimated.map { _ in (Theme.income, true) }
            + savings.map { _ in (Theme.savings, true) }
    }

    var isEmpty: Bool { entries.isEmpty && upcoming.isEmpty && estimated.isEmpty && savings.isEmpty && resets.isEmpty }
}

/// A day's place in a no-spend streak, so the orange line can connect across the days.
struct StreakPosition {
    let isStart: Bool
    let isEnd: Bool
}

struct CalendarTabView: View {
    @Environment(LedgerStore.self) private var ledgerStore
    @AppStorage(SettingsKey.featureStreaks) private var streaksOn = false
    @AppStorage(SettingsKey.streakExcludedCategories) private var excludedCategories = ""
    @AppStorage(SettingsKey.streakExcludedItems) private var excludedItems = ""
    @AppStorage(SettingsKey.streakExcludedBudgets) private var excludedBudgets = ""
    @Query private var budgets: [Budget]

    @State private var month = Calendar.current.dateInterval(of: .month, for: .now)!.start
    @State private var selectedDay = Calendar.current.startOfDay(for: .now)
    @State private var showLegend = false
    @State private var checkingOff: Occurrence?
    @State private var addingOn: Date?
    @State private var filter = ActivityFilter()

    private let cal = Calendar.current

    var body: some View {
        let ledger = ledgerStore.ledger
        let info = dayInfo(ledger)
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    monthHeader
                    ActivityFilterBar(filter: $filter, showsDates: false)
                    grid(info)
                        .card(padding: 12)
                    dayDetail(info[selectedDay] ?? DayInfo(), ledger: ledger)
                }
                .padding(16)
            }
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Calendar")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button { showLegend = true } label: { Image(systemName: "questionmark.circle") }
                        .accessibilityLabel("What the dots mean")
                }
            }
            .sheet(isPresented: $showLegend) { CalendarLegend().presentationDetents([.medium]) }
            .sheet(item: $checkingOff) { CheckOffSheet(occurrence: $0) }
            .sheet(item: Binding(get: { addingOn.map(IdentifiedDate.init) }, set: { addingOn = $0?.date })) { day in
                EntryEditor(kind: .expense, date: dateForNewEntry(on: day.date))
            }
        }
    }

    // MARK: - Data

    private var gridDays: [Date?] {
        let first = month
        let days = cal.range(of: .day, in: .month, for: first)!.count
        let leading = (cal.component(.weekday, from: first) - cal.firstWeekday + 7) % 7
        var result: [Date?] = Array(repeating: nil, count: leading)
        for offset in 0..<days { result.append(cal.date(byAdding: .day, value: offset, to: first)) }
        while result.count % 7 != 0 { result.append(nil) }
        return result
    }

    private func dayInfo(_ ledger: Ledger) -> [Date: DayInfo] {
        let window = DateInterval(start: month, end: cal.date(byAdding: .month, value: 1, to: month)!)
        var info: [Date: DayInfo] = [:]
        for entry in ledger.entries(in: window) where filter.matches(entry) {
            info[cal.startOfDay(for: entry.date), default: DayInfo()].entries.append(entry)
        }
        for occurrence in ledger.pendingOccurrences(in: window) where filter.matches(occurrence.item) {
            info[cal.startOfDay(for: occurrence.date), default: DayInfo()].upcoming.append(occurrence)
        }
        // Planned wishlist savings and income estimates only show while they fit the filter.
        let showsSavings = filter.categoryID == nil && (filter.kind == .all || filter.kind == .spending)
        for saving in ledger.plannedSavings(in: window) where showsSavings && (filter.budgetID == nil || saving.item.budget?.id == filter.budgetID) {
            info[cal.startOfDay(for: saving.date), default: DayInfo()].savings.append(saving)
        }
        for entry in ledger.estimatedIncome where window.containsHalfOpen(entry.date) && filter.matches(entry) {
            info[cal.startOfDay(for: entry.date), default: DayInfo()].estimated.append(entry)
        }
        if streaksOn {
            let _ = (excludedCategories, excludedItems, excludedBudgets)
            for run in ledger.streakRuns(rules: StreakRules.load()) where run.end >= window.start && run.start < window.end {
                var day = max(run.start, window.start)
                while day <= run.end && day < window.end {
                    // Round the band off at the edges of each week row too, so it doesn't stop flat at the card's edge.
                    let rowStart = cal.component(.weekday, from: day) == cal.firstWeekday
                    let next = cal.date(byAdding: .day, value: 1, to: day)!
                    let rowEnd = cal.component(.weekday, from: next) == cal.firstWeekday
                    info[day, default: DayInfo()].streak = StreakPosition(isStart: day == run.start || rowStart, isEnd: day == run.end || rowEnd)
                    day = cal.date(byAdding: .day, value: 1, to: day)!
                }
            }
        }
        for budget in ledger.budgets where filter.budgetID == nil || budget.id == filter.budgetID {
            for start in budget.periodRule.starts(in: window) {
                info[cal.startOfDay(for: start), default: DayInfo()].resets.append(budget)
            }
        }
        return info
    }

    private func dateForNewEntry(on day: Date) -> Date {
        if cal.isDateInToday(day) { return .now }
        return cal.date(bySettingHour: 12, minute: 0, second: 0, of: day) ?? day
    }

    // MARK: - Header

    private var monthHeader: some View {
        HStack {
            Text(month.formatted(.dateTime.month(.wide).year()))
                .font(Theme.display(24))
            Spacer()
            if !cal.isDate(month, equalTo: .now, toGranularity: .month) {
                Button("Today") {
                    month = cal.dateInterval(of: .month, for: .now)!.start
                    selectedDay = cal.startOfDay(for: .now)
                }
                .font(.subheadline.weight(.medium))
            }
            Button { shiftMonth(-1) } label: {
                Image(systemName: "chevron.left").frame(width: 36, height: 36)
            }
            .accessibilityLabel("Previous month")
            Button { shiftMonth(1) } label: {
                Image(systemName: "chevron.right").frame(width: 36, height: 36)
            }
            .accessibilityLabel("Next month")
        }
        .foregroundStyle(.primary)
    }

    private func shiftMonth(_ delta: Int) {
        month = cal.date(byAdding: .month, value: delta, to: month)!
        selectedDay = month
    }

    // MARK: - Grid

    private func grid(_ info: [Date: DayInfo]) -> some View {
        let symbols = cal.veryShortWeekdaySymbols
        let ordered = (0..<7).map { symbols[(cal.firstWeekday - 1 + $0) % 7] }
        return VStack(spacing: 6) {
            HStack(spacing: 0) {
                ForEach(Array(ordered.enumerated()), id: \.offset) { _, symbol in
                    Text(symbol)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.secondaryText)
                        .frame(maxWidth: .infinity)
                }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 4) {
                ForEach(Array(gridDays.enumerated()), id: \.offset) { _, day in
                    if let day {
                        Button { selectedDay = day } label: {
                            DayCell(
                                day: day,
                                info: info[day] ?? DayInfo(),
                                isSelected: cal.isDate(day, inSameDayAs: selectedDay),
                                isToday: cal.isDateInToday(day)
                            )
                        }
                        .buttonStyle(.plain)
                    } else {
                        Color.clear.frame(height: 58)
                    }
                }
            }
        }
    }

    // MARK: - Day detail

    private func dayDetail(_ info: DayInfo, ledger: Ledger) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(selectedDay.formatted(.dateTime.weekday(.wide).month(.wide).day()))
                    .font(.headline)
                Spacer()
                Button { addingOn = selectedDay } label: {
                    Label("Log", systemImage: "plus")
                        .font(.subheadline.weight(.medium))
                }
            }
            if info.isEmpty {
                Text("Nothing on this day.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
            }
            ForEach(info.resets) { budget in
                HStack(spacing: 10) {
                    Capsule().fill(budget.color).frame(width: 18, height: 4)
                    Text("\(budget.name) starts a new period")
                        .font(.subheadline)
                    Spacer()
                }
            }
            ForEach(info.upcoming) { occurrence in
                Button {
                    if !occurrence.item.isAutomatic { checkingOff = occurrence }
                } label: {
                    HStack(spacing: 12) {
                        Circle()
                            .strokeBorder(occurrence.item.tint, lineWidth: 2)
                            .frame(width: 14, height: 14)
                            .frame(width: 36)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(occurrence.item.name).font(.body.weight(.medium))
                            Text(occurrence.item.isAutomatic ? "Upcoming · counts automatically" : "Upcoming · tap to check off")
                                .font(.footnote).foregroundStyle(Theme.secondaryText)
                        }
                        Spacer()
                        if occurrence.item.isVariable {
                            Text("Varies").font(.subheadline).foregroundStyle(Theme.secondaryText)
                        } else {
                            FlowAmount(amount: occurrence.item.amount, flow: occurrence.item.flow(in: nil), muted: true)
                                .font(Theme.number(16, weight: .medium))
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            ForEach(info.savings) { saving in
                HStack(spacing: 12) {
                    Circle()
                        .strokeBorder(Theme.savings, lineWidth: 2)
                        .frame(width: 14, height: 14)
                        .frame(width: 36)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Saving for \(saving.item.name)").font(.body.weight(.medium))
                        Text("Upcoming · set aside automatically").font(.footnote).foregroundStyle(Theme.secondaryText)
                    }
                    Spacer()
                    MoneyText(-saving.amount).font(Theme.number(16, weight: .medium)).foregroundStyle(Theme.secondaryText)
                }
            }
            ForEach(info.estimated) { entry in
                EstimateEntryLink(entry: entry, needsConfirming: entry.date <= ledger.now)
            }
            ForEach(info.entries) { entry in
                EntryRowLink(entry: entry, showBudget: ledger.budgets.count > 1)
            }
        }
        .card(padding: 16)
    }
}

/// Opens the editor (or confirm screen) for income logged ahead of time.
struct EstimateEntryLink: View {
    let entry: Entry
    let needsConfirming: Bool
    @State private var editing = false

    var body: some View {
        Button { editing = true } label: {
            EstimateEntryRow(entry: entry, needsConfirming: needsConfirming)
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $editing) { EntryEditor(entry: entry) }
    }
}

private struct IdentifiedDate: Identifiable {
    let date: Date
    var id: Date { date }
}

/// No-spend streak: a soft orange band behind the date numbers that joins up across the days of a streak,
/// with rounded ends around the first and last day.
struct StreakBand: View {
    let position: StreakPosition?

    var body: some View {
        GeometryReader { geo in
            if let position {
                let height: CGFloat = 30
                let start = position.isStart ? geo.size.width / 2 - height / 2 : 0
                let end = position.isEnd ? geo.size.width / 2 + height / 2 : geo.size.width
                UnevenRoundedRectangle(
                    topLeadingRadius: position.isStart ? height / 2 : 0,
                    bottomLeadingRadius: position.isStart ? height / 2 : 0,
                    bottomTrailingRadius: position.isEnd ? height / 2 : 0,
                    topTrailingRadius: position.isEnd ? height / 2 : 0
                )
                .fill(Color.orange.opacity(0.22))
                .frame(width: max(0, end - start), height: height)
                .offset(x: start, y: (geo.size.height - height) / 2)
            }
        }
        .accessibilityHidden(true)
    }
}

struct DayCell: View {
    @Environment(\.accent) private var accent
    let day: Date
    let info: DayInfo
    let isSelected: Bool
    let isToday: Bool

    var body: some View {
        let dots = info.dots
        VStack(spacing: 3) {
            Text("\(Calendar.current.component(.day, from: day))")
                .font(.system(size: 15, weight: isToday ? .bold : .medium).monospacedDigit())
                .foregroundStyle(isSelected ? .white : (isToday ? accent.color : .primary))
                .frame(width: 30, height: 30)
                .background(isSelected ? accent.fill : .clear, in: Circle())
                .frame(maxWidth: .infinity)
                .background { StreakBand(position: info.streak) }
            // Budget reset line(s), split into segments when several budgets reset on the same day.
            HStack(spacing: 1) {
                ForEach(info.resets) { budget in
                    Capsule().fill(budget.color)
                }
            }
            .frame(width: 22, height: 3)
            .opacity(info.resets.isEmpty ? 0 : 1)
            HStack(spacing: 2) {
                ForEach(Array(dots.prefix(3).enumerated()), id: \.offset) { _, dot in
                    if dot.hollow {
                        Circle().strokeBorder(dot.color, lineWidth: 1.2).frame(width: 6, height: 6)
                    } else {
                        Circle().fill(dot.color).frame(width: 6, height: 6)
                    }
                }
                if dots.count > 3 {
                    Text("+").font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.secondaryText)
                }
            }
            .frame(height: 7)
        }
        .frame(maxWidth: .infinity, minHeight: 58)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var accessibilityText: String {
        var parts = [day.formatted(.dateTime.month(.wide).day())]
        let spent = info.entries.filter(\.isExpense).count
        if spent > 0 { parts.append("\(spent) purchase\(spent == 1 ? "" : "s")") }
        let income = info.entries.filter(\.isIncome).count
        if income > 0 { parts.append("\(income) income") }
        let moved = info.entries.filter(\.isTransfer).count
        if moved > 0 { parts.append("\(moved) transfer\(moved == 1 ? "" : "s")") }
        if !info.upcoming.isEmpty { parts.append("\(info.upcoming.count) upcoming") }
        for budget in info.resets { parts.append("\(budget.name) starts a new period") }
        if info.streak != nil { parts.append("part of a no-spend streak") }
        return parts.joined(separator: ", ")
    }
}

struct CalendarLegend: View {
    var body: some View {
        NavigationStack {
            List {
                legendRow("A soft orange band behind the dates joins up the days of a no-spend streak, so you can see how long each one lasted. It only shows with No-spend streaks turned on.") {
                    Capsule().fill(Color.orange.opacity(0.3)).frame(width: 26, height: 12)
                }
                legendRow("A line under the date means a budget starts a new period that day. It uses the budget's color, and is split into pieces if several budgets start a new period that day.") {
                    Capsule().fill(Palette.color(1)).frame(width: 22, height: 4)
                }
                legendRow("A filled dot is something you spent, in its category's color.") {
                    Circle().fill(Palette.color(4)).frame(width: 8, height: 8)
                }
                legendRow("A green dot is income you received.") {
                    Circle().fill(Theme.income).frame(width: 8, height: 8)
                }
                legendRow("A hollow ring is a bill, income or wishlist saving that's still coming up.") {
                    Circle().strokeBorder(Palette.color(2), lineWidth: 1.5).frame(width: 9, height: 9)
                }
                legendRow("A plus means there's more than three things that day. Tap the day to see them all.") {
                    Text("+").font(.caption.weight(.bold)).foregroundStyle(Theme.secondaryText)
                }
            }
            .navigationTitle("What the calendar shows")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private func legendRow<Icon: View>(_ text: String, @ViewBuilder icon: () -> Icon) -> some View {
        HStack(spacing: 14) {
            icon().frame(width: 26)
            Text(text).font(.subheadline)
        }
        .padding(.vertical, 4)
    }
}
