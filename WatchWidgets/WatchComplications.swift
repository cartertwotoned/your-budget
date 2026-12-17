import SwiftUI
import WidgetKit

@main
struct YourBudgetWatchWidgets: WidgetBundle {
    var body: some Widget {
        LeftPercentComplication()
        PrivateComplication()
        StreakComplication()
    }
}

struct FaceEntry: TimelineEntry {
    var date: Date
    var face: WatchFace?
}

/// Reads what the watch app saved. Redraws when the period ends and at midnight (for the streak).
struct FaceProvider: TimelineProvider {
    static let sample = WatchFace(
        name: "Everyday", periods: [.init(start: .distantPast, end: .distantFuture, available: 1200, remaining: 744)],
        streaksOn: true, streakCleanFrom: Calendar.current.date(byAdding: .day, value: -4, to: .now), longestStreak: 9,
        accent: 0x6CC596
    )

    func placeholder(in context: Context) -> FaceEntry { FaceEntry(date: .now, face: Self.sample) }

    func getSnapshot(in context: Context, completion: @escaping (FaceEntry) -> Void) {
        completion(FaceEntry(date: .now, face: context.isPreview ? (WatchFace.load() ?? Self.sample) : WatchFace.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<FaceEntry>) -> Void) {
        let face = WatchFace.load()
        let now = Date.now
        let midnight = Calendar.current.startOfDay(for: now.addingTimeInterval(86_400))
        var dates = [now, midnight]
        if let end = face?.period(at: now)?.end, end > now, end < .distantFuture { dates.append(end) }
        let entries = Set(dates).sorted().map { FaceEntry(date: $0, face: face) }
        completion(Timeline(entries: entries, policy: .atEnd))
    }
}

// MARK: - Left to spend, as a percentage

struct LeftPercentComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "WatchLeftPercent", provider: FaceProvider()) { entry in
            LeftPercentView(entry: entry).containerBackground(for: .widget) { Color.clear }
        }
        .configurationDisplayName("Left to Spend")
        .description("The share of your budget that's left, as a percentage. No amounts are shown.")
        .supportedFamilies([.accessoryCircular, .accessoryCorner, .accessoryRectangular, .accessoryInline])
    }
}

struct LeftPercentView: View {
    @Environment(\.widgetFamily) private var family
    var entry: FaceEntry

    var body: some View {
        let face = entry.face
        let fraction = face?.fractionLeft(at: entry.date) ?? 0
        let over = face?.isOver(at: entry.date) ?? false
        let text = face == nil ? "--" : (over ? "Over" : "\(Int((fraction * 100).rounded(.down)))%")
        let tint = over ? Color.red : WidgetShared.hex(face?.accent ?? 0x6CC596)
        switch family {
        case .accessoryCorner:
            Text(text)
                .font(.system(.body, design: .rounded).weight(.semibold))
                .widgetLabel {
                    Gauge(value: fraction) { Text("Left") }.tint(tint)
                }
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                Text(face?.name ?? "Your Budget").font(.headline).lineLimit(1)
                Text(over ? "Over budget" : "\(text) left").font(.body).foregroundStyle(over ? .red : .primary)
                Gauge(value: fraction) { EmptyView() }.gaugeStyle(.accessoryLinearCapacity).tint(tint)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .accessoryInline:
            Text(face == nil ? "Your Budget" : (over ? "Over in \(face?.name ?? "")" : "\(text) left in \(face?.name ?? "")"))
        default:
            Gauge(value: fraction) { Text("Left") } currentValueLabel: {
                Text(text).font(.system(.body, design: .rounded).weight(.semibold)).minimumScaleFactor(0.5)
            }
            .gaugeStyle(.accessoryCircularCapacity)
            .tint(tint)
        }
    }
}

// MARK: - Symbol only (private)

struct PrivateComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "WatchSymbol", provider: FaceProvider()) { _ in
            PrivateView().containerBackground(for: .widget) { Color.clear }
        }
        .configurationDisplayName("Your Budget")
        .description("Just the Your Budget symbol, to open the app. Shows no numbers, so it's private on an always-on display.")
        .supportedFamilies([.accessoryCircular, .accessoryCorner])
    }
}

struct PrivateView: View {
    @Environment(\.widgetFamily) private var family

    var body: some View {
        if family == .accessoryCorner {
            Image(systemName: "banknote.fill").font(.title3).widgetLabel("Your Budget")
        } else {
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "banknote.fill").font(.title3)
            }
            .accessibilityLabel("Your Budget")
        }
    }
}

// MARK: - No-spend streak

struct StreakComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "WatchStreak", provider: FaceProvider()) { entry in
            StreakView(entry: entry).containerBackground(for: .widget) { Color.clear }
        }
        .configurationDisplayName("No-Spend Streak")
        .description("Days in a row without spending. Turn on streaks in Your Budget on your iPhone.")
        .supportedFamilies([.accessoryCircular, .accessoryCorner, .accessoryRectangular, .accessoryInline])
    }
}

struct StreakView: View {
    @Environment(\.widgetFamily) private var family
    var entry: FaceEntry

    var body: some View {
        let on = entry.face?.streaksOn ?? false
        let days = entry.face?.streak(on: entry.date) ?? 0
        let number = on ? "\(days)" : "Off"
        switch family {
        case .accessoryCorner:
            Image(systemName: "flame.fill").font(.title3).widgetLabel(on ? "\(days)-day streak" : "Streaks off")
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                Label("No-spend streak", systemImage: "flame.fill").font(.headline).lineLimit(1)
                Text(on ? (days == 1 ? "1 day" : "\(days) days") : "Turned off").font(.body)
                if on, let longest = entry.face?.longestStreak, longest > 0 {
                    Text("Longest: \(longest) days").font(.caption).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .accessoryInline:
            Label(on ? "\(days)-day no-spend streak" : "Streaks off", systemImage: "flame.fill")
        default:
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 0) {
                    Image(systemName: "flame.fill").font(.caption)
                    Text(number).font(.system(.title3, design: .rounded).weight(.semibold)).minimumScaleFactor(0.5)
                }
            }
        }
    }
}
