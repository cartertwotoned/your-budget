import SwiftData
import SwiftUI

/// Start a trip, see the running one, and look back at past trips.
struct ShoppingTripsView: View {
    @Environment(LedgerStore.self) private var ledgerStore
    @Environment(\.modelContext) private var context
    @Environment(\.accent) private var accent
    @Query private var budgets: [Budget]
    @Query(sort: \ShoppingTrip.startedAt, order: .reverse) private var allTrips: [ShoppingTrip]
    @State private var starting = false
    @State private var logging = false
    @State private var summary: String?

    private var trips: [ShoppingTrip] { allTrips.filter { !$0.isTrashed && !($0.budget?.isTrashed ?? true) } }

    var body: some View {
        let ledger = ledgerStore.ledger
        let active = trips.first(where: \.isActive)
        let past = trips.filter { !$0.isActive }
        List {
            if let active {
                Section {
                    ActiveTripCard(trip: active, ledger: ledger)
                        .listRowInsets(EdgeInsets(top: 16, leading: 16, bottom: 16, trailing: 16))
                    Button { logging = true } label: { Label("Log a purchase", systemImage: "plus.circle.fill") }
                    Button("End trip", role: .destructive) {
                        TripActions.end(active, context: context)
                        summary = TripActions.lastSummary
                        TripActions.lastSummary = nil
                    }
                } footer: {
                    Text(TripLive.enabled
                        ? "Your Lock Screen and Dynamic Island show what's left and update every time you log a purchase. Trips end on their own after 8 hours."
                        : "Live Activities are turned off for Your Budget, so the trip only shows here. Turn them on in the iPhone Settings app → Your Budget → Live Activities.")
                }
                ForEachPurchases(entries: ledger.tripEntries(active))
            } else {
                Section {
                    Button { starting = true } label: {
                        HStack(spacing: 14) {
                            Image(systemName: "cart.fill")
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(width: 44, height: 44)
                                .background(accent.fill, in: Circle())
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Start a shopping trip").font(.headline)
                                if let budget = ledger.budgets.first {
                                    Text("\(Money.format(ledger.snapshot(for: budget).remaining)) left to spend in \(budget.name)")
                                        .font(.subheadline)
                                        .foregroundStyle(Theme.secondaryText)
                                }
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    .foregroundStyle(.primary)
                } footer: {
                    Text("While a trip is running, your Lock Screen shows how much you have left, and every purchase you log updates it.")
                }
            }
            if !past.isEmpty {
                Section("Past trips") {
                    ForEach(past) { trip in
                        NavigationLink { TripDetailView(trip: trip) } label: {
                            PastTripRow(trip: trip, ledger: ledger)
                        }
                    }
                    .onDelete { offsets in
                        for index in offsets { Store.trashLong(past[index]) }
                        Store.save(context)
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("Shopping trips")
        .sheet(isPresented: $starting) { StartTripSheet() }
        .sheet(isPresented: $logging) {
            EntryEditor(kind: .expense, budget: active?.budget, category: active?.activeCategory)
        }
        .alert("Trip ended", isPresented: Binding(get: { summary != nil }, set: { if !$0 { summary = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(summary ?? "")
        }
    }
}

private struct ForEachPurchases: View {
    let entries: [Entry]

    var body: some View {
        Section("This trip") {
            if entries.isEmpty {
                Text("No purchases yet. Log one and it shows up here.").foregroundStyle(Theme.secondaryText)
            }
            ForEach(entries) { EntryRowLink(entry: $0) }
        }
    }
}

struct ActiveTripCard: View {
    let trip: ShoppingTrip
    let ledger: Ledger

    var body: some View {
        let left = ledger.tripLeft(trip)
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Shopping now", systemImage: "cart.fill").font(.subheadline.weight(.semibold))
                Spacer()
                TimelineView(.periodic(from: trip.startedAt, by: 30)) { _ in
                    Text(trip.startedAt, style: .relative).font(.caption.monospacedDigit()).foregroundStyle(Theme.secondaryText)
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(ledger.tripLimitedByBudget(trip)
                    ? "Left to spend in \(trip.budget?.name ?? "") (less than \(trip.activeCategory?.name ?? "the category") has)"
                    : (trip.activeCategory.map { "Left in \($0.name)" } ?? "Left to spend in \(trip.budget?.name ?? "")"))
                    .font(.subheadline).foregroundStyle(Theme.secondaryText)
                MoneyText(left)
                    .font(Theme.number(36, weight: .bold))
                    .foregroundStyle(left < 0 ? Theme.danger : .primary)
            }
            HStack {
                Text("Spent this trip").foregroundStyle(Theme.secondaryText)
                Spacer()
                MoneyText(ledger.tripSpent(trip)).font(Theme.number(16, weight: .semibold))
            }
            .font(.subheadline)
        }
    }
}

struct PastTripRow: View {
    let trip: ShoppingTrip
    let ledger: Ledger

    var body: some View {
        let count = ledger.tripEntries(trip).count
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(trip.startedAt.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))
                    .font(.body.weight(.medium))
                Text(detail(count: count)).font(.footnote).foregroundStyle(Theme.secondaryText)
            }
            Spacer()
            MoneyText(ledger.tripSpent(trip)).font(Theme.number(15, weight: .medium))
        }
    }

    private func detail(count: Int) -> String {
        var parts = ["\(count) purchase\(count == 1 ? "" : "s")"]
        if let end = trip.endedAt {
            let minutes = max(1, Int(end.timeIntervalSince(trip.startedAt) / 60))
            parts.append(minutes < 60 ? "\(minutes) min" : "\(minutes / 60) hr \(minutes % 60) min")
        }
        parts.append(trip.activeCategory?.name ?? trip.budget?.name ?? "")
        return parts.joined(separator: " · ")
    }
}

struct TripDetailView: View {
    @Environment(LedgerStore.self) private var ledgerStore
    let trip: ShoppingTrip

    var body: some View {
        let ledger = ledgerStore.ledger
        let purchases = ledger.tripEntries(trip)
        List {
            Section {
                StatRow(label: "Trip total", value: ledger.tripSpent(trip), detail: "\(purchases.count) purchase\(purchases.count == 1 ? "" : "s") in \(trip.activeCategory?.name ?? trip.budget?.name ?? "")")
            }
            Section("Purchases") {
                if purchases.isEmpty { Text("Nothing was logged during this trip.").foregroundStyle(Theme.secondaryText) }
                ForEach(purchases) { EntryRowLink(entry: $0) }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle(trip.startedAt.formatted(.dateTime.month(.abbreviated).day()))
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Pick the budget and (optionally) one category with a limit, then start.
struct StartTripSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var allBudgets: [Budget]
    @AppStorage(SettingsKey.featureCategoryBudgets) private var categoryLimitsOn = false
    @State private var budgetID: UUID?
    @State private var categoryID: UUID?

    private var budgets: [Budget] {
        allBudgets.filter { !$0.isTrashed }.sorted { ($0.sortOrder, $0.createdAt) < ($1.sortOrder, $1.createdAt) }
    }
    private var selectedBudget: Budget? { budgets.first { $0.id == budgetID } ?? budgets.first }
    private var limitedCategories: [Category] {
        guard categoryLimitsOn, let budget = selectedBudget else { return [] }
        return (budget.limits ?? []).compactMap { limit in limit.category.flatMap { $0.isTrashed ? nil : $0 } }
            .sorted { $0.sortOrder < $1.sortOrder }
    }

    var body: some View {
        NavigationStack {
            Form {
                if budgets.count > 1 {
                    Section {
                        Picker("Budget", selection: Binding(get: { selectedBudget?.id }, set: { budgetID = $0; categoryID = nil })) {
                            ForEach(budgets) { Text($0.name).tag(Optional($0.id)) }
                        }
                    }
                }
                Section {
                    Picker("Only count", selection: $categoryID) {
                        Text("Everything").tag(UUID?.none)
                        ForEach(limitedCategories) { Label($0.name, systemImage: $0.icon).tag(Optional($0.id)) }
                    }
                    .disabled(limitedCategories.isEmpty)
                } footer: {
                    if !categoryLimitsOn {
                        Text("To follow one category, like Shopping, turn on Category limits in Settings and give that category a limit.")
                    } else if limitedCategories.isEmpty {
                        Text("Give a category a limit in \(selectedBudget?.name ?? "this budget") (Set limits on its page) to follow just that category.")
                    } else {
                        Text(categoryID == nil
                            ? "Shows what's left in the whole budget, and every purchase counts."
                            : "Shows what's left of that category's limit (or of the whole budget, if that's less), and only purchases in that category count toward the trip.")
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Start shopping trip")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Start") {
                        if let budget = selectedBudget {
                            Store.startTrip(budget: budget, category: limitedCategories.first { $0.id == categoryID }, context: context)
                        }
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .disabled(selectedBudget == nil)
                }
            }
        }
        .presentationDetents([.medium])
    }
}

/// The Home tile: start a trip, or see the running one.
struct TripTile: View {
    let ledger: Ledger
    let trip: ShoppingTrip?

    var body: some View {
        FeatureTile(icon: "cart.fill", title: trip == nil ? "Shopping trip" : "Shopping now", color: Palette.color(7)) {
            if let trip {
                let left = ledger.tripLeft(trip)
                MoneyText(left, compact: true)
                    .font(Theme.number(26, weight: .bold))
                    .foregroundStyle(left < 0 ? Theme.danger : .primary)
                    .minimumScaleFactor(0.6).lineLimit(1)
                Text(ledger.tripLeftLabel(trip).lowercased()).font(.caption).foregroundStyle(Theme.secondaryText)
                HStack(spacing: 3) {
                    Text("Spent")
                    MoneyText(ledger.tripSpent(trip), compact: true)
                }
                .font(.caption.weight(.medium))
            } else {
                if let budget = ledger.budgets.first {
                    MoneyText(ledger.snapshot(for: budget).remaining, compact: true)
                        .font(Theme.number(24, weight: .bold))
                        .minimumScaleFactor(0.6).lineLimit(1)
                    Text("to spend in \(budget.name)").font(.caption).foregroundStyle(Theme.secondaryText).lineLimit(1)
                }
                Text("Tap to start a trip").font(.caption.weight(.medium)).foregroundStyle(Palette.color(7))
            }
        }
    }
}

/// Shown at the top of Home while a trip is running.
struct TripBanner: View {
    let trip: ShoppingTrip
    let ledger: Ledger
    let onEnd: () -> Void

    var body: some View {
        let left = ledger.tripLeft(trip)
        NavigationLink(value: HomeRoute.trips) {
            HStack(spacing: 10) {
                Image(systemName: "cart.fill").foregroundStyle(Palette.color(7))
                VStack(alignment: .leading, spacing: 1) {
                    Text("Shopping trip").font(.subheadline.weight(.semibold))
                    HStack(spacing: 3) {
                        MoneyText(left)
                        Text(ledger.tripLeftLabel(trip).replacingOccurrences(of: "Left", with: "left"))
                    }
                    .font(.caption)
                    .foregroundStyle(left < 0 ? Theme.danger : Theme.secondaryText)
                }
                Spacer()
                Button("End", action: onEnd)
                    .font(.subheadline.weight(.semibold))
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
            }
            .padding(12)
            .background(Palette.color(7).opacity(0.14), in: RoundedRectangle(cornerRadius: Theme.smallRadius, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}
