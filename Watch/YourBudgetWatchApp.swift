import SwiftUI

@main
struct YourBudgetWatchApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @State private var store = WatchStore.shared

    var body: some Scene {
        WindowGroup {
            WatchRootView()
                .environment(store)
                .tint(store.accent)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { store.becameActive() }
        }
    }
}

struct WatchRootView: View {
    @Environment(WatchStore.self) private var store
    @State private var logging = false
    @State private var page = 0

    var body: some View {
        NavigationStack {
            if store.hasBudget {
                TabView(selection: $page) {
                    HomePage { logging = true }.tag(0)
                    RecentPage().tag(1)
                }
                .tabViewStyle(.verticalPage)
            } else {
                SetupPage()
            }
        }
        .sheet(isPresented: $logging) {
            LogFlow()
        }
        #if DEBUG
        .onAppear {
            switch WatchDebug.screen {
            case "recent": page = 1
            case "keypad", "spentOn", "items", "logged": logging = true
            default: break
            }
        }
        #endif
    }
}

/// Shown until the iPhone has sent a budget.
struct SetupPage: View {
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "iphone")
                .font(.system(size: 34))
                .foregroundStyle(.tint)
            Text("Open Your Budget on your iPhone")
                .font(.headline)
                .multilineTextAlignment(.center)
            Text("Your budgets show up here once one is set up.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 4)
    }
}
