#if DEBUG
import SwiftData
import SwiftUI
import WidgetKit

/// Testing only: `-debugSheet debugWidgets` draws every widget at its real size from the saved summary,
/// so they can be checked without adding them to a Home Screen.
struct WidgetGallery: View {
    @Environment(\.modelContext) private var context
    @State private var snapshot: WidgetSnapshot?

    var body: some View {
        let page = UserDefaults.standard.string(forKey: "debugWidgetPage") ?? "1"
        let entry = SnapshotEntry(date: .now, snapshot: snapshot)
        let budget = SnapshotEntry(date: .now, snapshot: snapshot, budgetID: snapshot?.budgets.first(where: \.isFull)?.id)
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if page == "1" {
                    HStack(spacing: 14) {
                        system(.systemSmall) { BudgetRingWidgetView(entry: entry, familyOverride: .systemSmall) }
                        system(.systemSmall) { LeftToSpendWidgetView(entry: budget, familyOverride: .systemSmall) }
                    }
                    system(.systemMedium) { BudgetRingWidgetView(entry: entry, familyOverride: .systemMedium) }
                    HStack(spacing: 14) {
                        system(.systemSmall) { SpentWidgetView(entry: entry) }
                        system(.systemSmall) { StreakWidgetView(entry: entry, familyOverride: .systemSmall) }
                    }
                    lock {
                        PaycheckWidgetView(entry: entry, familyOverride: .accessoryInline)
                        StreakWidgetView(entry: entry, familyOverride: .accessoryInline)
                    }
                } else if page == "3" {
                    system(.systemLarge) { RecentActivityWidgetView(entry: entry, familyOverride: .systemLarge) }
                } else {
                    HStack(spacing: 14) {
                        system(.systemSmall) { RecentActivityWidgetView(entry: entry, familyOverride: .systemSmall) }
                        lock {
                            HStack(spacing: 10) {
                                PaycheckWidgetView(entry: entry, familyOverride: .accessoryCircular).frame(width: 72, height: 72)
                                LeftToSpendWidgetView(entry: entry, familyOverride: .accessoryCircular).frame(width: 72, height: 72)
                            }
                        }
                    }
                    system(.systemMedium) { RecentActivityWidgetView(entry: entry, familyOverride: .systemMedium) }
                    lock {
                        PaycheckWidgetView(entry: entry, familyOverride: .accessoryRectangular).frame(width: 170, height: 72)
                        LeftToSpendWidgetView(entry: budget, familyOverride: .accessoryRectangular).frame(width: 170, height: 72)
                    }
                    system(.systemLarge) { RecentActivityWidgetView(entry: entry, familyOverride: .systemLarge) }
                }
            }
            .padding(16)
        }
        .background(Color.gray.opacity(0.35).ignoresSafeArea())
        .onAppear {
            WidgetSync.update(context)
            snapshot = WidgetShared.load()
        }
    }

    private func system<Content: View>(_ family: WidgetFamily, @ViewBuilder content: () -> Content) -> some View {
        let size: CGSize = switch family {
        case .systemMedium: CGSize(width: 364, height: 170)
        case .systemLarge: CGSize(width: 364, height: 382)
        default: CGSize(width: 170, height: 170)
        }
        return content()
            .padding(16)
            .frame(width: size.width, height: size.height)
            .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func lock<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) { content() }
            .foregroundStyle(.white)
            .padding(12)
            .background(Color.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}
#endif
