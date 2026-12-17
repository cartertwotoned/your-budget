import SwiftData
import SwiftUI

struct RecentlyDeletedView: View {
    @Environment(\.accent) private var accent
    @Environment(\.modelContext) private var context
    @Query(sort: \Budget.deletedAt, order: .reverse) private var budgets: [Budget]
    @Query(sort: \Entry.deletedAt, order: .reverse) private var entries: [Entry]
    @Query(sort: \RecurringItem.deletedAt, order: .reverse) private var items: [RecurringItem]
    @Query(sort: \Category.deletedAt, order: .reverse) private var categories: [Category]
    @Query(sort: \CategoryItem.deletedAt, order: .reverse) private var categoryItems: [CategoryItem]
    @Query(sort: \Person.deletedAt, order: .reverse) private var people: [Person]
    @Query(sort: \WishlistItem.deletedAt, order: .reverse) private var wishlist: [WishlistItem]
    @Query(sort: \ShoppingTrip.deletedAt, order: .reverse) private var trips: [ShoppingTrip]
    @State private var pendingDelete: (any PersistentModel)?
    @State private var safetyCopies: [(copy: SafetyCopy, summary: String)] = []
    @State private var restoringCopy: SafetyCopy?
    @State private var deletingCopy: SafetyCopy?
    @State private var sharingCopy: SafetyCopy?
    @State private var restoredCopy = false

    // Things that disappear together with a deleted parent aren't listed on their own.
    private var deletedBudgets: [Budget] { budgets.filter(\.isTrashed) }
    private var deletedEntries: [Entry] { entries.filter { $0.isTrashed && !($0.budget?.isTrashed ?? false) } }
    private var deletedItems: [RecurringItem] { items.filter { $0.isTrashed && !($0.budget?.isTrashed ?? false) } }
    private var deletedCategories: [Category] { categories.filter(\.isTrashed) }
    private var deletedCategoryItems: [CategoryItem] { categoryItems.filter { $0.isTrashed && !($0.category?.isTrashed ?? false) } }
    private var deletedPeople: [Person] { people.filter(\.isTrashed) }
    private var deletedTrips: [ShoppingTrip] { trips.filter { $0.isTrashed && !($0.budget?.isTrashed ?? false) } }
    private var deletedWishlist: [WishlistItem] { wishlist.filter { $0.isTrashed && !($0.budget?.isTrashed ?? false) } }

    private var isEmpty: Bool {
        deletedBudgets.isEmpty && deletedEntries.isEmpty && deletedItems.isEmpty
            && deletedCategories.isEmpty && deletedCategoryItems.isEmpty && deletedPeople.isEmpty && deletedWishlist.isEmpty && deletedTrips.isEmpty && safetyCopies.isEmpty
    }

    var body: some View {
        List {
            if isEmpty {
                ContentUnavailableView("Nothing here", systemImage: "trash", description: Text("Things you delete show up here for a while so you can bring them back."))
                    .listRowBackground(Color.clear)
            }
            if !safetyCopies.isEmpty {
                Section {
                    ForEach(safetyCopies, id: \.copy.id) { item in
                        safetyCopyRow(item.copy, summary: item.summary)
                    }
                } header: {
                    Text("Before an import")
                } footer: {
                    Text("Everything that was in the app right before you imported a backup. Swipe left to bring it back, share it as a backup file, or delete it.")
                }
            }
            if !deletedEntries.isEmpty {
                Section("Spending & income") {
                    ForEach(deletedEntries) { entry in
                        row(title: entry.displayTitle, detail: Money.format(entry.amount) + " · " + entry.date.shortDay, object: entry)
                    }
                }
            }
            if !deletedItems.isEmpty {
                Section("Bills & income") {
                    ForEach(deletedItems) { item in
                        row(title: item.name, detail: item.recurrence.summary, object: item)
                    }
                }
            }
            if !deletedBudgets.isEmpty {
                Section("Budgets") {
                    ForEach(deletedBudgets) { budget in
                        row(title: budget.name, detail: "Includes its spending and bills", object: budget)
                    }
                }
            }
            if !deletedCategories.isEmpty {
                Section("Categories") {
                    ForEach(deletedCategories) { category in
                        row(title: category.name, detail: "Its spending shows as \"Other\" until restored", object: category)
                    }
                }
            }
            if !deletedCategoryItems.isEmpty {
                Section("Category items") {
                    ForEach(deletedCategoryItems) { item in
                        row(title: item.name, detail: item.category?.name ?? "", object: item)
                    }
                }
            }
            if !deletedWishlist.isEmpty {
                Section("Wishlist") {
                    ForEach(deletedWishlist) { item in
                        row(title: item.name, detail: "Restoring it also takes back any money that was saved for it", object: item) {
                            Store.restoreWishlistItem(item, context: context)
                        }
                    }
                }
            }
            if !deletedTrips.isEmpty {
                Section("Shopping trips") {
                    ForEach(deletedTrips) { trip in
                        row(title: "Trip on \(trip.startedAt.shortDay)", detail: trip.activeCategory?.name ?? trip.budget?.name ?? "", object: trip)
                    }
                }
            }
            if !deletedPeople.isEmpty {
                Section("People") {
                    ForEach(deletedPeople) { person in
                        row(title: person.firstName, detail: person.phone, object: person)
                    }
                }
            }
            if !isEmpty {
                Section {
                    EmptyView()
                } footer: {
                    Text("Spending, income and bills are kept until their budget period ends, and always for at least 3 days. Budgets, categories, items, people, wishlist items, shopping trips and data from before an import are kept for 30 days. Swipe left on anything to restore it or delete it now.")
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("Recently Deleted")
        .onAppear(perform: loadSafetyCopies)
        .alert("Bring back this data?", isPresented: Binding(get: { restoringCopy != nil }, set: { if !$0 { restoringCopy = nil } })) {
            Button("Replace my data", role: .destructive) {
                if let copy = restoringCopy, let file = try? SafetyCopies.read(copy) {
                    Backup.restoreKeepingSafetyCopy(file, into: context)
                    SafetyCopies.delete(copy)
                    restoredCopy = true
                }
                restoringCopy = nil
                loadSafetyCopies()
            }
            Button("Cancel", role: .cancel) { restoringCopy = nil }
        } message: {
            Text("This replaces everything currently in the app with the data from before the import. What's here now is saved here too, so you can switch back if you need to.")
        }
        .alert("Data restored", isPresented: $restoredCopy) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Your data from before the import is back.")
        }
        .confirmationDialog("Delete this copy forever?", isPresented: Binding(get: { deletingCopy != nil }, set: { if !$0 { deletingCopy = nil } }), titleVisibility: .visible) {
            Button("Delete forever", role: .destructive) {
                if let deletingCopy { SafetyCopies.delete(deletingCopy) }
                deletingCopy = nil
                loadSafetyCopies()
            }
        } message: {
            Text("This can't be undone.")
        }
        .sheet(item: $sharingCopy) { copy in
            ShareSheet(items: [shareableURL(for: copy)])
                .presentationDetents([.medium, .large])
                .ignoresSafeArea()
        }
        .confirmationDialog("Delete forever?", isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }), titleVisibility: .visible) {
            Button("Delete forever", role: .destructive) {
                if let pendingDelete { context.delete(pendingDelete) }
                Store.save(context)
                pendingDelete = nil
            }
        } message: {
            Text("This can't be undone.")
        }
    }

    /// `onRestore` replaces the plain restore for things that need extra work (like wishlist savings).
    private func row<T: PersistentModel & SoftDeletable>(title: String, detail: String, object: T, onRestore: (() -> Void)? = nil) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body.weight(.medium))
                Text(detail).font(.footnote).foregroundStyle(Theme.secondaryText).lineLimit(1)
            }
            Spacer()
            Text(expiryText(object.purgeAfter))
                .font(.caption)
                .foregroundStyle(Theme.secondaryText)
        }
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) { pendingDelete = object } label: { Label("Delete now", systemImage: "trash") }
            Button {
                if let onRestore { onRestore() } else {
                    Store.restore(object)
                    Store.save(context)
                }
            } label: { Label("Restore", systemImage: "arrow.uturn.backward") }
            .tint(accent.color)
        }
        .contextMenu {
            Button {
                if let onRestore { onRestore() } else {
                    Store.restore(object)
                    Store.save(context)
                }
            } label: { Label("Restore", systemImage: "arrow.uturn.backward") }
            Button(role: .destructive) { pendingDelete = object } label: { Label("Delete now", systemImage: "trash") }
        }
    }

    private func safetyCopyRow(_ copy: SafetyCopy, summary: String) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Data from before importing").font(.body.weight(.medium))
                Text("\(copy.savedAt.formatted(date: .abbreviated, time: .shortened)) · \(summary)")
                    .font(.footnote).foregroundStyle(Theme.secondaryText).lineLimit(2)
            }
            Spacer()
            Text(expiryText(copy.expiresAt))
                .font(.caption)
                .foregroundStyle(Theme.secondaryText)
        }
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) { deletingCopy = copy } label: { Label("Delete now", systemImage: "trash") }
            Button { sharingCopy = copy } label: { Label("Share", systemImage: "square.and.arrow.up") }
                .tint(Palette.color(1))
            Button { restoringCopy = copy } label: { Label("Restore", systemImage: "arrow.uturn.backward") }
                .tint(accent.color)
        }
        .contextMenu {
            Button { restoringCopy = copy } label: { Label("Restore", systemImage: "arrow.uturn.backward") }
            Button { sharingCopy = copy } label: { Label("Share as a backup file", systemImage: "square.and.arrow.up") }
            Button(role: .destructive) { deletingCopy = copy } label: { Label("Delete now", systemImage: "trash") }
        }
    }

    private func loadSafetyCopies() {
        SafetyCopies.purge()
        safetyCopies = SafetyCopies.list().map { copy in
            (copy, (try? SafetyCopies.read(copy))?.summary ?? "Backup file")
        }
    }

    /// A copy with a friendly name, so the shared file reads like a normal backup.
    private func shareableURL(for copy: SafetyCopy) -> URL {
        let day = copy.savedAt.formatted(.iso8601.year().month().day())
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Your Budget Backup (before import) \(day).json")
        try? FileManager.default.removeItem(at: url)
        try? FileManager.default.copyItem(at: copy.url, to: url)
        return url
    }

    private func expiryText(_ date: Date?) -> String {
        guard let date else { return "" }
        let days = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: .now), to: Calendar.current.startOfDay(for: date)).day ?? 0
        switch days {
        case ...0: return "Deletes today"
        case 1: return "1 day left"
        default: return "\(days) days left"
        }
    }
}
