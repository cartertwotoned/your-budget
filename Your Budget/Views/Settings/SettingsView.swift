import SwiftData
import SwiftUI

struct SettingsView: View {
    /// Opens Settings scrolled to a section, like "features".
    var scrollTo: String? = nil
    @Environment(\.accent) private var accent
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var budgets: [Budget]
    @Query private var items: [RecurringItem]
    @Query private var estimates: [OccurrenceEstimate]

    @AppStorage(SettingsKey.featureMultipleBudgets) private var multipleBudgets = false
    @AppStorage(SettingsKey.featureBills) private var billsOn = false
    @AppStorage(SettingsKey.featureCategoryBudgets) private var categoryBudgetsOn = false
    @AppStorage(SettingsKey.featurePeople) private var peopleOn = false
    @AppStorage(SettingsKey.featureTax) private var taxOn = false
    @AppStorage(SettingsKey.featureOwed) private var owedOn = false
    @AppStorage(SettingsKey.featureWishlist) private var wishlistOn = false
    @AppStorage(SettingsKey.featureTrips) private var tripsOn = false
    @AppStorage(SettingsKey.featureStreaks) private var streaksOn = false
    @AppStorage(SettingsKey.featureSpendingAlerts) private var alertsOn = false
    @AppStorage(SettingsKey.spendingAlertPercent) private var alertPercent = SpendingAlerts.defaultPercent
    @AppStorage(SettingsKey.accentColor) private var accentRaw = AccentChoice.green.rawValue
    @AppStorage(SettingsKey.taxRate) private var taxRate = 0.0
    @AppStorage(SettingsKey.notificationsOn) private var notificationsOn = true
    @AppStorage(SettingsKey.reminderMinutes) private var reminderMinutes = Notifications.defaultReminderMinutes
    @AppStorage(SettingsKey.currencySymbol) private var currencySymbol = CurrencyOption.regionDefault.symbol
    @AppStorage(SettingsKey.currencyName) private var currencyName = CurrencyOption.regionDefault.name
    @AppStorage(SettingsKey.hasOnboarded) private var hasOnboarded = true

    @State private var showMultipleWarning = false
    @State private var editingTaxRate = false
    @State private var importingBackup = false
    @State private var confirmErase = false
    @AppStorage(SettingsKey.iCloudSync) private var iCloudSync = true
    @State private var iCloudState: CloudSync.AccountState?
    @State private var showReopenNote = false
    @ScaledMetric(relativeTo: .caption) private var studioLogoWidth: CGFloat = 30

    private var activeBudgetCount: Int { budgets.filter { !$0.isTrashed }.count }

    /// A warning when sync is on but iCloud can't be used, or the database couldn't start syncing.
    private var iCloudStatusText: String? {
        guard iCloudSync else { return nil }
        switch iCloudState {
        case .noAccount: return "Sign in to iCloud in the iPhone Settings app to keep your data safe in iCloud."
        case .unavailable(let reason): return reason
        default:
            if CloudSync.isOn && !CloudSync.activeThisLaunch && CloudSync.startProblem != nil {
                return "iCloud sync couldn't start, so your data is only on this iPhone for now. Try closing and reopening the app."
            }
            return nil
        }
    }

    /// "50%, 80% and 100%"
    private var alertLines: String {
        let lines = SpendingAlerts.thresholds(chosen: alertPercent).map { "\($0)%" }
        return lines.dropLast().joined(separator: ", ") + " and " + (lines.last ?? "")
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
            List {
                Section {
                    NavigationLink { HelpView() } label: {
                        SettingsRow(icon: "questionmark.circle.fill", color: accent.fill, title: "Help & how it works")
                    }
                } footer: {
                    Text("Step-by-step guides and plain-English explanations of everything in the app.")
                }

                Section("Your setup") {
                    NavigationLink { BudgetsListView() } label: {
                        SettingsRow(icon: "chart.pie.fill", color: Palette.color(0), title: "Budgets", detail: "\(activeBudgetCount)")
                    }
                    NavigationLink { YearListView() } label: {
                        SettingsRow(icon: "sparkles", color: Palette.color(4), title: "Year in review")
                    }
                    if billsOn || items.contains(where: { !$0.isTrashed && !$0.isOneTime }) {
                        NavigationLink { BillsListView() } label: {
                            SettingsRow(icon: "repeat", color: Palette.color(2), title: billsOn ? "Bills & income" : "Income")
                        }
                    }
                    if streaksOn {
                        NavigationLink { StreakView() } label: {
                            SettingsRow(icon: "flame.fill", color: .orange, title: "No-spend streaks")
                        }
                    }
                    if tripsOn {
                        NavigationLink { ShoppingTripsView() } label: {
                            SettingsRow(icon: "cart.fill", color: Palette.color(7), title: "Shopping trips")
                        }
                    }
                    if wishlistOn {
                        NavigationLink { WishlistView() } label: {
                            SettingsRow(icon: "gift.fill", color: Theme.savings, title: "Wishlist")
                        }
                    }
                    if owedOn {
                        NavigationLink { MoneyOwedView() } label: {
                            SettingsRow(icon: "arrow.left.arrow.right", color: Palette.color(9), title: "Money owed")
                        }
                    }
                    if peopleOn {
                        NavigationLink { PeopleListView() } label: {
                            SettingsRow(icon: "person.2.fill", color: Palette.color(1), title: "People")
                        }
                        NavigationLink { MessageTemplateEditor() } label: {
                            SettingsRow(icon: "message.fill", color: Palette.color(5), title: "Text message")
                        }
                    }
                }

                Section {
                    ExplainedToggle(
                        title: "Multiple budgets",
                        explanation: "Keep separate budgets, like Personal and Business. Home shows all of them added together, with each budget underneath.",
                        isOn: Binding(get: { multipleBudgets }, set: { newValue in
                            if !newValue && activeBudgetCount > 1 {
                                showMultipleWarning = true
                            } else {
                                multipleBudgets = newValue
                            }
                        })
                    )
                    ExplainedToggle(
                        title: "Bills & repeating income",
                        explanation: "Add things that repeat, like subscriptions, bills and paychecks. They can count on their own or remind you to check them off, and they show up in your estimate.",
                        isOn: $billsOn
                    )
                    ExplainedToggle(
                        title: "Category limits",
                        explanation: "Give categories their own limit inside a budget, like $400 for Food, so you can see exactly where you're overspending.",
                        isOn: $categoryBudgetsOn
                    )
                    ExplainedToggle(
                        title: "Spending alerts",
                        explanation: "Get a notification when you've spent \(alertLines) of a budget\(categoryBudgetsOn ? ", or of a category limit" : ""). Each one comes once per budget period, right when a purchase crosses it.\(notificationsOn ? "" : " Turn on Reminders below so they can arrive.")",
                        isOn: Binding(get: { alertsOn }, set: { newValue in
                            if newValue {
                                // Lines already passed this period aren't news, so they're not sent now.
                                SpendingAlerts.markCurrentAsSent(Store.ledger(context))
                            }
                            alertsOn = newValue
                        })
                    )
                    if alertsOn {
                        Stepper(value: $alertPercent, in: 55...95, step: 5) {
                            HStack {
                                Text("Warn me at")
                                Spacer()
                                Text("\(alertPercent)%").foregroundStyle(Theme.secondaryText).monospacedDigit()
                            }
                        }
                    }
                    ExplainedToggle(
                        title: "People",
                        explanation: "Save people who pay you, like a roommate. Get reminded when they owe you and send them a reminder text in one tap.",
                        isOn: $peopleOn
                    )
                    ExplainedToggle(
                        title: "Wishlist",
                        explanation: "Keep a list of things you want, see how each would affect your budget, and save up for them a little at a time.",
                        isOn: $wishlistOn
                    )
                    ExplainedToggle(
                        title: "No-spend streaks",
                        explanation: "Build a streak by going days in a row without unnecessary purchases. You'll get a little encouragement each day it keeps going. Choose essentials, like gas or groceries, that don't count.",
                        isOn: Binding(get: { streaksOn }, set: { streaksOn = $0; Store.refresh(context) })
                    )
                    ExplainedToggle(
                        title: "Shopping trips",
                        explanation: "Start a trip before you shop, and your Lock Screen shows how much you have left, updating with every purchase you log. Optionally follow just one category, like Shopping.",
                        isOn: $tripsOn
                    )
                    ExplainedToggle(
                        title: "Money owed",
                        explanation: "Keep track of one-time money someone owes you, or that you owe someone, like splitting concert tickets. It stays on your list until it's paid.",
                        isOn: $owedOn
                    )
                    ExplainedToggle(
                        title: "Sales tax",
                        explanation: "Type prices before tax and let the app add it for you. Turn on \"Add sales tax\" when logging a purchase or setting up a bill.",
                        isOn: Binding(get: { taxOn && taxRate > 0 }, set: { newValue in
                            if newValue {
                                // A rate is required, so ask for it before turning the feature on.
                                editingTaxRate = true
                            } else {
                                taxOn = false
                            }
                        })
                    )
                    if taxOn && taxRate > 0 {
                        Button { editingTaxRate = true } label: {
                            HStack {
                                Text("Tax rate").foregroundStyle(.primary)
                                Spacer()
                                Text(Tax.rateText(taxRate)).foregroundStyle(Theme.secondaryText)
                                Image(systemName: "chevron.right").font(.caption).foregroundStyle(Theme.secondaryText)
                            }
                        }
                    }
                } header: {
                    Text("Features").id("features")
                } footer: {
                    Text("Turn on extra tools whenever you're ready. Turning one off just hides it. Nothing you've added is deleted.")
                }

                Section {
                    NavigationLink { CurrencyPicker() } label: {
                        SettingsRow(icon: "dollarsign.circle.fill", color: Palette.color(4), title: "Currency symbol", detail: "\(currencyName) (\(currencySymbol))")
                    }
                    NavigationLink { AccentColorPicker() } label: {
                        SettingsRow(icon: "paintpalette.fill", color: accent.fill, title: "Accent color", detail: accent.name)
                    }
                    ExplainedToggle(
                        title: "Reminders",
                        explanation: "Notifications for bills to check off, paydays, money people owe you, no-spend streaks, and the day before a budget period ends.",
                        isOn: Binding(get: { notificationsOn }, set: { newValue in
                            notificationsOn = newValue
                            if newValue {
                                Task {
                                    notificationsOn = await Notifications.requestPermission()
                                    Store.refresh(context)
                                }
                            } else {
                                Notifications.cancelAll()
                            }
                        })
                    )
                    if notificationsOn {
                        DatePicker("Notification time", selection: Binding(
                            get: { Notifications.date(fromMinutes: reminderMinutes) },
                            set: { newValue in
                                reminderMinutes = Notifications.minutes(from: newValue)
                                Store.refresh(context)
                            }
                        ), displayedComponents: .hourAndMinute)
                    }
                } header: {
                    Text("Preferences")
                } footer: {
                    if notificationsOn {
                        Text("Notification time is when the app's notifications arrive: bills and money owed on their due date, paydays, and no-spend streak encouragement. The only exception is the reminder before a budget period ends, which comes at 6 PM the evening before. If notifications don't arrive, check that they're allowed for Your Budget in the iPhone Settings app.")
                    }
                }

                Section {
                    NavigationLink { RecentlyDeletedView() } label: {
                        SettingsRow(icon: "trash.fill", color: Palette.color(10), title: "Recently Deleted")
                    }
                }

                Section {
                    ExplainedToggle(
                        title: "iCloud sync",
                        explanation: iCloudSync
                            ? "Your budgets, spending and settings are kept in your private iCloud, so they're safe if you lose or replace this iPhone, or delete the app, and the same on your other devices. Only you can see them."
                            : "Everything stays only on this iPhone. If you delete the app or lose your phone, it's gone unless you've exported a backup.",
                        isOn: Binding(get: { iCloudSync }, set: { newValue in
                            iCloudSync = newValue
                            showReopenNote = newValue != CloudSync.activeThisLaunch
                        })
                    )
                    if let status = iCloudStatusText {
                        Label(status, systemImage: "exclamationmark.icloud")
                            .font(.footnote)
                            .foregroundStyle(Theme.warning)
                    }
                    ExportBackupButton()
                    Button { importingBackup = true } label: {
                        SettingsRow(icon: "square.and.arrow.down", color: Palette.color(5), title: "Import a backup")
                    }
                    .foregroundStyle(.primary)
                    SpreadsheetExportButton()
                } header: {
                    Text("Your data").id("data")
                } footer: {
                    Text("A backup is a single file with all your budgets, spending, bills, categories, people and settings. Save it to Files or send it to another device. Importing one replaces everything currently in the app. A spreadsheet is a copy of your activity to read in Numbers or Excel. It can't be imported back.")
                }

                Section {
                    Button("Erase all data", role: .destructive) { confirmErase = true }
                } footer: {
                    Text(iCloudSync
                        ? "Everything you enter is stored on this iPhone and in your private iCloud, where only you can see it. Your Budget never connects to your bank."
                        : "Everything you enter is stored only on this iPhone. Your Budget never connects to your bank.")
                }

                Section {
                    // Apple asks for the privacy policy, and a way to get help, inside the app.
                    Link(destination: URL(string: "https://twotonedstudios.com/apps/your-budget/support/")!) {
                        WebLinkRow(title: "Support")
                    }
                    Link(destination: URL(string: "https://twotonedstudios.com/apps/your-budget/privacy/")!) {
                        WebLinkRow(title: "Privacy Policy")
                    }
                }

                Section {
                    VStack(spacing: 8) {
                        AppLogo(size: 44)
                        Text("Your Budget")
                            .font(Theme.display(20))
                            .foregroundStyle(.primary)
                        Text("Version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0")")
                            .font(.footnote)
                            .foregroundStyle(Theme.secondaryText)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .listRowBackground(Color.clear)
                }

                Section {
                    VStack(spacing: 6) {
                        Image("TwoTonedLogo")
                            .resizable()
                            .scaledToFit()
                            .frame(width: min(studioLogoWidth, 48))
                            .accessibilityHidden(true)
                        Text("TwoToned Studios")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(Theme.secondaryText)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.bottom, 12)
                    .accessibilityElement(children: .combine)
                    .listRowBackground(Color.clear)
                    .id("studio")
                }
                .listSectionSpacing(4)
            }
            .onAppear {
                var target = scrollTo
                #if DEBUG
                target = target ?? UserDefaults.standard.string(forKey: "debugScrollTo")
                #endif
                if let target {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                        withAnimation { proxy.scrollTo(target, anchor: .top) }
                    }
                }
            }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Settings")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.fontWeight(.semibold)
                }
            }
            .backupImporter(isPresented: $importingBackup)
            .task { iCloudState = await CloudSync.accountState() }
            .alert(iCloudSync ? "iCloud sync is turning on" : "iCloud sync is turning off", isPresented: $showReopenNote) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(iCloudSync
                    ? "Close Your Budget (swipe it away in the app switcher) and open it again to finish. Everything already on this iPhone is then copied to your iCloud."
                    : "Close Your Budget (swipe it away in the app switcher) and open it again to finish. Your data stays on this iPhone, and the copy already in iCloud is kept, so turning sync back on later picks up where you left off.")
            }
            .sheet(isPresented: $editingTaxRate) {
                TaxRateEditor(initial: taxRate > 0 ? taxRate : nil) { rate in
                    taxRate = rate
                    taxOn = true
                }
                .presentationDetents([.medium])
            }
            .alert("You have \(activeBudgetCount) budgets", isPresented: $showMultipleWarning) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("To turn this off, delete your extra budgets first so only one is left.")
            }
            .confirmationDialog("Erase all data?", isPresented: $confirmErase, titleVisibility: .visible) {
                Button("Erase everything", role: .destructive) {
                    Store.eraseAll(context)
                    SafetyCopies.deleteAll()
                    Notifications.cancelAll()
                    multipleBudgets = false
                    billsOn = false
                    taxOn = false
                    categoryBudgetsOn = false
                    peopleOn = false
                    owedOn = false
                    wishlistOn = false
                    tripsOn = false
                    streaksOn = false
                    alertsOn = false
                    alertPercent = SpendingAlerts.defaultPercent
                    StreakRules().save()
                    accentRaw = AccentChoice.green.rawValue
                    reminderMinutes = Notifications.defaultReminderMinutes
                    dismiss()
                    hasOnboarded = false
                }
            } message: {
                Text("This permanently deletes all budgets, spending, bills, categories and people, plus any copies saved before imports, and starts the app over.\(CloudSync.activeThisLaunch ? " With iCloud sync on, it's also deleted from iCloud and your other devices." : "") This can't be undone.")
            }
        }
    }
}

/// A row that opens a web page in Safari.
private struct WebLinkRow: View {
    let title: String

    var body: some View {
        HStack {
            Text(title)
                .foregroundStyle(Color.primary)
            Spacer()
            Image(systemName: "arrow.up.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.secondaryText)
                .accessibilityHidden(true)
        }
        .contentShape(.rect)
        .tint(Color.primary)
        .accessibilityHint("Opens in Safari")
    }
}

struct SettingsRow: View {
    let icon: String
    let color: Color
    let title: String
    var detail: String? = nil

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(color, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            Text(title)
            Spacer()
            if let detail {
                Text(detail).foregroundStyle(Theme.secondaryText)
            }
        }
    }
}

// MARK: - Tax rate

/// Asks for the sales tax rate. The feature only turns on once a real rate is saved.
struct TaxRateEditor: View {
    let initial: Double?
    let onSave: (Double) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @FocusState private var focused: Bool

    private var rate: Double? {
        Double(text.replacingOccurrences(of: Locale.current.decimalSeparator ?? ".", with: "."))
    }
    private var isValid: Bool { (rate ?? 0) > 0 && (rate ?? 0) < 100 }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        TextField("13", text: $text)
                            .keyboardType(.decimalPad)
                            .focused($focused)
                            .font(Theme.number(34))
                        Text("%").font(Theme.number(34)).foregroundStyle(Theme.secondaryText)
                    }
                } header: {
                    Text("Sales tax rate")
                } footer: {
                    Text("If your area has more than one sales tax, add them together. For example, 5% + 7% = 12%. Decimals like 8.875 work too.\n\nPurchases you've already logged keep the rate they were logged with. Bills set to add tax use the new rate from their next charge.")
                }
                if let rate, isValid {
                    Section("Example") {
                        Text("\(Money.format(10)) + \(Money.format(Tax.total(10, rate: rate) - 10)) tax = \(Money.format(Tax.total(10, rate: rate)))")
                            .foregroundStyle(Theme.secondaryText)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Sales tax")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if let rate, isValid { onSave(rate) }
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .disabled(!isValid)
                }
            }
            .onAppear {
                if let initial { text = initial.formatted(.number.precision(.fractionLength(0...3)).grouping(.never)) }
                focused = true
            }
        }
    }
}

// MARK: - Accent color

struct AccentColorPicker: View {
    @AppStorage(SettingsKey.accentColor) private var accentRaw = AccentChoice.green.rawValue
    @Environment(\.accent) private var accent
    @State private var sampleToggle = true

    var body: some View {
        List {
            Section {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 4), spacing: 18) {
                    ForEach(AccentChoice.allCases) { choice in
                        Button {
                            withAnimation(.snappy) { accentRaw = choice.rawValue }
                        } label: {
                            VStack(spacing: 6) {
                                Circle()
                                    .fill(choice.fill)
                                    .frame(width: 44, height: 44)
                                    .overlay {
                                        if choice == accent {
                                            Image(systemName: "checkmark").font(.headline.weight(.bold)).foregroundStyle(.white)
                                        }
                                    }
                                    .overlay(Circle().strokeBorder(choice == accent ? choice.color : .clear, lineWidth: 2).padding(-4))
                                Text(choice.name)
                                    .font(.caption)
                                    .foregroundStyle(choice == accent ? .primary : Theme.secondaryText)
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(choice.name)
                        .accessibilityAddTraits(choice == accent ? .isSelected : [])
                    }
                }
                .padding(.vertical, 8)
            } footer: {
                Text("Used for buttons, links, switches and highlights. Income amounts always stay green, so money coming in is easy to spot.")
            }

            Section("Preview") {
                HStack {
                    AppLogo(size: 30)
                    Text("Your Budget").font(Theme.display(20))
                    Spacer()
                    Image(systemName: "plus")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 34, height: 34)
                        .background(accent.fill, in: Circle())
                }
                Toggle("A switch", isOn: $sampleToggle)
                HStack {
                    Text("A link").foregroundStyle(accent.color)
                    Spacer()
                    MoneyText(1850, signed: true).foregroundStyle(Theme.income)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("Accent color")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Currency

struct CurrencyPicker: View {
    @Environment(\.accent) private var accent
    @Environment(\.modelContext) private var context
    @AppStorage(SettingsKey.currencySymbol) private var currencySymbol = CurrencyOption.regionDefault.symbol
    @AppStorage(SettingsKey.currencyName) private var currencyName = CurrencyOption.regionDefault.name

    var body: some View {
        List {
            Section {
                ForEach(CurrencyOption.all) { option in
                    Button {
                        currencySymbol = option.symbol
                        currencyName = option.name
                        Store.refresh(context)
                    } label: {
                        HStack {
                            Text(option.symbol)
                                .font(.headline)
                                .frame(width: 44)
                            Text(option.name)
                            Spacer()
                            if option.symbol == currencySymbol && option.name == currencyName {
                                Image(systemName: "checkmark").foregroundStyle(accent.color)
                            }
                        }
                    }
                    .foregroundStyle(.primary)
                }
            } footer: {
                Text("This only changes the symbol shown next to amounts. Nothing is converted, so pick whatever you use day to day.")
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("Currency symbol")
    }
}

// MARK: - Message template

struct MessageTemplateEditor: View {
    @Environment(\.accent) private var accent
    @AppStorage(SettingsKey.messageTemplate) private var template = MessageTemplate.defaultText

    var body: some View {
        List {
            Section {
                TextEditor(text: $template)
                    .frame(minHeight: 120)
            } header: {
                Text("Your message")
            } footer: {
                Text("This is the text that's ready to send when you tap \"Text\" on money someone owes you. Messages opens with it filled in, and you can still change it before sending.")
            }

            Section {
                ForEach(MessageTemplate.placeholders, id: \.token) { placeholder in
                    Button {
                        template += (template.hasSuffix(" ") || template.isEmpty ? "" : " ") + placeholder.token
                    } label: {
                        HStack {
                            Text(placeholder.token)
                                .font(.body.monospaced().weight(.semibold))
                                .foregroundStyle(accent.color)
                            Spacer()
                            Text(placeholder.meaning)
                                .font(.subheadline)
                                .foregroundStyle(Theme.secondaryText)
                                .multilineTextAlignment(.trailing)
                        }
                    }
                }
            } header: {
                Text("Fill-in words")
            } footer: {
                Text("Type these words exactly, curly brackets included, and they're replaced with the real details when the text is created. Tap one to add it to the end of your message.")
            }

            Section("Preview") {
                Text(MessageTemplate.fill(template, name: "Alex", amount: Money.format(500), reason: "Rent", date: .now))
                    .foregroundStyle(Theme.secondaryText)
            }

            Section {
                Button("Reset to the original message") { template = MessageTemplate.defaultText }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("Text message")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Budgets list

struct BudgetsListView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Budget.sortOrder) private var allBudgets: [Budget]
    @AppStorage(SettingsKey.featureMultipleBudgets) private var multipleBudgets = false
    @State private var adding = false
    @State private var editing: Budget?

    private var budgets: [Budget] { allBudgets.filter { !$0.isTrashed } }

    var body: some View {
        List {
            Section {
                ForEach(budgets) { budget in
                    Button { editing = budget } label: {
                        HStack(spacing: 12) {
                            Circle().fill(budget.color).frame(width: 12, height: 12)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(budget.name).font(.body.weight(.medium))
                                Text("\(budget.type.label) · \(budget.isFull ? "Income-based" : Money.format(budget.amount)) · \(budget.periodRule.kind.label)")
                                    .font(.footnote).foregroundStyle(Theme.secondaryText)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(Theme.secondaryText)
                        }
                    }
                    .foregroundStyle(.primary)
                }
                .onMove { source, destination in
                    var ordered = budgets
                    ordered.move(fromOffsets: source, toOffset: destination)
                    for (index, budget) in ordered.enumerated() { budget.sortOrder = index }
                    try? context.save()
                }
            } footer: {
                Text(multipleBudgets ? "Tap Edit to change the order budgets appear on Home." : "Want more than one budget? Turn on \"Multiple budgets\" in Settings.")
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("Budgets")
        .toolbar {
            if multipleBudgets {
                ToolbarItem(placement: .primaryAction) {
                    Button { adding = true } label: { Image(systemName: "plus") }
                        .accessibilityLabel("New budget")
                }
                ToolbarItem(placement: .topBarTrailing) { EditButton() }
            }
        }
        .sheet(isPresented: $adding) { BudgetEditor(budget: nil) }
        .sheet(item: $editing) { BudgetEditor(budget: $0) }
    }
}

// MARK: - Bills list

struct BillsListView: View {
    @Environment(LedgerStore.self) private var ledgerStore
    @AppStorage(SettingsKey.featureBills) private var billsOn = false
    @Query(sort: \RecurringItem.name) private var items: [RecurringItem]
    @State private var editing: RecurringItem?
    @State private var addingKind: EntryKind?

    var body: some View {
        let ledger = ledgerStore.ledger
        let bills = ledger.items.filter { $0.isExpense && !$0.isOneTime }.sortedForList()
        let income = ledger.items.filter { $0.isIncome && !$0.isOneTime }.sortedForList()
        List {
            if billsOn {
                Section {
                    if bills.isEmpty { Text("No bills yet.").foregroundStyle(Theme.secondaryText) }
                    ForEach(bills) { item in
                        Button { editing = item } label: { RecurringRow(item: item, ledger: ledger) }
                            .buttonStyle(.plain)
                    }
                    Button { addingKind = .expense } label: { Label("Add a bill or subscription", systemImage: "plus") }
                } header: {
                    Text("Bills & subscriptions")
                } footer: {
                    Text("Automatic bills count on their own when the date arrives. Check-off bills only count once you mark them as paid.")
                }
            }
            Section {
                if income.isEmpty { Text("No expected income yet.").foregroundStyle(Theme.secondaryText) }
                ForEach(income) { item in
                    Button { editing = item } label: { RecurringRow(item: item, ledger: ledger) }
                        .buttonStyle(.plain)
                }
                Button { addingKind = .income } label: { Label("Add expected income", systemImage: "plus") }
            } header: {
                Text("Income")
            } footer: {
                Text("Paychecks and money other people owe you, like a roommate's share of rent.")
            }
            let transfers = ledger.items.filter(\.isTransfer).sortedForList()
            if !transfers.isEmpty {
                Section {
                    ForEach(transfers) { item in
                        Button { editing = item } label: { RecurringRow(item: item, ledger: ledger) }
                            .buttonStyle(.plain)
                    }
                } header: {
                    Text("Transfers")
                } footer: {
                    Text("Money moved between your budgets on a schedule. Add more from a Full budget's page.")
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle(billsOn ? "Bills & income" : "Income")
        .sheet(item: $editing) { ItemEditor(item: $0) }
        .sheet(item: Binding(get: { addingKind.map(KindBox.init) }, set: { addingKind = $0?.kind })) { box in
            RecurringEditor(kind: box.kind)
        }
    }
}

struct KindBox: Identifiable {
    let kind: EntryKind
    var id: String { kind.rawValue }
}
