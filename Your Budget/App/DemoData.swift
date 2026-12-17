#if DEBUG
import Foundation
import SwiftData

/// Sample data for testing in the Simulator. Launch with `-demoData` to load it
/// (combine with `-inMemory` to leave real data untouched). Not included in release builds.
enum DemoData {
    static func applyLaunchArguments(_ context: ModelContext) {
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-resetOnboarding") {
            Store.eraseAll(context)
            UserDefaults.standard.set(false, forKey: SettingsKey.hasOnboarded)
        }
        if args.contains("-simpleDemo") {
            Store.eraseAll(context)
            Store.seedCategoriesIfNeeded(context)
            let budget = Budget(name: "My Budget", type: .basic, amount: 2000)
            context.insert(budget)
            let categories = (try? context.fetch(FetchDescriptor<Category>())) ?? []
            for (amount, name, days) in [(64.20, "Food", 0), (45.00, "Transportation", 1), (120.00, "Shopping", 3)] {
                let entry = Entry(kind: .expense, amount: amount, date: Date().addingTimeInterval(Double(-days) * 86400), budget: budget)
                entry.category = categories.first { $0.name == name }
                context.insert(entry)
            }
            try? context.save()
            let defaults = UserDefaults.standard
            defaults.set(true, forKey: SettingsKey.hasOnboarded)
            for key in [SettingsKey.featureMultipleBudgets, SettingsKey.featureBills, SettingsKey.featureCategoryBudgets, SettingsKey.featurePeople, SettingsKey.featureOwed, SettingsKey.featureTax, SettingsKey.featureWishlist, SettingsKey.featureTrips, SettingsKey.featureStreaks, SettingsKey.featureSpendingAlerts] {
                defaults.set(false, forKey: key)
            }
            return
        }
        // Backup testing: `-exportBackup /path/file.json` writes a backup, `-importBackup /path/file.json` restores one.
        if let path = UserDefaults.standard.string(forKey: "importBackup"),
           let data = FileManager.default.contents(atPath: path),
           let file = try? Backup.read(data) {
            Backup.restoreKeepingSafetyCopy(file, into: context)
        }
        guard args.contains("-demoData") else { return }
        Store.eraseAll(context)
        Store.seedCategoriesIfNeeded(context)
        load(context)
        let defaults = UserDefaults.standard
        defaults.set(true, forKey: SettingsKey.hasOnboarded)
        defaults.set(true, forKey: SettingsKey.featureMultipleBudgets)
        defaults.set(true, forKey: SettingsKey.featureBills)
        defaults.set(true, forKey: SettingsKey.featureCategoryBudgets)
        defaults.set(true, forKey: SettingsKey.featurePeople)
        defaults.set(true, forKey: SettingsKey.featureTax)
        defaults.set(13.0, forKey: SettingsKey.taxRate)
        defaults.set(true, forKey: SettingsKey.featureOwed)
        defaults.set(true, forKey: SettingsKey.featureWishlist)
        defaults.set(true, forKey: SettingsKey.featureTrips)
        defaults.set(true, forKey: SettingsKey.featureStreaks)
        defaults.set(true, forKey: SettingsKey.featureSpendingAlerts)
        defaults.set(SpendingAlerts.defaultPercent, forKey: SettingsKey.spendingAlertPercent)
        // The sample data is already past some lines; don't send alerts for it on launch.
        defaults.removeObject(forKey: SettingsKey.spendingAlertsSent)
        SpendingAlerts.markCurrentAsSent(Store.ledger(context))
    }

    /// Testing: `-debugStartTrip 1` starts a shopping trip (following Shopping) at launch.
    static func startTripIfRequested(_ context: ModelContext) {
        guard UserDefaults.standard.string(forKey: "debugStartTrip") != nil,
              let budget = ((try? context.fetch(FetchDescriptor<Budget>())) ?? []).first(where: { $0.name == "Personal" }) else { return }
        let shopping = ((try? context.fetch(FetchDescriptor<Category>())) ?? []).first { $0.name == "Food" }
        Store.startTrip(budget: budget, category: shopping, context: context)
        let coffee = Entry(kind: .expense, amount: 6.25, date: .now, budget: budget)
        coffee.category = shopping
        coffee.itemName = "Coffee"
        context.insert(coffee)
        Store.save(context)
    }

    /// Runs after everything else at launch, so it captures any sample data that was just loaded.
    static func exportIfRequested(_ context: ModelContext) {
        if let path = UserDefaults.standard.string(forKey: "exportBackup") {
            try? Backup.exportData(context).write(to: URL(fileURLWithPath: path))
        }
    }

    static func load(_ context: ModelContext) {
        let cal = Calendar.current
        let now = Date()
        let categories = (try? context.fetch(FetchDescriptor<Category>(sortBy: [SortDescriptor(\.sortOrder)]))) ?? []
        func category(_ name: String) -> Category? { categories.first { $0.name == name } }
        func daysAgo(_ days: Int, hour: Int = 13) -> Date {
            cal.date(bySettingHour: hour, minute: 15, second: 0, of: cal.date(byAdding: .day, value: -days, to: now)!)!
        }
        let monthStart = cal.dateInterval(of: .month, for: now)!.start

        let personal = Budget(name: "Personal", type: .basic, amount: 2400, colorIndex: 0)
        personal.createdAt = cal.date(byAdding: .month, value: -2, to: now)!
        personal.sortOrder = 0
        context.insert(personal)

        let business = Budget(name: "Business", type: .full, amount: 0, colorIndex: 1)
        var weekly = PeriodRule()
        weekly.kind = .biweekly
        weekly.anchor = cal.date(byAdding: .day, value: -3, to: cal.startOfDay(for: now))!
        business.periodRule = weekly
        business.sortOrder = 1
        business.createdAt = cal.date(byAdding: .month, value: -1, to: now)!
        context.insert(business)

        let fun = Budget(name: "Fun money", type: .basic, amount: 75, colorIndex: 6)
        var funRule = PeriodRule()
        funRule.kind = .weekly
        funRule.weekday = 1
        fun.periodRule = funRule
        fun.sortOrder = 2
        context.insert(fun)

        let savings = Budget(name: "Savings", type: .full, amount: 0, colorIndex: 2)
        savings.rollover = true
        savings.sortOrder = 3
        savings.createdAt = cal.date(byAdding: .month, value: -2, to: now)!
        savings.rolloverStart = savings.currentPeriod(now: savings.createdAt).start
        // As if a setting had been changed since rollover was turned on (nothing had rolled over yet), so backups
        // and sample data cover rollover that's kept through a change.
        savings.rolloverKeptFrom = savings.rolloverStart
        context.insert(savings)

        let alex = Person(firstName: "Alex", phone: "555-0134")
        context.insert(alex)

        func spend(_ amount: Double, _ budget: Budget, _ cat: String?, item: String? = nil, note: String = "", _ days: Int) {
            let entry = Entry(kind: .expense, amount: amount, date: daysAgo(days), budget: budget)
            entry.category = cat.flatMap(category)
            entry.itemName = item
            entry.note = note
            context.insert(entry)
        }
        let dayOfMonth = cal.component(.day, from: now) - 1
        spend(84.20, personal, "Food", item: "Groceries", note: "Weekly shop", min(1, dayOfMonth))
        spend(12.50, personal, "Food", item: "Coffee", min(0, dayOfMonth))
        spend(64.99, personal, "Shopping", item: "Clothing", note: "Jacket", min(3, dayOfMonth))
        spend(48.00, personal, "Transportation", item: "Gas", min(4, dayOfMonth))
        spend(1200, personal, "Housing", item: "Rent", min(6, dayOfMonth))
        spend(22.40, personal, nil, note: "Haircut tip", min(2, dayOfMonth))
        spend(140, business, "Subscriptions", item: "Software", note: "Design tools", 1)
        spend(36, business, "Food", item: "Dining out", note: "Client lunch", 2)
        spend(28, fun, "Fun", item: "Entertainment", note: "Movie", 0)

        let pay = Entry(kind: .income, amount: 1850, date: daysAgo(2, hour: 9), budget: business)
        pay.note = "Invoice #104"
        context.insert(pay)

        let netflix = RecurringItem(kind: .expense, name: "Netflix", amount: 15.49, budget: personal)
        netflix.category = category("Subscriptions")
        netflix.itemName = "Streaming"
        netflix.startDate = cal.date(byAdding: .day, value: 20, to: monthStart)!
        netflix.lastPostedThrough = Store.startOfPosting(for: netflix)
        context.insert(netflix)

        let phone = RecurringItem(kind: .expense, name: "Phone bill", amount: 55, budget: personal)
        phone.category = category("Subscriptions")
        phone.startDate = cal.date(byAdding: .day, value: 2, to: monthStart)!
        phone.lastPostedThrough = Store.startOfPosting(for: phone)
        context.insert(phone)

        let power = RecurringItem(kind: .expense, name: "Electricity", amount: 0, budget: personal)
        power.isVariable = true
        power.isAutomatic = false
        power.category = category("Housing")
        power.itemName = "Utilities"
        power.startDate = cal.date(byAdding: .day, value: 14, to: monthStart)!
        context.insert(power)

        let insurance = RecurringItem(kind: .expense, name: "Summer car insurance", amount: 90, budget: personal)
        insurance.isAutomatic = false
        insurance.frequency = .oncePerPeriod
        insurance.includeInEstimate = false
        insurance.category = category("Transportation")
        context.insert(insurance)

        let rent = RecurringItem(kind: .income, name: "Rent", amount: 500, budget: personal)
        rent.isAutomatic = false
        rent.person = alex
        rent.countsTowardSpending = false
        rent.startDate = monthStart
        context.insert(rent)

        let invoice = RecurringItem(kind: .income, name: "Client retainer", amount: 1200, budget: business)
        invoice.startDate = cal.date(byAdding: .day, value: 5, to: cal.startOfDay(for: now))!
        invoice.lastPostedThrough = Store.startOfPosting(for: invoice)
        context.insert(invoice)

        // Last month's food spending, so Food's rollover has something to show.
        let lastMonth = cal.date(byAdding: .month, value: -1, to: monthStart)!
        let oldFood = Entry(kind: .expense, amount: 250, date: cal.date(byAdding: .day, value: 10, to: lastMonth)!, budget: personal)
        oldFood.category = category("Food")
        context.insert(oldFood)
        if let food = category("Food") {
            let limit = CategoryLimit(amount: 400, budget: personal, category: food)
            limit.rollover = true
            limit.rolloverStart = lastMonth
            limit.rolloverKeptFrom = lastMonth
            context.insert(limit)
        }

        // A purchase logged with tax added.
        let headphones = Entry(kind: .expense, amount: Tax.total(99, rate: 13), date: daysAgo(min(2, dayOfMonth), hour: 17), budget: personal)
        headphones.preTaxAmount = 99
        headphones.taxRate = 13
        headphones.category = category("Shopping")
        headphones.itemName = "Electronics"
        headphones.note = "Headphones"
        context.insert(headphones)

        // A subscription whose listed price is before tax.
        let appleCare = RecurringItem(kind: .expense, name: "AppleCare+", amount: 13.99, budget: personal)
        appleCare.addsTax = true
        appleCare.category = category("Subscriptions")
        appleCare.startDate = cal.date(byAdding: .day, value: 24, to: monthStart)!
        appleCare.lastPostedThrough = Store.startOfPosting(for: appleCare)
        context.insert(appleCare)

        // Freelance pay that changes, with an estimate for the next one.
        let freelance = RecurringItem(kind: .income, name: "Freelance pay", amount: 0, budget: business)
        freelance.isVariable = true
        freelance.isAutomatic = false
        freelance.frequency = .biweekly
        freelance.startDate = cal.date(byAdding: .day, value: 4, to: cal.startOfDay(for: now))!
        context.insert(freelance)
        context.insert(OccurrenceEstimate(item: freelance, occurrenceDate: freelance.startDate, amount: 850))

        // A financing plan with a few payments left, and one that has already been paid off.
        let laptop = RecurringItem(kind: .expense, name: "Laptop financing", amount: 75, budget: personal)
        laptop.category = category("Shopping")
        laptop.itemName = "Electronics"
        laptop.startDate = cal.date(byAdding: .day, value: 12, to: cal.date(byAdding: .month, value: -20, to: monthStart)!)!
        laptop.paymentLimit = 24
        laptop.lastPostedThrough = Store.startOfPosting(for: laptop)
        context.insert(laptop)
        let couch = RecurringItem(kind: .expense, name: "Couch payments", amount: 40, budget: personal)
        couch.category = category("Shopping")
        couch.startDate = cal.date(byAdding: .month, value: -8, to: monthStart)!
        couch.endDate = cal.date(byAdding: .month, value: -2, to: monthStart)!
        couch.lastPostedThrough = Store.startOfPosting(for: couch)
        context.insert(couch)

        // One-time money owed: Alex owes for concert tickets (overdue, partly paid), and you owe Jordan, who isn't saved in People.
        let tickets = RecurringItem(kind: .income, name: "Concert tickets", amount: 60, budget: personal)
        tickets.frequency = .once
        tickets.isAutomatic = false
        tickets.person = alex
        tickets.startDate = cal.date(byAdding: .day, value: -40, to: cal.startOfDay(for: now))!
        context.insert(tickets)
        let partial = Entry(kind: .income, amount: 20, date: daysAgo(30), budget: personal)
        partial.recurringItem = tickets
        partial.person = alex
        partial.occurrenceDate = tickets.startDate
        partial.closesOccurrence = false
        context.insert(partial)
        let pizza = RecurringItem(kind: .expense, name: "Pizza night", amount: 25, budget: personal)
        pizza.frequency = .once
        pizza.isAutomatic = false
        pizza.otherPartyName = "Jordan"
        pizza.startDate = cal.date(byAdding: .day, value: 5, to: cal.startOfDay(for: now))!
        context.insert(pizza)
        // Money owed that's only tracked: the money comes from somewhere else, so it doesn't change the budget.
        let loan = RecurringItem(kind: .expense, name: "", amount: 0, budget: personal)
        Store.configureMoneyOwed(loan, owedToMe: false, amount: 120, reason: "Borrowed for the trip", dueDate: cal.date(byAdding: .day, value: 12, to: now)!,
                                 budget: personal, person: nil, otherName: "Riley", countsTowardSpending: false, remindersOn: true)
        context.insert(loan)

        // Wishlist: one saving a little each month, one saving toward a date, one just on the list.
        let headphonesWish = WishlistItem(name: "Noise-cancelling headphones", price: 349, budget: personal)
        headphonesWish.category = category("Shopping")
        headphonesWish.itemName = "Electronics"
        headphonesWish.link = "example.com/headphones"
        headphonesWish.savingMode = .everyPeriod
        headphonesWish.contribution = 60
        headphonesWish.savingStart = cal.date(byAdding: .month, value: -4, to: monthStart)!.addingTimeInterval(3600)
        headphonesWish.createdAt = headphonesWish.savingStart
        context.insert(headphonesWish)
        let tripWish = WishlistItem(name: "Weekend trip", price: 600, budget: personal)
        tripWish.category = category("Fun")
        tripWish.itemName = "Travel"
        tripWish.savingMode = .byDate
        tripWish.targetDate = cal.date(byAdding: .month, value: 4, to: monthStart)!
        tripWish.savingStart = cal.date(byAdding: .month, value: -1, to: monthStart)!.addingTimeInterval(3600)
        context.insert(tripWish)
        let shoesWish = WishlistItem(name: "Running shoes", price: 140, budget: personal)
        shoesWish.category = category("Shopping")
        shoesWish.itemName = "Clothing"
        shoesWish.notes = "Wait for a sale"
        context.insert(shoesWish)

        // A past shopping trip with two purchases logged during it.
        let tripStart = daysAgo(min(2, dayOfMonth), hour: 11)
        let pastTrip = ShoppingTrip(budget: personal, category: nil, startedAt: tripStart)
        pastTrip.endedAt = tripStart.addingTimeInterval(80 * 60)
        context.insert(pastTrip)
        for (amount, name, item, minutes) in [(23.80, "Food", "Groceries", 20.0), (18.50, "Shopping", "Household supplies", 55.0)] {
            let purchase = Entry(kind: .expense, amount: amount, date: tripStart.addingTimeInterval(minutes * 60), budget: personal)
            purchase.category = category(name)
            purchase.itemName = item
            purchase.createdAt = tripStart.addingTimeInterval(minutes * 60)
            context.insert(purchase)
        }

        // Transfers: part of each Business paycheck goes to Savings automatically, and a one-time top-up for Fun money.
        let toSavings = RecurringItem(kind: .transfer, name: "To Savings", amount: 200, budget: business)
        toSavings.transferTo = savings
        toSavings.frequency = .biweekly
        toSavings.startDate = weekly.anchor
        toSavings.lastPostedThrough = Store.startOfPosting(for: toSavings)
        context.insert(toSavings)
        Store.transfer(20, from: business, to: fun, date: daysAgo(1, hour: 18), note: "Extra for the weekend", context: context)

        // Last month's everyday spending, so Personal's recap has something to compare with.
        for (amount, name, item, day) in [(96.0, "Food", "Dining out", 12), (88.0, "Shopping", "Clothing", 9),
                                          (61.0, "Transportation", "Gas", 15), (1200.0, "Housing", "Rent", 1)] {
            let old = Entry(kind: .expense, amount: amount, date: cal.date(byAdding: .day, value: day, to: lastMonth)!, budget: personal)
            old.category = category(name)
            old.itemName = item
            context.insert(old)
        }

        // And the month before, so that recap has something to compare with too.
        let twoMonthsAgo = cal.date(byAdding: .month, value: -2, to: monthStart)!
        for (amount, name, item, day) in [(1200.0, "Housing", "Rent", 1), (230.0, "Food", "Groceries", 6), (140.0, "Shopping", "Clothing", 18)] {
            let old = Entry(kind: .expense, amount: amount, date: cal.date(byAdding: .day, value: day, to: twoMonthsAgo)!, budget: personal)
            old.category = category(name)
            old.itemName = item
            context.insert(old)
        }

        // Income logged ahead of time.
        let deposit = Entry(kind: .income, amount: 400, date: cal.date(byAdding: .day, value: 8, to: daysAgo(0, hour: 10))!, budget: business)
        deposit.note = "Client deposit"
        deposit.isEstimate = true
        context.insert(deposit)
        if let shopping = category("Shopping") {
            context.insert(CategoryLimit(amount: 300, budget: personal, category: shopping))
        }

        try? context.save()
        Store.postWishlistSavings(context)
        Store.postAutomatic(context)
        try? context.save()
    }
}
#endif
