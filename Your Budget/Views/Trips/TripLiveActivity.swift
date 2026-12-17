import ActivityKit
import Foundation
import SwiftData
import UIKit

/// Trip actions that can come from the app, a Shortcut, or the Live Activity's End button.
@MainActor
enum TripActions {
    /// Shown in the app after a trip ends, like "Trip total $86.40 across 4 purchases".
    static var lastSummary: String?

    static func endActiveTrip() {
        let context = AppData.container.mainContext
        guard let trip = Store.activeTrip(context) else {
            // Nothing running in the app, but make sure no Live Activity is left behind.
            TripLive.sync(context)
            return
        }
        end(trip, context: context)
    }

    static func end(_ trip: ShoppingTrip, context: ModelContext) {
        Store.endTrip(trip, context: context)
        // Update the Live Activity directly too, in case this runs in the background from its End button.
        TripLive.sync(context)
        let ledger = Store.ledger(context)
        let count = ledger.tripEntries(trip).count
        lastSummary = "Trip total \(Money.format(ledger.tripSpent(trip))) across \(count) purchase\(count == 1 ? "" : "s")."
    }
}

/// Keeps the shopping trip Live Activity matching the data. Runs after every save and refresh.
@MainActor
enum TripLive {
    static func sync(_ context: ModelContext) {
        let activities = Activity<ShoppingTripAttributes>.activities
        let ledger = Store.ledger(context)

        guard let trip = Store.activeTrip(context) else {
            // No trip running: show a short summary of the one that just ended, then go away.
            let finished = ((try? context.fetch(FetchDescriptor<ShoppingTrip>())) ?? [])
                .filter { !$0.isActive }
                .max { ($0.endedAt ?? .distantPast) < ($1.endedAt ?? .distantPast) }
            for activity in activities {
                var state = activity.content.state
                if let finished, activity.attributes.startedAt == finished.startedAt {
                    state = makeState(finished, ledger: ledger)
                }
                state.ended = true
                let final = ActivityContent(state: state, staleDate: nil)
                Task { await activity.end(final, dismissalPolicy: .after(.now.addingTimeInterval(15 * 60))) }
            }
            return
        }

        let state = makeState(trip, ledger: ledger)
        let mine = activities.first { $0.attributes.startedAt == trip.startedAt }
        for activity in activities where activity.id != mine?.id {
            Task { await activity.end(nil, dismissalPolicy: .immediate) }
        }
        if let mine, mine.activityState == .active || mine.activityState == .stale {
            Task { await mine.update(ActivityContent(state: state, staleDate: nil)) }
        } else if mine != nil || startedActivity(for: trip) {
            // Its Live Activity was ended or swiped away from the Lock Screen: end the trip to match.
            TripActions.end(trip, context: context)
        } else {
            start(trip, state: state)
        }
    }

    /// Remembers which trip already had a Live Activity, so one that's gone was ended on purpose.
    private static let startedKey = "tripActivityStartedAt"

    private static func startedActivity(for trip: ShoppingTrip) -> Bool {
        UserDefaults.standard.double(forKey: startedKey) == trip.startedAt.timeIntervalSince1970
    }

    private static func start(_ trip: ShoppingTrip, state: ShoppingTripAttributes.ContentState) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let accent = AccentChoice(rawValue: UserDefaults.standard.string(forKey: SettingsKey.accentColor) ?? "") ?? .green
        let category = trip.activeCategory
        let attributes = ShoppingTripAttributes(
            title: category?.name ?? trip.budget?.name ?? "Shopping trip",
            leftLabel: state.leftLabel ?? (category.map { "Left in \($0.name)" } ?? "Left to spend"),
            startedAt: trip.startedAt,
            accentLight: accent.hex.light,
            accentDark: accent.hex.dark,
            accentFill: accent.hex.fill
        )
        if (try? Activity.request(attributes: attributes, content: ActivityContent(state: state, staleDate: nil))) != nil {
            UserDefaults.standard.set(trip.startedAt.timeIntervalSince1970, forKey: startedKey)
        }
    }

    static func makeState(_ trip: ShoppingTrip, ledger: Ledger) -> ShoppingTripAttributes.ContentState {
        let left = ledger.tripLeft(trip)
        let entries = ledger.tripEntries(trip)
        let last = entries.first.map { "\($0.displayTitle) · \(Money.format($0.amount))" }
        return ShoppingTripAttributes.ContentState(
            leftText: left < 0 ? "−\(Money.format(-left))" : Money.format(left),
            isOver: left < 0,
            spentText: Money.format(ledger.tripSpent(trip)),
            purchaseCount: entries.count,
            lastPurchase: last,
            ended: !trip.isActive,
            leftLabel: ledger.tripLeftLabel(trip)
        )
    }

    /// Whether Live Activities are allowed for the app (Settings → Your Budget → Live Activities).
    static var enabled: Bool { ActivityAuthorizationInfo().areActivitiesEnabled }
}
