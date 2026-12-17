import AppIntents
import SwiftData
import SwiftUI
import UserNotifications

@main
struct YourBudgetApp: App {
    let container = AppData.container
    @State private var router = AppRouter()

    init() {
        UNUserNotificationCenter.current().delegate = NotificationDelegate.shared
        #if DEBUG
        DemoData.applyLaunchArguments(container.mainContext)
        DemoData.exportIfRequested(container.mainContext)
        IntentSelfTest.runIfRequested()
        #endif
        YourBudgetShortcuts.updateAppShortcutParameters()
        // Here so purchases from the Apple Watch arrive even when the iPhone app starts in the background for them.
        WatchSync.start(container.mainContext)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(router)
                .environment(LedgerStore.shared)
        }
        .modelContainer(container)
    }
}

/// The one database for the app. Shortcuts and Siri actions use it too, even when the app isn't open.
enum AppData {
    static let schema = Schema([Budget.self, Entry.self, Category.self, CategoryItem.self, CategoryLimit.self, Person.self, RecurringItem.self, OccurrenceEstimate.self, WishlistItem.self, ShoppingTrip.self])

    static let container: ModelContainer = {
        #if DEBUG
        let inMemory = ProcessInfo.processInfo.arguments.contains("-inMemory")
        #else
        let inMemory = false
        #endif
        // Set here so it's in place however the app starts, including in the background for a
        // Live Activity button or a Shortcut.
        Store.afterRefresh = { context in
            TripLive.sync(context)
            WatchSync.update(context, snapshot: WidgetSync.update(context))
        }
        do {
            // With iCloud sync on, the same database file is mirrored to the user's private iCloud.
            let container = try CloudSync.makeContainer(schema, inMemory: inMemory)
            CloudSync.startObserving(container.mainContext)
            SettingsSync.start()
            return container
        } catch {
            fatalError("Could not open the database: \(error)")
        }
    }()
}

/// Shared navigation state, such as opening the check-off list from a notification.
@Observable
final class AppRouter {
    var selectedTab: AppTab = .home
    var showCheckOffList = false
    /// Set when the shopping trip Live Activity's "Log purchase" opens the app.
    var logTripPurchase = false
    /// Set when a widget opens a budget's page (yourbudget://budget/<id>).
    var openBudgetID: UUID?
    /// Set when the recent activity widget opens All activity.
    var openActivity = false

    init() {
        #if DEBUG
        // Screenshot testing: launch with `-debugTab calendar` etc.
        if let raw = UserDefaults.standard.string(forKey: "debugTab"), let tab = AppTab(rawValue: raw) {
            selectedTab = tab
        }
        #endif
    }
}

enum AppTab: String, Hashable {
    case home, calendar, categories
}
