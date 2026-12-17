import SwiftData
import SwiftUI

struct OnboardingView: View {
    @Environment(\.accent) private var accent
    enum Step: String { case welcome, chooseType, basicSetup, fullSetup, tools, notifications, help }

    @Environment(\.modelContext) private var context
    @AppStorage(SettingsKey.hasOnboarded) private var hasOnboarded = false
    @AppStorage(SettingsKey.notificationsOn) private var notificationsOn = true
    /// Budgets that arrive from iCloud (after a reinstall, or on a new device) finish setup by themselves.
    @Query private var budgets: [Budget]

    @State private var step: Step = .welcome
    @State private var type: BudgetType = .basic
    @State private var amount: Double?
    @State private var periodKind: PeriodKind = .monthly
    @State private var name = ""
    // Full budget income
    @State private var isSalary = true
    @State private var payFrequency: Frequency = .biweekly
    @State private var payday = Date()
    @State private var payAmount: Double?
    @State private var startingBalance: Double?
    @State private var importingBackup = false

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            switch step {
            case .welcome: welcome.transition(.push(from: .trailing))
            case .chooseType: chooseType.transition(.push(from: .trailing))
            case .basicSetup: basicSetup.transition(.push(from: .trailing))
            case .fullSetup: fullSetup.transition(.push(from: .trailing))
            case .tools: tools.transition(.push(from: .trailing))
            case .notifications: notifications.transition(.push(from: .trailing))
            case .help: helpIntro.transition(.push(from: .trailing))
            }
        }
        .animation(.snappy, value: step)
        .onChange(of: budgets.count, initial: true) { _, count in
            // Already set up on another device (or before reinstalling): skip setup rather than making a second budget.
            if count > 0 && CloudSync.activeThisLaunch { withAnimation { hasOnboarded = true } }
        }
        #if DEBUG
        .onAppear {
            if let raw = UserDefaults.standard.string(forKey: "debugStep"), let debugStep = Step(rawValue: raw) { step = debugStep }
        }
        #endif
    }

    // MARK: - Welcome

    private var welcome: some View {
        VStack(spacing: 24) {
            Spacer()
            AppLogo(size: 88)
            VStack(spacing: 10) {
                Text("Your Budget")
                    .font(Theme.display(40))
                Text("A simple way to know how much you can spend, and stay under it.")
                    .font(.title3)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Theme.secondaryText)
                if CloudSync.activeThisLaunch {
                    Label("Used Your Budget before? Your data comes back from iCloud by itself in a moment.", systemImage: "icloud")
                        .font(.footnote)
                        .foregroundStyle(Theme.secondaryText)
                        .multilineTextAlignment(.center)
                        .padding(.top, 4)
                }
            }
            Spacer()
            VStack(alignment: .leading, spacing: 16) {
                bullet("chart.pie.fill", "Set a budget and log what you spend.")
                bullet("calendar", "See bills and paydays on a calendar.")
                bullet("slider.horizontal.3", "Turn on extra tools only if you want them.")
            }
            Spacer()
            primaryButton("Get started") { step = .chooseType }
            Button("Restore from a backup") { importingBackup = true }
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Theme.secondaryText)
        }
        .padding(24)
        .backupImporter(isPresented: $importingBackup) {
            withAnimation { hasOnboarded = true }
        }
    }

    private func bullet(_ icon: String, _ text: String) -> some View {
        HStack(spacing: 14) {
            IconBadge(systemName: icon, color: accent.color, size: 40)
            Text(text).font(.body)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }

    // MARK: - Choose type

    private var chooseType: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                backButton { step = .welcome }
                Text("How do you want to budget?")
                    .font(Theme.display(32))
                Text("Pick the one that sounds like you. You can change this later.")
                    .foregroundStyle(Theme.secondaryText)

                typeCard(
                    .basic,
                    icon: "target",
                    title: "Basic",
                    subtitle: "Set a spending limit",
                    points: [
                        "You choose an amount, like $2,000 a month.",
                        "Log what you spend and see how much is left.",
                        "No need to enter your paychecks. Great if you just want to stop overspending.",
                    ]
                )
                typeCard(
                    .full,
                    icon: "arrow.left.arrow.right",
                    title: "Full",
                    subtitle: "Spend what you earn",
                    points: [
                        "Your income becomes your budget.",
                        "When a paycheck comes in, you have more to spend. When you spend, it goes down.",
                        "Great if your income changes or you want to plan around paydays.",
                    ]
                )
            }
            .padding(24)
        }
        .safeAreaInset(edge: .bottom) {
            primaryButton("Continue") { step = type == .basic ? .basicSetup : .fullSetup }
                .padding(24)
                .background(Theme.background)
        }
    }

    private func typeCard(_ value: BudgetType, icon: String, title: String, subtitle: String, points: [String]) -> some View {
        let selected = type == value
        return Button {
            type = value
        } label: {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    IconBadge(systemName: icon, color: accent.color, size: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).font(Theme.display(22))
                        Text(subtitle).font(.subheadline).foregroundStyle(Theme.secondaryText)
                    }
                    Spacer()
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .font(.title2)
                        .foregroundStyle(selected ? accent.color : Theme.secondaryText)
                }
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(points, id: \.self) { point in
                        HStack(alignment: .top, spacing: 8) {
                            Text("•").foregroundStyle(accent.color)
                            Text(point).fixedSize(horizontal: false, vertical: true)
                        }
                        .font(.subheadline)
                    }
                }
            }
            .multilineTextAlignment(.leading)
            .foregroundStyle(.primary)
            .card()
            .overlay(
                RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                    .strokeBorder(selected ? accent.color : .clear, lineWidth: 2)
            )
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: - Basic setup

    private var basicSetup: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                backButton { step = .chooseType }
                Text("What's your \(periodKind.adjective) budget?")
                    .font(Theme.display(32))
                Text("The most you want to spend each \(periodNoun). You'll see how much is left as you go.")
                    .foregroundStyle(Theme.secondaryText)

                VStack(alignment: .leading, spacing: 16) {
                    AmountField(value: $amount, large: true)
                    Divider()
                    periodMenu
                }
                .card()

                nameField
            }
            .padding(24)
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom) {
            primaryButton("Next", disabled: (amount ?? 0) <= 0) { step = .tools }
                .padding(24)
                .background(Theme.background)
        }
    }

    private var periodNoun: String {
        switch periodKind {
        case .weekly: "week"
        case .biweekly: "two weeks"
        case .monthly: "month"
        case .yearly: "year"
        case .custom: "period"
        }
    }

    private var periodMenu: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Budget period")
                Spacer()
                Picker("Budget period", selection: $periodKind) {
                    ForEach([PeriodKind.weekly, .biweekly, .monthly, .yearly]) { kind in
                        Text(kind.label).tag(kind)
                    }
                }
                .labelsHidden()
            }
            Explanation(periodExplanation)
        }
    }

    private var periodExplanation: String {
        var rule = PeriodRule()
        rule.kind = periodKind
        rule.anchor = Calendar.current.startOfDay(for: .now)
        rule.weekday = 1
        return rule.summary + ". You can pick a different start day later in the budget's settings."
    }

    private var nameField: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Name (optional)").font(.subheadline.weight(.medium))
            TextField("My Budget", text: $name)
                .textInputAutocapitalization(.words)
                .card(padding: 16)
            Explanation("Useful later if you add more budgets, like \"Personal\" and \"Business\".")
        }
    }

    // MARK: - Full setup

    private var fullSetup: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                backButton { step = .chooseType }
                Text("How do you get paid?")
                    .font(Theme.display(32))
                Text("Your paychecks become your budget, so the app needs to know when they come in.")
                    .foregroundStyle(Theme.secondaryText)

                VStack(spacing: 12) {
                    payOption(true, title: "The same amount each time", detail: "Like a salary. The app adds it for you automatically on payday.")
                    payOption(false, title: "It changes each time", detail: "Like hourly pay or tips. The app reminds you on payday to type in how much you got.")
                }

                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        Text("How often")
                        Spacer()
                        Picker("How often", selection: $payFrequency) {
                            ForEach([Frequency.weekly, .biweekly, .monthly]) { Text($0.label).tag($0) }
                        }
                        .labelsHidden()
                    }
                    Divider()
                    DatePicker("Payday", selection: $payday, displayedComponents: .date)
                    Explanation("Pick your most recent payday. If it falls in this budget period, it counts right away. Haven't been paid yet? Pick your next payday instead.")
                    if isSalary {
                        Divider()
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Amount after taxes")
                            AmountField(value: $payAmount)
                                .font(.title2)
                        }
                    }
                    Explanation(isSalary
                        ? "On each payday this amount is added to your budget without you doing anything."
                        : "On each payday you'll get a reminder to log your paycheck.")
                }
                .card()

                VStack(alignment: .leading, spacing: 8) {
                    Text("How much do you have to spend right now? (optional)")
                    AmountField(value: $startingBalance)
                        .font(.title2)
                    Explanation("Like the money in your account today. It's added as your starting balance, so you're not shown as over budget while you wait for your next paycheck. Unspent money carries into your next period.")
                }
                .card()

                VStack(alignment: .leading, spacing: 16) {
                    periodMenu
                }
                .card()

                nameField
            }
            .padding(24)
        }
        .debugScrollAnchor()
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom) {
            primaryButton("Next", disabled: isSalary && (payAmount ?? 0) <= 0) { step = .tools }
                .padding(24)
                .background(Theme.background)
        }
    }

    private func payOption(_ salary: Bool, title: String, detail: String) -> some View {
        let selected = isSalary == salary
        return Button {
            isSalary = salary
        } label: {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(selected ? accent.color : Theme.secondaryText)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.body.weight(.semibold))
                    Text(detail).font(.subheadline).foregroundStyle(Theme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
            }
            .multilineTextAlignment(.leading)
            .foregroundStyle(.primary)
            .card(padding: 16)
            .overlay(
                RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                    .strokeBorder(selected ? accent.color : .clear, lineWidth: 2)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Extra tools

    /// Most features start off, so people know why something like bills isn't there yet.
    private var tools: some View {
        ScrollView {
            VStack(spacing: 20) {
                HStack {
                    backButton { step = type == .basic ? .basicSetup : .fullSetup }
                    Spacer()
                }
                IconBadge(systemName: "slider.horizontal.3", color: accent.color, size: 72)
                    .padding(.top, 8)
                Text("Start simple, add more later")
                    .font(Theme.display(32))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Text("To keep things simple, most tools are off when you start. If you can't find something, like adding a bill, it's probably a tool you haven't turned on yet.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)

                VStack(alignment: .leading, spacing: 14) {
                    Text("Tools you can turn on").font(.subheadline.weight(.semibold))
                    FlowLayout(spacing: 8) {
                        ForEach(Self.optionalTools, id: \.self) { name in
                            Text(name)
                                .font(.subheadline)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(accent.soft, in: Capsule())
                        }
                    }
                    bullet("gearshape.fill", "Turn them on anytime: tap the gear at the top of Home, then look under \"Features\".")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .card()
            }
            .padding(24)
        }
        .safeAreaInset(edge: .bottom) {
            primaryButton("Got it") { step = .notifications }
                .padding(24)
                .background(Theme.background)
        }
    }

    /// Matches the switches under Features in Settings.
    static let optionalTools = ["Multiple budgets", "Bills & repeating income", "Category limits", "Spending alerts", "People", "Wishlist",
                                "No-spend streaks", "Shopping trips", "Money owed", "Sales tax"]

    // MARK: - Notifications

    private var notifications: some View {
        VStack(spacing: 24) {
            HStack {
                backButton { step = .tools }
                Spacer()
            }
            Spacer()
            IconBadge(systemName: "bell.badge.fill", color: accent.color, size: 88)
            Text("Want friendly reminders?")
                .font(Theme.display(32))
                .multilineTextAlignment(.center)
            Text("The app can remind you when a bill is due, when it's payday, or when someone owes you money. It only sends reminders for things you've set up. No ads, and nothing just to get you to open the app. You can turn them off anytime in Settings.")
                .multilineTextAlignment(.center)
                .foregroundStyle(Theme.secondaryText)
            Spacer()
            primaryButton("Turn on reminders") {
                Task {
                    notificationsOn = await Notifications.requestPermission()
                    step = .help
                }
            }
            Button("Not now") {
                notificationsOn = false
                step = .help
            }
            .foregroundStyle(Theme.secondaryText)
        }
        .padding(24)
    }

    // MARK: - Help

    private var helpIntro: some View {
        VStack(spacing: 24) {
            HStack {
                backButton { step = .notifications }
                Spacer()
            }
            Spacer()
            IconBadge(systemName: "questionmark.circle.fill", color: accent.color, size: 88)
            Text("Help is always here")
                .font(Theme.display(32))
                .multilineTextAlignment(.center)
            Text("If you're ever unsure what something means or how to do something, the Help section explains it all in plain words.")
                .multilineTextAlignment(.center)
                .foregroundStyle(Theme.secondaryText)

            VStack(alignment: .leading, spacing: 16) {
                bullet("map.fill", "Step-by-step guides, starting with your first week.")
                bullet("function", "How every number is worked out for your budget.")
                bullet("gearshape.fill", "Find it anytime: tap the gear at the top of Home, then \"Help & how it works\".")
            }
            .card()
            Spacer()
            primaryButton("Start budgeting") { finish() }
        }
        .padding(24)
    }

    // MARK: - Finish

    private func finish() {
        Store.seedCategoriesIfNeeded(context)
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        let budget = Budget(name: trimmed.isEmpty ? "My Budget" : trimmed, type: type, amount: type == .basic ? (amount ?? 0) : 0)
        var rule = PeriodRule()
        rule.kind = periodKind
        rule.anchor = Calendar.current.startOfDay(for: .now)
        rule.weekday = 1
        budget.periodRule = rule
        context.insert(budget)

        if type == .full {
            // Full budgets work like an account: leftovers (including the starting balance) carry forward.
            budget.rollover = true
            budget.rolloverStart = rule.interval(containing: .now).start
            Store.addStartingBalance(startingBalance, to: budget, context: context)
            let income = RecurringItem(kind: .income, name: "Paycheck", amount: isSalary ? (payAmount ?? 0) : 0, budget: budget)
            income.isAutomatic = isSalary
            income.isVariable = !isSalary
            income.frequency = payFrequency
            income.startDate = Calendar.current.startOfDay(for: payday)
            income.lastPostedThrough = Store.startOfPosting(for: income)
            context.insert(income)
        }
        Store.save(context)
        withAnimation { hasOnboarded = true }
    }

    // MARK: - Buttons

    private func primaryButton(_ title: String, disabled: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
                .foregroundStyle(.white)
                .background(disabled ? Theme.secondaryText.opacity(0.4) : accent.fill, in: Capsule())
        }
        .disabled(disabled)
    }

    private func backButton(_ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label("Back", systemImage: "chevron.left")
                .font(.body.weight(.medium))
        }
        .foregroundStyle(Theme.secondaryText)
    }
}
