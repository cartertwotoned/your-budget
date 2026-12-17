import SwiftUI
import WidgetKit

// What the widgets draw, compiled into the app too so it can preview them.

// MARK: - Timelines

struct SnapshotEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot?
    /// The budget picked for this widget (nil or "overview" for all budgets).
    var budgetID: String?

    var card: WidgetSnapshot.Card? { snapshot?.card(budgetID) }
    var period: WidgetSnapshot.Period? { card?.period(at: date) }
    var accent: Color {
        guard let a = snapshot?.accent, a.count >= 2 else { return WidgetShared.color(0x2F8F63, 0x6CC596) }
        return WidgetShared.color(a[0], a[1])
    }
}

enum WidgetTimeline {
    /// Now, then every midnight for a week (days left and streaks change), plus the moments periods end.
    static func entries(_ snapshot: WidgetSnapshot?, budgetID: String?, now: Date = .now) -> [SnapshotEntry] {
        let cal = Calendar.current
        let horizon = cal.date(byAdding: .day, value: 8, to: now)!
        var dates: Set<Date> = [now]
        var day = cal.startOfDay(for: now)
        for _ in 0..<8 {
            day = cal.date(byAdding: .day, value: 1, to: day)!
            dates.insert(day)
        }
        let cards = (snapshot.map { [$0.overview] + $0.budgets }) ?? []
        for card in cards {
            for period in card.periods where period.end > now && period.end < horizon { dates.insert(period.end) }
        }
        return dates.sorted().map { SnapshotEntry(date: $0, snapshot: snapshot, budgetID: budgetID) }
    }

    static func preview(budgetID: String? = nil) -> SnapshotEntry {
        SnapshotEntry(date: .now, snapshot: WidgetShared.load() ?? sample, budgetID: budgetID)
    }

    /// Shown in the widget gallery before the app has saved anything.
    static let sample: WidgetSnapshot = {
        let start = Calendar.current.dateInterval(of: .month, for: .now)!
        let period = WidgetSnapshot.Period(
            start: start.start, end: start.end, title: "This month", available: 2400, spent: 1530, remaining: 870,
            isOver: false, leftText: "$870.00", spentText: "$1,530.00", totalText: "$2,400.00",
            segments: [.init(light: 0x3C78C8, dark: 0x6EA4EB, value: 1200), .init(light: 0xD8961E, dark: 0xF2BC55, value: 210),
                       .init(light: 0xCF4F86, dark: 0xEE82AE, value: 120)],
            comparison: "$85.00 less than last month", spentMore: false)
        let card = WidgetSnapshot.Card(id: WidgetShared.overviewID, name: "Overview", isFull: false, periods: [period],
                                       paycheckDate: Calendar.current.date(byAdding: .day, value: 4, to: .now))
        return WidgetSnapshot(
            updatedAt: .now, accent: [0x2F8F63, 0x6CC596, 0x2B7F57], streaksOn: true,
            streakCleanFrom: Calendar.current.date(byAdding: .day, value: -5, to: .now), longestStreak: 12,
            paycheck: .init(name: "Paycheck", date: Calendar.current.date(byAdding: .day, value: 4, to: .now)!),
            overview: card, budgets: [], recent: [
                .init(id: "1", title: "Groceries", detail: "Food", amountText: "−$84.20", flow: "out", date: .now, icon: "fork.knife", light: 0xD8961E, dark: 0xF2BC55),
                .init(id: "2", title: "Coffee", detail: "Food", amountText: "−$4.50", flow: "out", date: .now, icon: "fork.knife", light: 0xD8961E, dark: 0xF2BC55),
                .init(id: "3", title: "Paycheck", detail: "", amountText: "+$1,850.00", flow: "in", date: .now, icon: "arrow.down.left", light: 0x2F8F63, dark: 0x6CC596),
            ], multipleBudgets: false)
    }()
}

// MARK: - Pieces

/// The budget ring: spending by category, with the faint part being what's left. Over budget turns it red.
struct WidgetRing: View {
    let period: WidgetSnapshot.Period
    var lineWidth: CGFloat = 10

    var body: some View {
        ZStack {
            Circle().stroke(Color.primary.opacity(0.1), lineWidth: lineWidth)
            if period.isOver {
                Circle().stroke(Color.red, lineWidth: lineWidth).widgetAccentable()
            } else {
                ForEach(Array(arcs.enumerated()), id: \.offset) { _, arc in
                    Circle()
                        .trim(from: arc.from, to: arc.to)
                        .stroke(arc.color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .butt))
                        .rotationEffect(.degrees(-90))
                        .widgetAccentable()
                }
            }
        }
        .padding(lineWidth / 2)
    }

    private var arcs: [(from: Double, to: Double, color: Color)] {
        let total = max(period.available, period.spent, 0.01)
        var start = 0.0
        var result: [(Double, Double, Color)] = []
        for segment in period.segments where segment.value > 0 {
            let end = min(1, start + segment.value / total)
            result.append((start, end, WidgetShared.color(segment.light, segment.dark)))
            start = end
        }
        return result
    }
}

/// Shown until the app has been opened once.
struct WidgetNeedsApp: View {
    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: "chart.pie.fill").font(.title2)
            Text("Open Your Budget to get started").font(.caption).multilineTextAlignment(.center)
        }
        .foregroundStyle(.secondary)
    }
}

enum WidgetLinks {
    static let home = URL(string: "yourbudget://home")!
    static let activity = URL(string: "yourbudget://activity")!
    static func budget(_ id: String?) -> URL {
        guard let id, id != WidgetShared.overviewID else { return home }
        return URL(string: "yourbudget://budget/\(id)")!
    }
}

extension SnapshotEntry {
    /// "Payday in 4 days" for Full budgets with a paycheck, otherwise "Resets in 12 days".
    var nextText: String? {
        guard let card, let period else { return nil }
        if card.isFull || card.id == WidgetShared.overviewID, let payday = card.paycheckDate, payday >= Calendar.current.startOfDay(for: date) {
            let days = WidgetShared.daysUntil(payday, from: date)
            return days == 0 ? "Payday today" : (days == 1 ? "Payday tomorrow" : "Payday in \(days) days")
        }
        let days = WidgetShared.daysUntil(period.end, from: date)
        return days <= 1 ? "Resets tomorrow" : "Resets in \(days) days"
    }

    var cardTitle: String {
        guard let card else { return "Your Budget" }
        return card.id == WidgetShared.overviewID ? "All budgets" : card.name
    }
}

// MARK: - Next paycheck (Lock Screen)


struct PaycheckWidgetView: View {
    @Environment(\.widgetFamily) private var environmentFamily
    let entry: SnapshotEntry
    /// Set only by the app's debug preview, where there's no real widget to say its size.
    var familyOverride: WidgetFamily?
    private var family: WidgetFamily { familyOverride ?? environmentFamily }

    private var days: Int? {
        guard let payday = entry.snapshot?.paycheck?.date else { return nil }
        return WidgetShared.daysUntil(payday, from: entry.date)
    }

    var body: some View {
        Group {
            switch family {
            case .accessoryInline:
                Label(days.map(WidgetShared.daysText) ?? "No paycheck", systemImage: "banknote")
            case .accessoryCircular:
                ZStack {
                    AccessoryWidgetBackground()
                    VStack(spacing: 0) {
                        Image(systemName: "banknote").font(.caption)
                        if let days {
                            Text(days == 0 ? "Today" : "\(days)").font(.system(.title3, design: .rounded).weight(.bold))
                                .minimumScaleFactor(0.5)
                            if days > 0 { Text(days == 1 ? "day" : "days").font(.caption2) }
                        } else {
                            Text("–").font(.title3.weight(.bold))
                        }
                    }
                }
            default:
                VStack(alignment: .leading, spacing: 1) {
                    Label("Next paycheck", systemImage: "banknote").font(.caption2.weight(.semibold))
                    Text(days.map(WidgetShared.daysText) ?? "None set up").font(.system(.title3, design: .rounded).weight(.bold))
                    if let name = entry.snapshot?.paycheck?.name { Text(name).font(.caption2).lineLimit(1) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .containerBackground(.clear, for: .widget)
    }
}


// MARK: - No-spend streak


struct StreakWidgetView: View {
    @Environment(\.widgetFamily) private var environmentFamily
    let entry: SnapshotEntry
    /// Set only by the app's debug preview, where there's no real widget to say its size.
    var familyOverride: WidgetFamily?
    private var family: WidgetFamily { familyOverride ?? environmentFamily }

    private var on: Bool { entry.snapshot?.streaksOn ?? false }
    private var days: Int { entry.snapshot?.streak(on: entry.date) ?? 0 }
    private var dayText: String { days == 1 ? "1 day" : "\(days) days" }

    var body: some View {
        switch family {
        case .accessoryInline:
            Label(on ? dayText : "Streaks off", systemImage: "flame.fill")
                .containerBackground(.clear, for: .widget)
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 0) {
                    Image(systemName: "flame.fill").font(.caption)
                    Text(on ? "\(days)" : "Off").font(.system(.title3, design: .rounded).weight(.bold)).minimumScaleFactor(0.5)
                }
            }
            .containerBackground(.clear, for: .widget)
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 1) {
                Label("No-spend streak", systemImage: "flame.fill").font(.caption2.weight(.semibold))
                Text(on ? dayText : "Off").font(.system(.title3, design: .rounded).weight(.bold))
                if on { Text("Longest: \(max(days, entry.snapshot?.longestStreak ?? 0)) days").font(.caption2) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .containerBackground(.clear, for: .widget)
        default:
            VStack(alignment: .leading, spacing: 4) {
                Image(systemName: "flame.fill").font(.title2).foregroundStyle(.orange).widgetAccentable()
                Spacer(minLength: 0)
                if on {
                    Text("\(days)").font(.system(size: 44, weight: .bold, design: .rounded)).minimumScaleFactor(0.5).widgetAccentable()
                    Text(days == 1 ? "day without spending" : "days without spending").font(.caption).foregroundStyle(.secondary)
                    Text("Longest: \(max(days, entry.snapshot?.longestStreak ?? 0)) days").font(.caption2).foregroundStyle(.secondary)
                } else {
                    Text("No-spend streaks are off").font(.subheadline.weight(.semibold))
                    Text("Turn them on in Settings").font(.caption).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .containerBackground(.background, for: .widget)
        }
    }
}


// MARK: - Budget ring


struct BudgetRingWidgetView: View {
    @Environment(\.widgetFamily) private var environmentFamily
    let entry: SnapshotEntry
    /// Set only by the app's debug preview, where there's no real widget to say its size.
    var familyOverride: WidgetFamily?
    private var family: WidgetFamily { familyOverride ?? environmentFamily }

    var body: some View {
        Group {
            if let period = entry.period {
                if family == .systemMedium {
                    HStack(spacing: 16) {
                        ring(period, size: 120)
                        VStack(alignment: .leading, spacing: 8) {
                            Text(entry.cardTitle).font(.headline).lineLimit(1)
                            stat("Spent", period.spentText)
                            stat(period.isOver ? "Over by" : "Left", period.leftText, color: period.isOver ? .red : .primary)
                            if let next = entry.nextText { Text(next).font(.caption).foregroundStyle(.secondary) }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                } else {
                    VStack(spacing: 4) {
                        ring(period, size: 112)
                        Text(entry.cardTitle).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
            } else {
                WidgetNeedsApp()
            }
        }
        .containerBackground(.background, for: .widget)
    }

    private func ring(_ period: WidgetSnapshot.Period, size: CGFloat) -> some View {
        ZStack {
            WidgetRing(period: period, lineWidth: size * 0.1)
            VStack(spacing: 0) {
                Text(period.isOver ? "Over" : "Left").font(.caption2).foregroundStyle(period.isOver ? .red : .secondary)
                Text(period.leftText).font(.system(.headline, design: .rounded).weight(.bold))
                    .foregroundStyle(period.isOver ? .red : .primary)
                    .minimumScaleFactor(0.5).lineLimit(1)
                    .widgetAccentable()
                Text("of \(period.totalText)").font(.system(size: 9)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.6)
            }
            .padding(.horizontal, size * 0.17)
        }
        .frame(width: size, height: size)
    }

    private func stat(_ label: String, _ value: String, color: Color = .primary) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(label).font(.caption2).foregroundStyle(.secondary)
            Text(value).font(.system(.subheadline, design: .rounded).weight(.semibold)).foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.6)
        }
    }
}


// MARK: - Spent


struct SpentWidgetView: View {
    let entry: SnapshotEntry

    var body: some View {
        Group {
            if let period = entry.period {
                VStack(alignment: .leading, spacing: 4) {
                    Text(entry.cardTitle).font(.caption.weight(.semibold)).foregroundStyle(entry.accent).lineLimit(1).widgetAccentable()
                    Text("Spent \(period.title.lowercased())").font(.caption).foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    Text(period.spentText).font(.system(size: 30, weight: .bold, design: .rounded)).minimumScaleFactor(0.5).lineLimit(1)
                    if let comparison = period.comparison {
                        Text(comparison).font(.caption.weight(.medium)).foregroundStyle(period.spentMore ? Color.red : Color.green)
                            .lineLimit(2).minimumScaleFactor(0.8)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            } else {
                WidgetNeedsApp()
            }
        }
        .containerBackground(.background, for: .widget)
    }
}


// MARK: - Left to spend


struct LeftToSpendWidgetView: View {
    @Environment(\.widgetFamily) private var environmentFamily
    let entry: SnapshotEntry
    /// Set only by the app's debug preview, where there's no real widget to say its size.
    var familyOverride: WidgetFamily?
    private var family: WidgetFamily { familyOverride ?? environmentFamily }

    var body: some View {
        if let period = entry.period {
            switch family {
            case .accessoryCircular:
                Gauge(value: max(0, min(1, period.available > 0 ? period.remaining / period.available : 0))) {
                    Image(systemName: "dollarsign")
                } currentValueLabel: {
                    Text(compact(period.remaining)).minimumScaleFactor(0.5)
                }
                .gaugeStyle(.accessoryCircularCapacity)
                .containerBackground(.clear, for: .widget)
            case .accessoryRectangular:
                VStack(alignment: .leading, spacing: 1) {
                    Text(period.isOver ? "Over budget" : "Left to spend").font(.caption2.weight(.semibold))
                    Text(period.leftText).font(.system(.title3, design: .rounded).weight(.bold)).minimumScaleFactor(0.6)
                    if let next = entry.nextText { Text(next).font(.caption2) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .containerBackground(.clear, for: .widget)
            default:
                VStack(alignment: .leading, spacing: 4) {
                    Text(entry.cardTitle).font(.caption.weight(.semibold)).foregroundStyle(entry.accent).lineLimit(1).widgetAccentable()
                    Text(period.isOver ? "Over budget" : "Left to spend").font(.caption).foregroundStyle(period.isOver ? .red : .secondary)
                    Spacer(minLength: 0)
                    Text(period.leftText).font(.system(size: 30, weight: .bold, design: .rounded))
                        .foregroundStyle(period.isOver ? .red : .primary).minimumScaleFactor(0.5).lineLimit(1)
                    Text("of \(period.totalText)").font(.caption2).foregroundStyle(.secondary)
                    if let next = entry.nextText {
                        Text(next).font(.caption.weight(.medium)).foregroundStyle(entry.accent).widgetAccentable()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .containerBackground(.background, for: .widget)
            }
        } else {
            WidgetNeedsApp().containerBackground(.background, for: .widget)
        }
    }

    /// "$870" or "$1.2k", for the small round Lock Screen widget.
    private func compact(_ value: Double) -> String {
        let sign = value < 0 ? "-" : ""
        let amount = abs(value)
        if amount >= 1000 { return "\(sign)\((amount / 1000).formatted(.number.precision(.fractionLength(0...1))))k" }
        return "\(sign)\(Int(amount.rounded()))"
    }
}


// MARK: - Recent activity


struct RecentActivityWidgetView: View {
    @Environment(\.widgetFamily) private var environmentFamily
    let entry: SnapshotEntry
    /// Set only by the app's debug preview, where there's no real widget to say its size.
    var familyOverride: WidgetFamily?
    private var family: WidgetFamily { familyOverride ?? environmentFamily }

    private var count: Int {
        switch family {
        case .systemSmall: 3
        case .systemMedium: 4
        default: 8
        }
    }

    var body: some View {
        Group {
            if let snapshot = entry.snapshot {
                VStack(alignment: .leading, spacing: family == .systemLarge ? 7 : 6) {
                    Text("Recent activity").font(.caption.weight(.semibold)).foregroundStyle(entry.accent).widgetAccentable()
                    if snapshot.recent.isEmpty {
                        Spacer(minLength: 0)
                        Text("Nothing logged yet").font(.caption).foregroundStyle(.secondary)
                    }
                    ForEach(snapshot.recent.prefix(count)) { item in
                        row(item)
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
                WidgetNeedsApp()
            }
        }
        .containerBackground(.background, for: .widget)
    }

    @ViewBuilder
    private func row(_ item: WidgetSnapshot.RecentEntry) -> some View {
        let color = WidgetShared.color(item.light, item.dark)
        if family == .systemSmall {
            HStack(spacing: 4) {
                Text(item.title).font(.caption).lineLimit(1)
                Spacer(minLength: 2)
                Text(item.amountText).font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(item.flow == "in" ? Color.green : .primary).lineLimit(1).minimumScaleFactor(0.7)
            }
        } else {
            HStack(spacing: 10) {
                Image(systemName: item.icon)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(color)
                    .frame(width: 26, height: 26)
                    .background(color.opacity(0.16), in: Circle())
                VStack(alignment: .leading, spacing: 0) {
                    Text(item.title).font(.subheadline.weight(.medium)).lineLimit(1)
                    Text(detail(item)).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 4)
                Text(item.amountText).font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(item.flow == "in" ? Color.green : .primary).lineLimit(1)
            }
        }
    }

    private func detail(_ item: WidgetSnapshot.RecentEntry) -> String {
        let day = Calendar.current.isDateInToday(item.date) ? "Today"
            : (Calendar.current.isDateInYesterday(item.date) ? "Yesterday" : item.date.formatted(.dateTime.month(.abbreviated).day()))
        return item.detail.isEmpty ? day : "\(item.detail) · \(day)"
    }
}
