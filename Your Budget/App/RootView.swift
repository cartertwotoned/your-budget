import ActivityKit
import AppIntents
import SwiftData
import SwiftUI
import UserNotifications

struct RootView: View {
    @AppStorage(SettingsKey.hasOnboarded) private var hasOnboarded = false
    @AppStorage(SettingsKey.accentColor) private var accentRaw = AccentChoice.green.rawValue
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @Environment(AppRouter.self) private var router
    @Query private var categoryItems: [CategoryItem]
    @Query private var budgets: [Budget]
    #if DEBUG
    @State private var schemaResultSeen = false
    #endif

    var body: some View {
        Group {
            if hasOnboarded {
                MainTabView()
            } else {
                OnboardingView()
            }
        }
        // The accent flows through the environment, so changing it updates every screen right away.
        .environment(\.accent, AccentChoice(rawValue: accentRaw) ?? .green)
        .tint((AccentChoice(rawValue: accentRaw) ?? .green).color)
        .onChange(of: accentRaw, initial: true) { _, raw in
            applyWindowTint(AccentChoice(rawValue: raw) ?? .green)
            WidgetSync.update(context)
        }
        .onAppear {
            Store.seedCategoriesIfNeeded(context)
            NotificationDelegate.shared.onOpenReminder = {
                router.selectedTab = .home
                router.showCheckOffList = true
            }
            Store.refresh(context)
            #if DEBUG
            // Started here (not at launch) because Live Activities can only start while the app is on screen.
            DemoData.startTripIfRequested(context)
            // `-debugNotifyIn 10` sends a test reminder after that many seconds, to check what tapping it does.
            if let seconds = UserDefaults.standard.string(forKey: "debugNotifyIn").flatMap(Double.init) {
                let content = UNMutableNotificationContent()
                content.title = "Test reminder"
                content.body = "Tap to check it opens Your Budget's check-off list."
                content.sound = .default
                UNUserNotificationCenter.current().add(UNNotificationRequest(
                    identifier: "debug-test", content: content,
                    trigger: UNTimeIntervalNotificationTrigger(timeInterval: max(1, seconds), repeats: false)))
            }
            if let path = UserDefaults.standard.string(forKey: "debugTripOut") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                    let activities = Activity<ShoppingTripAttributes>.activities
                    let text = "enabled=\(TripLive.enabled) activities=\(activities.count) "
                        + activities.map { "\($0.attributes.leftLabel): \($0.content.state.leftText) spent \($0.content.state.spentText) last \($0.content.state.lastPurchase ?? "-") state=\($0.activityState)" }.joined(separator: "; ")
                    try? text.write(toFile: path, atomically: true, encoding: .utf8)
                    // Then press End the way the Live Activity's button does (or, with -debugTripExternal,
                    // end only the Live Activity, as if iOS ran the button outside the app), and record the result.
                    Task {
                        if UserDefaults.standard.string(forKey: "debugTripExternal") != nil {
                            for activity in Activity<ShoppingTripAttributes>.activities {
                                await activity.end(nil, dismissalPolicy: .immediate)
                            }
                            try? await Task.sleep(for: .seconds(1))
                            Store.refresh(context)
                        } else {
                            _ = try? await EndShoppingTripIntent().perform()
                        }
                        try? await Task.sleep(for: .seconds(2))
                        let after = Activity<ShoppingTripAttributes>.activities
                        let line = "\nafter End: trip active=\(Store.activeTrip(context) != nil) "
                            + after.map { "state=\($0.activityState) ended=\($0.content.state.ended) spent \($0.content.state.spentText)" }.joined(separator: "; ")
                        try? (text + line).write(toFile: path, atomically: true, encoding: .utf8)
                    }
                }
            }
            #endif
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                WidgetSync.redrawNextUpdate = true
                Store.refresh(context)
            }
            // Settings like the overview window or streaks don't save anything, so catch them on the way out.
            if phase == .background { WidgetSync.update(context) }
        }
        #if DEBUG
        .alert("iCloud schema", isPresented: .constant(CloudSync.schemaSetupResult != nil && !schemaResultSeen)) {
            Button("OK") { schemaResultSeen = true }
        } message: {
            Text(CloudSync.schemaSetupResult ?? "")
        }
        #endif
        .onOpenURL { url in
            guard url.scheme == "yourbudget" else { return }
            switch url.host() {
            case "log-trip":
                // From the shopping trip Live Activity.
                router.selectedTab = .home
                router.logTripPurchase = true
            case "budget":
                // From a widget: yourbudget://budget/<id>.
                router.selectedTab = .home
                router.openBudgetID = UUID(uuidString: url.lastPathComponent)
            case "activity":
                router.selectedTab = .home
                router.openActivity = true
            default:
                // yourbudget://home and anything else just opens Home.
                router.selectedTab = .home
            }
        }
        // Keeps Siri's phrases ("Log Fast food in Your Budget") in sync with category, item and budget names.
        .onChange(of: categoryItems.map(\.name) + budgets.map(\.name)) { _, _ in
            YourBudgetShortcuts.updateAppShortcutParameters()
        }
    }
}

/// System pieces (alerts, share sheets, the contact picker) take their color from the window, not SwiftUI.
@MainActor
private func applyWindowTint(_ accent: AccentChoice) {
    let color = UIColor(accent.color)
    for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
        for window in scene.windows { window.tintColor = color }
    }
}

struct MainTabView: View {
    @Environment(AppRouter.self) private var router

    var body: some View {
        @Bindable var router = router
        TabView(selection: $router.selectedTab) {
            HomeView()
                .tabItem { Label("Home", systemImage: "chart.pie.fill") }
                .tag(AppTab.home)
            CalendarTabView()
                .tabItem { Label("Calendar", systemImage: "calendar") }
                .tag(AppTab.calendar)
            CategoriesView()
                .tabItem { Label("Categories", systemImage: "square.grid.2x2.fill") }
                .tag(AppTab.categories)
        }
    }
}
