import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

@main
struct YourBudgetLiveActivityBundle: WidgetBundle {
    var body: some Widget {
        ShoppingTripLiveActivity()
        BudgetRingWidget()
        LeftToSpendWidget()
        SpentWidget()
        StreakWidget()
        RecentActivityWidget()
        PaycheckWidget()
    }
}

/// The shopping trip on the Lock Screen and in the Dynamic Island.
struct ShoppingTripLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ShoppingTripAttributes.self) { context in
            TripLockScreenView(context: context)
                .activityBackgroundTint(nil)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(context.state.leftLabel ?? context.attributes.leftLabel)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Text(context.state.leftText)
                            .font(.title2.weight(.bold).monospacedDigit())
                            .foregroundStyle(context.state.isOver ? Color.red : Color.white)
                            .minimumScaleFactor(0.6)
                            .lineLimit(1)
                    }
                    .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("Spent")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Text(context.state.spentText)
                            .font(.headline.monospacedDigit())
                    }
                    .padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    if context.state.ended {
                        TripSummaryLine(context: context)
                    } else {
                        TripButtons(context: context, dark: true)
                    }
                }
            } compactLeading: {
                Image(systemName: "cart.fill")
                    .foregroundStyle(TripColors.accent(context.attributes, dark: true))
            } compactTrailing: {
                Text(context.state.leftText)
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(context.state.isOver ? Color.red : Color.white)
                    .frame(maxWidth: 64)
                    .minimumScaleFactor(0.6)
            } minimal: {
                Image(systemName: "cart.fill")
                    .foregroundStyle(TripColors.accent(context.attributes, dark: true))
            }
            .keylineTint(TripColors.accent(context.attributes, dark: true))
        }
    }
}

struct TripLockScreenView: View {
    let context: ActivityViewContext<ShoppingTripAttributes>
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let accent = TripColors.accent(context.attributes, dark: scheme == .dark)
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: context.state.ended ? "checkmark" : "cart.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background(TripColors.fill(context.attributes), in: Circle())
                VStack(alignment: .leading, spacing: 1) {
                    Text(context.state.ended ? "Shopping trip ended" : (context.state.leftLabel ?? context.attributes.leftLabel))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(context.state.leftText)
                        .font(.system(size: 28, weight: .bold).monospacedDigit())
                        .foregroundStyle(context.state.isOver ? Color.red : Color.primary)
                        .minimumScaleFactor(0.6)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 2) {
                    if !context.state.ended {
                        Text(timerInterval: context.attributes.startedAt...context.attributes.startedAt.addingTimeInterval(8 * 3600), countsDown: false)
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 70, alignment: .trailing)
                    }
                    Text("Spent \(context.state.spentText)")
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                    Text(context.attributes.title)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            if context.state.ended {
                TripSummaryLine(context: context)
            } else {
                HStack(spacing: 8) {
                    Text(context.state.lastPurchase ?? "No purchases yet")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer(minLength: 6)
                    TripButtons(context: context, dark: scheme == .dark)
                        .fixedSize()
                }
            }
        }
        .padding(16)
        .tint(accent)
    }
}

struct TripButtons: View {
    let context: ActivityViewContext<ShoppingTripAttributes>
    let dark: Bool

    var body: some View {
        HStack(spacing: 8) {
            Link(destination: URL(string: "yourbudget://log-trip")!) {
                Label("Log purchase", systemImage: "plus")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .foregroundStyle(.white)
                    .background(TripColors.fill(context.attributes), in: Capsule())
            }
            Button(intent: EndShoppingTripIntent()) {
                Text("End")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
            }
            .buttonStyle(.plain)
            .foregroundStyle(TripColors.accent(context.attributes, dark: dark))
            .background(TripColors.accent(context.attributes, dark: dark).opacity(0.16), in: Capsule())
        }
    }
}

struct TripSummaryLine: View {
    let context: ActivityViewContext<ShoppingTripAttributes>

    var body: some View {
        let count = context.state.purchaseCount
        Text("Trip total \(context.state.spentText) across \(count) purchase\(count == 1 ? "" : "s")")
            .font(.caption.weight(.medium))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

enum TripColors {
    static func color(_ hex: UInt32) -> Color {
        Color(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }

    static func accent(_ attributes: ShoppingTripAttributes, dark: Bool) -> Color {
        color(dark ? attributes.accentDark : attributes.accentLight)
    }

    static func fill(_ attributes: ShoppingTripAttributes) -> Color {
        color(attributes.accentFill)
    }
}
