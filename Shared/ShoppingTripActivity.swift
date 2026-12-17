import ActivityKit
import AppIntents
import Foundation

// Compiled into both the app and the Live Activity extension. The extension can't read the app's
// data (that needs App Groups), so the app sends everything the Live Activity shows, already formatted.

nonisolated struct ShoppingTripAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// Like "$412.50".
        var leftText: String
        var isOver: Bool
        /// Spent during this trip, like "$86.40".
        var spentText: String
        var purchaseCount: Int
        /// The latest purchase, like "Groceries · $23.80".
        var lastPurchase: String?
        /// True once the trip is over (shown as a short summary).
        var ended: Bool = false
        /// "Left in Shopping" or "Left to spend" (when the whole budget is the tighter limit).
        /// Replaces `leftLabel` from the attributes when set.
        var leftLabel: String?
    }

    /// The budget or category the trip follows, like "Personal" or "Shopping".
    var title: String
    /// "Left to spend" or "Left in Shopping".
    var leftLabel: String
    var startedAt: Date
    /// The user's accent color (light text, dark text, solid fill), as hex.
    var accentLight: UInt32
    var accentDark: UInt32
    var accentFill: UInt32
}

/// Ends the running trip. From the Live Activity's button, iOS runs this inside the app.
struct EndShoppingTripIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "End Shopping Trip"
    static let description = IntentDescription("Ends the shopping trip that's running and shows a summary.", categoryName: "Shopping Trips")
    static let openAppWhenRun = false

    init() {}

    func perform() async throws -> some IntentResult {
        #if WIDGET_EXTENSION
        // Normally iOS runs this inside the app. If it ever runs here instead, at least take the
        // Live Activity down; the app notices next time it opens and ends the trip to match.
        for activity in Activity<ShoppingTripAttributes>.activities {
            var state = activity.content.state
            state.ended = true
            await activity.end(ActivityContent(state: state, staleDate: nil), dismissalPolicy: .after(.now.addingTimeInterval(15 * 60)))
        }
        #else
        await MainActor.run { TripActions.endActiveTrip() }
        #endif
        return .result()
    }
}
