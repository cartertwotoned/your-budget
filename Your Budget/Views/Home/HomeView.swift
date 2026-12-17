import SwiftData
import SwiftUI

enum HomeSheet: String, Identifiable {
    case addExpense, addIncome, addBill, addExpectedIncome, addOwed, addWish, addTransfer, newBudget, checkOff, settings, moreFeatures, startTrip, tripPurchase
    #if DEBUG
    case debugHelp, debugGuide, debugEstimate, debugDeleted, debugOwed, debugAccent, debugWishlist, debugWishItem, debugTrips, debugStreaks, debugStreakSettings, debugYear, debugExport, debugWidgets
    #endif

    var id: Self { self }
}

struct HomeView: View {
    @Environment(LedgerStore.self) private var ledgerStore
    @Environment(\.accent) private var accent
    @Environment(\.modelContext) private var context
    @Environment(AppRouter.self) private var router
    @Query private var budgets: [Budget]
    @Query private var wishlist: [WishlistItem]
    @Query private var trips: [ShoppingTrip]

    @AppStorage(SettingsKey.featureMultipleBudgets) private var multipleBudgets = false
    @AppStorage(SettingsKey.featureBills) private var billsOn = false
    @AppStorage(SettingsKey.featureOwed) private var owedOn = false
    @AppStorage(SettingsKey.featureWishlist) private var wishlistOn = false
    @AppStorage(SettingsKey.featureTrips) private var tripsOn = false
    @AppStorage(SettingsKey.featureStreaks) private var streaksOn = false
    @Environment(\.scenePhase) private var scenePhase
    @State private var tripSummary: String?
    @AppStorage(SettingsKey.overviewWindow) private var windowRaw = OverviewWindow.month.rawValue

    @State private var sheet: HomeSheet?
    @State private var path = NavigationPath()

    private var ledger: Ledger { ledgerStore.ledger }
    private var showsOverview: Bool { multipleBudgets || ledger.budgets.count > 1 }
    private var activeTrip: ShoppingTrip? { trips.first { $0.isActive && !$0.isTrashed && !($0.budget?.isTrashed ?? true) } }

    var body: some View {
        NavigationStack(path: $path) {
            GeometryReader { geo in
            ScrollView {
                VStack(spacing: 28) {
                    header
                    let ledger = ledger
                    if let trip = activeTrip {
                        TripBanner(trip: trip, ledger: ledger) {
                            TripActions.end(trip, context: context)
                            tripSummary = TripActions.lastSummary
                            TripActions.lastSummary = nil
                        }
                        .padding(.top, -12)
                    }
                    if showsOverview {
                        OverviewCard(ledger: ledger, windowRaw: $windowRaw, minHeight: geo.size.height - 100, onCheckOff: { sheet = .checkOff })
                        if let year = ledger.yearReviewOffer() { YearReviewCard(year: year) }
                        tileGrid(ledger)
                    } else if let budget = ledger.budgets.first {
                        SingleBudgetCard(ledger: ledger, budget: budget, minHeight: geo.size.height - 100, onCheckOff: { sheet = .checkOff })
                        if let year = ledger.yearReviewOffer() { YearReviewCard(year: year) }
                        tileGrid(ledger)
                    } else {
                        emptyState
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            }
            .debugScrollAnchor()
            .background(Theme.background.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Budget.self) { BudgetDetailView(budget: $0) }
            .navigationDestination(for: ActivityRoute.self) { _ in AllActivityView() }
            .navigationDestination(for: HomeRoute.self) { route in
                switch route {
                case .wishlist: WishlistView()
                case .owed: MoneyOwedView()
                case .bills: UpcomingBillsView()
                case .trips: ShoppingTripsView()
                case .streaks: StreakView()
                }
            }
        }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .addExpense: EntryEditor(kind: .expense)
            case .addIncome: EntryEditor(kind: .income)
            case .addBill: RecurringEditor(kind: .expense)
            case .addExpectedIncome: RecurringEditor(kind: .income)
            case .addOwed: MoneyOwedEditor()
            case .addWish: WishlistEditor(item: nil)
            case .addTransfer: TransferEditor()
            case .newBudget: BudgetEditor(budget: nil)
            case .checkOff: CheckOffListView()
            case .settings: SettingsView()
            case .moreFeatures: SettingsView(scrollTo: "features")
            case .startTrip: StartTripSheet()
            case .tripPurchase: EntryEditor(kind: .expense, budget: activeTrip?.budget, category: activeTrip?.activeCategory)
            #if DEBUG
            case .debugHelp: NavigationStack { HelpView() }
            case .debugGuide: NavigationStack { HelpTopicView(topic: HelpTopic.guides[0], color: Palette.color(1)) }
            case .debugDeleted: NavigationStack { RecentlyDeletedView() }
            case .debugOwed: NavigationStack { MoneyOwedView() }
            case .debugAccent: NavigationStack { AccentColorPicker() }
            case .debugWishlist: NavigationStack { WishlistView() }
            case .debugTrips: NavigationStack { ShoppingTripsView() }
            case .debugStreaks: NavigationStack { StreakView() }
            case .debugStreakSettings: NavigationStack { StreakSettingsView() }
            case .debugYear: NavigationStack { YearRecapView(year: Calendar.current.component(.year, from: .now)) }
            case .debugExport: SpreadsheetExportView()
            case .debugWidgets: WidgetGallery()
            case .debugWishItem:
                if let item = ledger.openWishlist.first { NavigationStack { WishlistItemView(item: item) } }
            case .debugEstimate:
                if let occurrence = ledger.checkOffList().first(where: { $0.item.isVariable && $0.date > .now }) {
                    CheckOffSheet(occurrence: occurrence)
                }
            #endif
            }
        }
        #if DEBUG
        .onAppear {
            let defaults = UserDefaults.standard
            if let raw = defaults.string(forKey: "debugSheet"), let debugSheet = HomeSheet(rawValue: raw) { sheet = debugSheet }
            if let index = defaults.object(forKey: "debugBudget") as? Int ?? Int(defaults.string(forKey: "debugBudget") ?? ""),
               ledger.budgets.indices.contains(index) {
                path.append(ledger.budgets[index])
            }
            if defaults.string(forKey: "debugActivity") != nil { path.append(ActivityRoute()) }
        }
        #endif
        .onChange(of: router.openBudgetID, initial: true) { _, id in
            guard let id else { return }
            router.openBudgetID = nil
            sheet = nil
            if let budget = ledger.budgets.first(where: { $0.id == id }) {
                path = NavigationPath()
                path.append(budget)
            }
        }
        .onChange(of: router.openActivity, initial: true) { _, show in
            guard show else { return }
            router.openActivity = false
            sheet = nil
            path = NavigationPath()
            path.append(ActivityRoute())
        }
        .onChange(of: router.logTripPurchase) { _, show in
            if show {
                sheet = activeTrip == nil ? .addExpense : .tripPurchase
                router.logTripPurchase = false
            }
        }
        .onChange(of: scenePhase) { _, phase in
            // A trip ended from the Live Activity while the app was closed: show its summary now.
            if phase == .active, let summary = TripActions.lastSummary {
                tripSummary = summary
                TripActions.lastSummary = nil
            }
        }
        .alert("Trip ended", isPresented: Binding(get: { tripSummary != nil }, set: { if !$0 { tripSummary = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(tripSummary ?? "")
        }
        .onChange(of: router.showCheckOffList) { _, show in
            if show {
                sheet = .checkOff
                router.showCheckOffList = false
            }
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            AppLogo(size: 34)
            Text("Your Budget")
                .font(Theme.display(26))
            Spacer()
            Button { sheet = .settings } label: {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(accent.color)
                    .frame(width: 40, height: 40)
                    .background(Theme.card, in: Circle())
                    .overlay(Circle().strokeBorder(Theme.hairline, lineWidth: 0.5))
            }
            .accessibilityLabel("Settings")
            Menu {
                Button { sheet = .addExpense } label: { Label("Log spending", systemImage: "minus.circle") }
                Button { sheet = .addIncome } label: { Label("Log income", systemImage: "plus.circle") }
                if billsOn || ledger.budgets.contains(where: \.isFull) {
                    Divider()
                    if billsOn {
                        Button { sheet = .addBill } label: { Label("Add a bill or subscription", systemImage: "repeat") }
                    }
                    // Full budgets need paychecks, so this is always offered when there's a Full budget.
                    Button { sheet = .addExpectedIncome } label: { Label("Add expected income", systemImage: "calendar.badge.plus") }
                }
                if owedOn {
                    Button { sheet = .addOwed } label: { Label("Add money owed", systemImage: "arrow.left.arrow.right") }
                }
                if wishlistOn {
                    Button { sheet = .addWish } label: { Label("Add to wishlist", systemImage: "gift") }
                }
                if tripsOn && activeTrip == nil {
                    Button { sheet = .startTrip } label: { Label("Start shopping trip", systemImage: "cart") }
                }
                if ledger.budgets.count > 1 && ledger.budgets.contains(where: \.isFull) {
                    Button { sheet = .addTransfer } label: { Label("Move money between budgets", systemImage: "arrow.triangle.swap") }
                }
                if multipleBudgets {
                    Divider()
                    Button { sheet = .newBudget } label: { Label("New budget", systemImage: "square.grid.2x2") }
                }
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(accent.fill, in: Circle())
            }
            .accessibilityLabel("Add")
        }
        .padding(.top, 8)
    }

    /// Small tiles under the big card: other budgets (with Multiple budgets on), then one tile for each
    /// feature that's turned on. An odd spot is filled with "New budget" or "Turn on more features".
    private func tiles(_ ledger: Ledger) -> [HomeTile] {
        var result: [HomeTile] = showsOverview ? ledger.budgets.map(HomeTile.budget) : []
        if wishlistOn { result.append(.wishlist) }
        if owedOn { result.append(.owed) }
        if let next = ledger.nextPaycheck() { result.append(.paycheck(next)) }
        if billsOn { result.append(.bills) }
        if tripsOn { result.append(.trip) }
        if streaksOn { result.append(.streak) }
        if result.count % 2 == 1 { result.append(showsOverview ? .newBudget : .moreFeatures) }
        return result
    }

    @ViewBuilder
    private func tileGrid(_ ledger: Ledger) -> some View {
        let tiles = tiles(ledger)
        if !tiles.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                SectionTitle(title: tiles.contains(where: \.isFeature) || !showsOverview ? "At a glance" : "Budgets")
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)], spacing: 14) {
                    ForEach(tiles) { tile in
                        tileView(tile, ledger: ledger)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func tileView(_ tile: HomeTile, ledger: Ledger) -> some View {
        switch tile {
        case .budget(let budget):
            NavigationLink(value: budget) { BudgetTile(snapshot: ledger.snapshot(for: budget)) }
                .buttonStyle(.plain)
        case .wishlist:
            NavigationLink(value: HomeRoute.wishlist) { WishlistTile(ledger: ledger) }
                .buttonStyle(.plain)
        case .owed:
            NavigationLink(value: HomeRoute.owed) { MoneyOwedTile(ledger: ledger) }
                .buttonStyle(.plain)
        case .paycheck(let next):
            Group {
                if let budget = next.item.budget {
                    NavigationLink(value: budget) { PaycheckTile(occurrence: next, ledger: ledger) }
                } else {
                    PaycheckTile(occurrence: next, ledger: ledger)
                }
            }
            .buttonStyle(.plain)
        case .bills:
            NavigationLink(value: HomeRoute.bills) { BillsTile(ledger: ledger) }
                .buttonStyle(.plain)
        case .streak:
            NavigationLink(value: HomeRoute.streaks) { StreakTile(ledger: ledger) }
                .buttonStyle(.plain)
        case .trip:
            NavigationLink(value: HomeRoute.trips) { TripTile(ledger: ledger, trip: activeTrip) }
                .buttonStyle(.plain)
        case .newBudget:
            DashedTile(icon: "plus", title: "New budget") { sheet = .newBudget }
        case .moreFeatures:
            DashedTile(icon: "sparkles", title: "Turn on more features") { sheet = .moreFeatures }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            Text("No budgets yet").font(Theme.display(24))
            Text("Create a budget to start tracking your spending.")
                .foregroundStyle(Theme.secondaryText)
            Button("Create a budget") { sheet = .newBudget }
                .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity)
        .card()
    }
}

struct ActivityRoute: Hashable {}

enum HomeRoute: Hashable { case wishlist, owed, bills, trips, streaks }

enum HomeTile: Identifiable {
    case budget(Budget), wishlist, owed, paycheck(Occurrence), bills, trip, streak, newBudget, moreFeatures

    var id: String {
        switch self {
        case .budget(let budget): "budget-\(budget.id.uuidString)"
        case .wishlist: "wishlist"
        case .owed: "owed"
        case .paycheck: "paycheck"
        case .bills: "bills"
        case .trip: "trip"
        case .streak: "streak"
        case .newBudget: "newBudget"
        case .moreFeatures: "moreFeatures"
        }
    }

    var isFeature: Bool {
        switch self {
        case .wishlist, .owed, .paycheck, .bills, .trip, .streak: true
        default: false
        }
    }
}

// MARK: - Overview card (all budgets)

struct OverviewCard: View {
    let ledger: Ledger
    @Binding var windowRaw: String
    /// The card fills at least the visible screen.
    var minHeight: CGFloat = 0
    let onCheckOff: () -> Void

    private var window: OverviewWindow { OverviewWindow(rawValue: windowRaw) ?? .month }

    var body: some View {
        let snapshot = ledger.overview(window.interval())
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Overview").font(Theme.display(22))
                    Text(snapshot.window.label).font(.subheadline).foregroundStyle(Theme.secondaryText)
                }
                Spacer()
                Menu {
                    Picker("Show", selection: $windowRaw) {
                        ForEach(OverviewWindow.allCases) { Text($0.label).tag($0.rawValue) }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(window.label)
                        Image(systemName: "chevron.up.chevron.down").font(.caption2)
                    }
                    .font(.subheadline.weight(.medium))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(Theme.cardRaised, in: Capsule())
                }
                .foregroundStyle(.primary)
            }

            RingView(
                outer: snapshot.budgets.ringSegments,
                inner: snapshot.categories.ringSegments,
                total: snapshot.totalBudget,
                lineWidth: 18
            ) {
                RingCenter(remaining: snapshot.remaining, total: snapshot.totalBudget, isOver: snapshot.isOver, large: true)
            }
            .id(windowRaw)
            .frame(maxWidth: 270)
            .frame(maxWidth: .infinity)

            Text("Outer ring: budgets · Inner ring: categories")
                .font(.caption)
                .foregroundStyle(Theme.secondaryText)
                .frame(maxWidth: .infinity)

            PaceLine(pace: DailyPace.make(remaining: snapshot.remaining, upcoming: snapshot.upcoming, period: snapshot.window, now: ledger.now))

            CheckOffPill(count: ledger.dueCheckOffCount(), action: onCheckOff)

            StatsGrid(
                spent: snapshot.spent,
                estimated: snapshot.estimated,
                showEstimate: ledger.items.contains(where: \.isExpense),
                income: snapshot.incomeTotal,
                expectedIncome: snapshot.expectedIncome,
                afterExpected: snapshot.afterExpected,
                spendableExpectedIncome: snapshot.spendableExpectedIncome
            )

            RecentActivity(entries: Array(ledger.entries(in: snapshot.window).prefix(5)), showBudget: true)
            Spacer(minLength: 0)
        }
        .frame(minHeight: max(0, minHeight - 40), alignment: .top)
        .card()
    }
}

// MARK: - Single budget card (when only one budget is used)

struct SingleBudgetCard: View {
    @Environment(\.accent) private var accent
    let ledger: Ledger
    let budget: Budget
    var minHeight: CGFloat = 0
    let onCheckOff: () -> Void

    var body: some View {
        let snapshot = ledger.snapshot(for: budget)
        VStack(alignment: .leading, spacing: 20) {
            NavigationLink(value: budget) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(budget.name).font(Theme.display(22))
                        Text("\(snapshot.period.label) · \(snapshot.period.resetText())")
                            .font(.subheadline).foregroundStyle(Theme.secondaryText)
                    }
                    Spacer()
                    HStack(spacing: 4) {
                        Text("Details")
                        Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                    }
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(accent.color)
                }
            }
            .buttonStyle(.plain)

            RingView(outer: snapshot.categories.ringSegments, total: snapshot.available, lineWidth: 20) {
                RingCenter(remaining: snapshot.remaining, total: snapshot.available, isOver: snapshot.isOver, large: true)
            }
            .frame(maxWidth: 270)
            .frame(maxWidth: .infinity)

            PaceLine(pace: DailyPace.make(remaining: snapshot.remaining, upcoming: snapshot.upcoming, period: snapshot.period, now: ledger.now))

            CheckOffPill(count: ledger.dueCheckOffCount(), action: onCheckOff)

            StatsGrid(
                spent: snapshot.spent,
                estimated: snapshot.estimated,
                showEstimate: ledger.items(for: budget).contains(where: \.isExpense),
                income: snapshot.incomeTotal,
                expectedIncome: snapshot.expectedIncome,
                carry: snapshot.carry,
                transfers: snapshot.transfersNet,
                afterExpected: snapshot.afterExpected,
                spendableExpectedIncome: snapshot.spendableExpectedIncome
            )

            RecentActivity(entries: Array(ledger.entries(for: budget, in: snapshot.period).prefix(5)), showBudget: false)
            Spacer(minLength: 0)
        }
        .frame(minHeight: max(0, minHeight - 40), alignment: .top)
        .card()
    }
}

// MARK: - Pieces

struct RingCenter: View {
    let remaining: Double
    let total: Double
    let isOver: Bool
    var large = false
    /// Replaces "Left to spend", e.g. "Projected".
    var label: String? = nil

    var body: some View {
        VStack(spacing: large ? 4 : 2) {
            Text(isOver ? "Over budget" : (label ?? "Left to spend"))
                .font(large ? .subheadline : .caption2)
                .foregroundStyle(isOver ? Theme.danger : Theme.secondaryText)
            MoneyText(abs(remaining), compact: !large)
                .font(Theme.number(large ? 34 : 18, weight: .bold))
                .foregroundStyle(isOver ? Theme.danger : .primary)
                .minimumScaleFactor(0.5)
                .lineLimit(1)
            HStack(spacing: 3) {
                Text("of")
                MoneyText(total, compact: true)
            }
            .font(large ? .subheadline : .caption2)
            .foregroundStyle(Theme.secondaryText)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
        }
        .multilineTextAlignment(.center)
    }
}

struct StatsGrid: View {
    let spent: Double
    let estimated: Double
    let showEstimate: Bool
    let income: Double
    let expectedIncome: Double
    var carry: Double = 0
    /// Money moved in from other budgets minus money moved out.
    var transfers: Double = 0
    /// What would be left once this period's upcoming bills are paid (and any expected income arrives). Shown for the
    /// period happening now; nil hides it.
    var afterExpected: Double? = nil
    /// The part of expected income that's included in `afterExpected` (none in a Basic budget, whose limit income
    /// doesn't change).
    var spendableExpectedIncome: Double = 0

    var body: some View {
        VStack(spacing: 0) {
            StatRow(label: "Spent", value: spent, detail: nil)
            if showEstimate {
                Divider().padding(.leading, 4)
                StatRow(label: "Estimated", value: estimated, detail: "Spent so far plus bills still to come", muted: true)
            }
            if income > 0.004 {
                Divider().padding(.leading, 4)
                StatRow(label: "Income", value: income, detail: nil, color: Theme.income)
            }
            if expectedIncome > 0.004 {
                Divider().padding(.leading, 4)
                StatRow(label: "Expected income", value: expectedIncome, detail: "Scheduled or estimated, not received yet", muted: true, signed: true)
            }
            if abs(carry) > 0.004 {
                Divider().padding(.leading, 4)
                StatRow(label: "Rolled over", value: carry, detail: carry > 0 ? "Left over from last time" : "Overspent last time", signed: true)
            }
            if abs(transfers) > 0.004 {
                Divider().padding(.leading, 4)
                StatRow(label: transfers > 0 ? "Moved in" : "Moved out", value: transfers,
                        detail: transfers > 0 ? "From your other budgets" : "To your other budgets", signed: true)
            }
            if let afterExpected {
                Divider().padding(.leading, 4)
                StatRow(label: spendableExpectedIncome > 0.004 ? "After expected income" : "After upcoming bills", value: afterExpected,
                        detail: afterDetail, color: afterExpected < 0 ? Theme.danger : .primary)
            }
        }
        .padding(.horizontal, 14)
        .background(Theme.cardRaised, in: RoundedRectangle(cornerRadius: Theme.smallRadius, style: .continuous))
    }
}

extension StatsGrid {
    private var afterDetail: String {
        let billsComing = estimated - spent > 0.004
        if spendableExpectedIncome > 0.004 { return billsComing ? "Once it arrives and upcoming bills are paid" : "Once it arrives" }
        return billsComing ? "Once this period's upcoming bills are paid" : "Nothing else is due this period"
    }
}

struct StatRow: View {
    let label: String
    let value: Double
    let detail: String?
    var muted = false
    var color: Color = .primary
    var signed = false

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(label).font(.subheadline.weight(.medium))
                if let detail {
                    Text(detail).font(.caption).foregroundStyle(Theme.secondaryText)
                }
            }
            Spacer()
            MoneyText(value, signed: signed)
                .font(Theme.number(17, weight: .semibold))
                .foregroundStyle(muted ? Theme.secondaryText : color)
        }
        .padding(.vertical, 11)
        .accessibilityElement(children: .combine)
    }
}

/// "About $42 a day for the next 12 days", under a ring. Nothing is shown for periods that aren't happening now.
struct PaceLine: View {
    let pace: DailyPace?

    var body: some View {
        if let pace {
            Label(pace.text, systemImage: "calendar.day.timeline.left")
                .font(.subheadline)
                .foregroundStyle(pace.hasMoney ? .primary : Theme.danger)
                .frame(maxWidth: .infinity)
                .multilineTextAlignment(.center)
        }
    }
}

struct CheckOffPill: View {
    let count: Int
    let action: () -> Void

    var body: some View {
        if count > 0 {
            Button(action: action) {
                HStack(spacing: 10) {
                    Image(systemName: "checklist")
                    Text(count == 1 ? "1 thing to check off" : "\(count) things to check off")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                }
                .padding(14)
                .foregroundStyle(Theme.warning)
                .background(Theme.warning.opacity(0.14), in: RoundedRectangle(cornerRadius: Theme.smallRadius, style: .continuous))
            }
            .buttonStyle(.plain)
        }
    }
}

struct RecentActivity: View {
    @Environment(\.accent) private var accent
    let entries: [Entry]
    let showBudget: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Recent activity").font(.headline)
                Spacer()
                NavigationLink(value: ActivityRoute()) {
                    Text("See all").font(.subheadline.weight(.medium))
                }
                .foregroundStyle(accent.color)
            }
            if entries.isEmpty {
                Text("Nothing logged yet. Tap + to add your first purchase.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
                    .padding(.vertical, 8)
            } else {
                ForEach(entries) { entry in
                    EntryRowLink(entry: entry, showBudget: showBudget)
                }
            }
        }
    }
}

/// An entry row that opens the editor when tapped.
struct EntryRowLink: View {
    let entry: Entry
    var showBudget = false
    /// The budget being looked at, so transfers show whether money came in or went out.
    var budget: Budget? = nil
    @Environment(\.modelContext) private var context
    @State private var editing = false
    @State private var relogging = false

    var body: some View {
        Button { editing = true } label: {
            EntryRow(entry: entry, showBudget: showBudget, budget: budget)
        }
        .buttonStyle(.plain)
        .contextMenu {
            if entry.canRelog {
                Button { relogging = true } label: { Label("Log again", systemImage: "arrow.counterclockwise") }
            }
            Button(role: .destructive) {
                Store.trash(entry)
                Store.save(context)
            } label: {
                Label("Delete", systemImage: "trash")
            }
        }
        .sheet(isPresented: $relogging) { EntryEditor(relogging: entry) }
        .sheet(isPresented: $editing) {
            if entry.isWishlistSavings {
                SavingsEntrySheet(entry: entry)
            } else if entry.isTransfer {
                TransferEditor(entry: entry)
            } else {
                EntryEditor(entry: entry)
            }
        }
    }
}

// MARK: - Budget tile

struct BudgetTile: View {
    let snapshot: BudgetSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                Circle().fill(snapshot.budget.color).frame(width: 8, height: 8)
                Text(snapshot.budget.name)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
            }
            RingView(outer: snapshot.categories.ringSegments, total: snapshot.available, lineWidth: 10) {
                RingCenter(remaining: snapshot.remaining, total: snapshot.available, isOver: snapshot.isOver)
            }
            .frame(maxWidth: .infinity)
            Text(snapshot.period.resetText())
                .font(.caption)
                .foregroundStyle(Theme.secondaryText)
        }
        .card(padding: 14)
        .accessibilityElement(children: .combine)
    }
}
