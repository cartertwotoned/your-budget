import Foundation
import SwiftData

// MARK: - Backup file format
//
// A backup is one JSON file holding every model and the user's settings.
//
// BACKWARDS COMPATIBILITY RULES (see CLAUDE.md):
// 1. Every field in every Backup*Record is optional (except `id`), so files written by older
//    versions, which lack newer fields, still decode. Missing values fall back to the model's defaults.
// 2. Never rename or remove a field, and never change what an existing field means. Add a new field instead.
// 3. When a model gains a property, add it to its record, to `init(_:)` and to `restore(...)`.
// 4. When a new model is added, add a new optional array to `BackupFile`, plus export and restore code.
// 5. If an old field must be reinterpreted, bump `BackupFile.currentVersion` and convert old data in
//    `BackupFile.migrated()`.
// 6. Add a sample file for the new version to Tests/Fixtures and check the logic tests still pass.

struct BackupFile: Codable {
    /// Bump only when old data needs converting on import (see `migrated()`).
    static let currentVersion = 1
    static let formatName = "YourBudgetBackup"

    var format: String?
    var version: Int?
    var appVersion: String?
    var exportedAt: Date?
    var settings: BackupSettings?
    var budgets: [BackupBudget]?
    var categories: [BackupCategory]?
    var categoryItems: [BackupCategoryItem]?
    var categoryLimits: [BackupCategoryLimit]?
    var people: [BackupPerson]?
    var recurringItems: [BackupRecurringItem]?
    var entries: [BackupEntry]?
    var estimates: [BackupEstimate]?
    var wishlist: [BackupWishlistItem]?
    var trips: [BackupTrip]?

    /// Converts data from older versions into the current meaning. Nothing to convert yet.
    func migrated() -> BackupFile {
        self
    }

    var isNewerThanApp: Bool { (version ?? 1) > Self.currentVersion }

    /// For the import confirmation, e.g. "2 budgets, 41 entries, 5 bills and income".
    var summary: String {
        func count(_ n: Int, _ one: String, _ many: String) -> String { "\(n) \(n == 1 ? one : many)" }
        var parts = [
            count((budgets ?? []).filter { $0.deletedAt == nil }.count, "budget", "budgets"),
            count((entries ?? []).filter { $0.deletedAt == nil }.count, "entry", "entries"),
            count((recurringItems ?? []).filter { $0.deletedAt == nil }.count, "bill or income", "bills and income"),
        ]
        let peopleCount = (people ?? []).filter { $0.deletedAt == nil }.count
        if peopleCount > 0 { parts.append(count(peopleCount, "person", "people")) }
        return parts.joined(separator: ", ")
    }
}

struct BackupSettings: Codable {
    var currencySymbol: String?
    var currencyName: String?
    var messageTemplate: String?
    var overviewWindow: String?
    var notificationsOn: Bool?
    var featureBills: Bool?
    var featureCategoryBudgets: Bool?
    var featureMultipleBudgets: Bool?
    var featurePeople: Bool?
    var featureTax: Bool?
    var taxRate: Double?
    var featureOwed: Bool?
    var accentColor: String?
    var reminderMinutes: Int?
    var featureWishlist: Bool?
    var featureTrips: Bool?
    var featureStreaks: Bool?
    var streakExcludedCategories: String?
    var streakExcludedItems: String?
    var streakExcludedBudgets: String?
    var featureSpendingAlerts: Bool?
    var spendingAlertPercent: Int?
}

struct BackupBudget: Codable {
    var id: UUID
    var name: String?
    var colorIndex: Int?
    var typeRaw: String?
    var amount: Double?
    var periodKindRaw: String?
    var weekday: Int?
    var anchor: Date?
    var monthlyRuleRaw: String?
    var dayOfMonth: Int?
    var ordinal: Int?
    var customCount: Int?
    var customUnitRaw: String?
    var rollover: Bool?
    var rolloverStart: Date?
    var sortOrder: Int?
    var createdAt: Date?
    var deletedAt: Date?
    var purgeAfter: Date?
    /// Rollover kept through a change to the limit, type or periods (added after version 1; missing means none).
    var rolloverKept: Double?
    var rolloverKeptFrom: Date?
}

struct BackupCategory: Codable {
    var id: UUID
    var name: String?
    var colorIndex: Int?
    var icon: String?
    var sortOrder: Int?
    var deletedAt: Date?
    var purgeAfter: Date?
}

struct BackupCategoryItem: Codable {
    var id: UUID
    var name: String?
    var sortOrder: Int?
    var deletedAt: Date?
    var purgeAfter: Date?
    var categoryID: UUID?
}

struct BackupCategoryLimit: Codable {
    var id: UUID
    var amount: Double?
    var rollover: Bool?
    var rolloverStart: Date?
    var budgetID: UUID?
    var categoryID: UUID?
    /// Rollover kept through a change to the limit or the budget's periods (added after version 1; missing means none).
    var rolloverKept: Double?
    var rolloverKeptFrom: Date?
}

struct BackupPerson: Codable {
    var id: UUID
    var firstName: String?
    var phone: String?
    var createdAt: Date?
    var deletedAt: Date?
    var purgeAfter: Date?
}

struct BackupRecurringItem: Codable {
    var id: UUID
    var kindRaw: String?
    var name: String?
    var amount: Double?
    var isVariable: Bool?
    var isAutomatic: Bool?
    var frequencyRaw: String?
    var startDate: Date?
    var monthsInterval: Int?
    var endDate: Date?
    var paymentLimit: Int?
    var includeInEstimate: Bool?
    var remindersOn: Bool?
    var countsTowardSpending: Bool?
    var addsTax: Bool?
    var itemName: String?
    var splitJSON: String?
    var lastPostedThrough: Date?
    var createdAt: Date?
    var deletedAt: Date?
    var purgeAfter: Date?
    var budgetID: UUID?
    var categoryID: UUID?
    var personID: UUID?
    var otherPartyName: String?
    /// Transfers: the budget the money goes to.
    var transferToID: UUID?
}

struct BackupEntry: Codable {
    var id: UUID
    var kindRaw: String?
    var amount: Double?
    var date: Date?
    var note: String?
    var itemName: String?
    var countsTowardSpending: Bool?
    var occurrenceDate: Date?
    var closesOccurrence: Bool?
    var taxRate: Double?
    var preTaxAmount: Double?
    var isEstimate: Bool?
    var createdAt: Date?
    var deletedAt: Date?
    var purgeAfter: Date?
    var budgetID: UUID?
    var categoryID: UUID?
    var personID: UUID?
    var recurringItemID: UUID?
    var otherPartyName: String?
    var wishlistAllocJSON: String?
    var savingsUsed: Double?
    var wishlistItemID: UUID?
    /// Transfers: the budget the money went to.
    var transferToID: UUID?
}

struct BackupWishlistItem: Codable {
    var id: UUID
    var name: String?
    var price: Double?
    var addsTax: Bool?
    var notes: String?
    var link: String?
    var itemName: String?
    var savingModeRaw: String?
    var contribution: Double?
    var targetDate: Date?
    var paycheckID: UUID?
    var paused: Bool?
    var savingStart: Date?
    var lastSavedThrough: Date?
    var goalNotified: Bool?
    var boughtAt: Date?
    var returnEntryID: UUID?
    var createdAt: Date?
    var deletedAt: Date?
    var purgeAfter: Date?
    var budgetID: UUID?
    var categoryID: UUID?
}

struct BackupTrip: Codable {
    var id: UUID
    var startedAt: Date?
    var endedAt: Date?
    var createdAt: Date?
    var deletedAt: Date?
    var purgeAfter: Date?
    var budgetID: UUID?
    var categoryID: UUID?
}

struct BackupEstimate: Codable {
    var id: UUID
    var occurrenceDate: Date?
    var amount: Double?
    var itemID: UUID?
}

// MARK: - Export and import

enum BackupError: LocalizedError {
    case notABackup
    case unreadable(String)

    var errorDescription: String? {
        switch self {
        case .notABackup: "This file isn't a Your Budget backup."
        case .unreadable(let detail): "This backup couldn't be read. \(detail)"
        }
    }
}

enum Backup {
    // MARK: Encoding

    static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(isoFormatter.string(from: date))
        }
        return encoder
    }

    static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            if let text = try? container.decode(String.self) {
                if let date = isoFormatter.date(from: text) ?? plainIsoFormatter.date(from: text) { return date }
                throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unrecognized date \(text)")
            }
            return Date(timeIntervalSince1970: try container.decode(Double.self))
        }
        return decoder
    }

    nonisolated(unsafe) private static let isoFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    nonisolated(unsafe) private static let plainIsoFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()

    // MARK: Export

    static func makeBackup(_ context: ModelContext, defaults: UserDefaults = .standard) -> BackupFile {
        func all<T: PersistentModel>(_ type: T.Type) -> [T] { (try? context.fetch(FetchDescriptor<T>())) ?? [] }

        var file = BackupFile()
        file.format = BackupFile.formatName
        file.version = BackupFile.currentVersion
        file.appVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        file.exportedAt = Date()
        file.settings = BackupSettings(
            currencySymbol: defaults.string(forKey: SettingsKey.currencySymbol),
            currencyName: defaults.string(forKey: SettingsKey.currencyName),
            messageTemplate: defaults.string(forKey: SettingsKey.messageTemplate),
            overviewWindow: defaults.string(forKey: SettingsKey.overviewWindow),
            notificationsOn: defaults.object(forKey: SettingsKey.notificationsOn) as? Bool,
            featureBills: defaults.bool(forKey: SettingsKey.featureBills),
            featureCategoryBudgets: defaults.bool(forKey: SettingsKey.featureCategoryBudgets),
            featureMultipleBudgets: defaults.bool(forKey: SettingsKey.featureMultipleBudgets),
            featurePeople: defaults.bool(forKey: SettingsKey.featurePeople),
            featureTax: defaults.bool(forKey: SettingsKey.featureTax),
            taxRate: defaults.double(forKey: SettingsKey.taxRate),
            featureOwed: defaults.bool(forKey: SettingsKey.featureOwed),
            accentColor: defaults.string(forKey: SettingsKey.accentColor),
            reminderMinutes: defaults.object(forKey: SettingsKey.reminderMinutes) as? Int,
            featureWishlist: defaults.bool(forKey: SettingsKey.featureWishlist),
            featureTrips: defaults.bool(forKey: SettingsKey.featureTrips),
            featureStreaks: defaults.bool(forKey: SettingsKey.featureStreaks),
            streakExcludedCategories: defaults.string(forKey: SettingsKey.streakExcludedCategories),
            streakExcludedItems: defaults.string(forKey: SettingsKey.streakExcludedItems),
            streakExcludedBudgets: defaults.string(forKey: SettingsKey.streakExcludedBudgets),
            featureSpendingAlerts: defaults.bool(forKey: SettingsKey.featureSpendingAlerts),
            spendingAlertPercent: defaults.object(forKey: SettingsKey.spendingAlertPercent) as? Int
        )
        file.budgets = all(Budget.self).map { b in
            BackupBudget(id: b.id, name: b.name, colorIndex: b.colorIndex, typeRaw: b.typeRaw, amount: b.amount,
                         periodKindRaw: b.periodKindRaw, weekday: b.weekday, anchor: b.anchor, monthlyRuleRaw: b.monthlyRuleRaw,
                         dayOfMonth: b.dayOfMonth, ordinal: b.ordinal, customCount: b.customCount, customUnitRaw: b.customUnitRaw,
                         rollover: b.rollover, rolloverStart: b.rolloverStart, sortOrder: b.sortOrder, createdAt: b.createdAt,
                         deletedAt: b.deletedAt, purgeAfter: b.purgeAfter,
                         rolloverKept: b.rolloverKept, rolloverKeptFrom: b.rolloverKeptFrom)
        }
        file.categories = all(Category.self).map { c in
            BackupCategory(id: c.id, name: c.name, colorIndex: c.colorIndex, icon: c.icon, sortOrder: c.sortOrder,
                           deletedAt: c.deletedAt, purgeAfter: c.purgeAfter)
        }
        file.categoryItems = all(CategoryItem.self).map { i in
            BackupCategoryItem(id: i.id, name: i.name, sortOrder: i.sortOrder, deletedAt: i.deletedAt, purgeAfter: i.purgeAfter,
                               categoryID: i.category?.id)
        }
        file.categoryLimits = all(CategoryLimit.self).map { l in
            BackupCategoryLimit(id: l.id, amount: l.amount, rollover: l.rollover, rolloverStart: l.rolloverStart,
                                budgetID: l.budget?.id, categoryID: l.category?.id,
                                rolloverKept: l.rolloverKept, rolloverKeptFrom: l.rolloverKeptFrom)
        }
        file.people = all(Person.self).map { p in
            BackupPerson(id: p.id, firstName: p.firstName, phone: p.phone, createdAt: p.createdAt,
                         deletedAt: p.deletedAt, purgeAfter: p.purgeAfter)
        }
        file.recurringItems = all(RecurringItem.self).map { r in
            BackupRecurringItem(id: r.id, kindRaw: r.kindRaw, name: r.name, amount: r.amount, isVariable: r.isVariable,
                                isAutomatic: r.isAutomatic, frequencyRaw: r.frequencyRaw, startDate: r.startDate,
                                monthsInterval: r.monthsInterval, endDate: r.endDate, paymentLimit: r.paymentLimit,
                                includeInEstimate: r.includeInEstimate, remindersOn: r.remindersOn,
                                countsTowardSpending: r.countsTowardSpending, addsTax: r.addsTax, itemName: r.itemName,
                                splitJSON: r.splitJSON, lastPostedThrough: r.lastPostedThrough, createdAt: r.createdAt,
                                deletedAt: r.deletedAt, purgeAfter: r.purgeAfter, budgetID: r.budget?.id,
                                categoryID: r.category?.id, personID: r.person?.id, otherPartyName: r.otherPartyName,
                                transferToID: r.transferTo?.id)
        }
        file.entries = all(Entry.self).map { e in
            BackupEntry(id: e.id, kindRaw: e.kindRaw, amount: e.amount, date: e.date, note: e.note, itemName: e.itemName,
                        countsTowardSpending: e.countsTowardSpending, occurrenceDate: e.occurrenceDate,
                        closesOccurrence: e.closesOccurrence, taxRate: e.taxRate, preTaxAmount: e.preTaxAmount,
                        isEstimate: e.isEstimate, createdAt: e.createdAt, deletedAt: e.deletedAt, purgeAfter: e.purgeAfter,
                        budgetID: e.budget?.id, categoryID: e.category?.id, personID: e.person?.id,
                        recurringItemID: e.recurringItem?.id, otherPartyName: e.otherPartyName,
                        wishlistAllocJSON: e.wishlistAllocJSON, savingsUsed: e.savingsUsed, wishlistItemID: e.wishlistItemID,
                        transferToID: e.transferTo?.id)
        }
        file.wishlist = all(WishlistItem.self).map { w in
            BackupWishlistItem(id: w.id, name: w.name, price: w.price, addsTax: w.addsTax, notes: w.notes, link: w.link,
                               itemName: w.itemName, savingModeRaw: w.savingModeRaw, contribution: w.contribution,
                               targetDate: w.targetDate, paycheckID: w.paycheckID, paused: w.paused, savingStart: w.savingStart,
                               lastSavedThrough: w.lastSavedThrough, goalNotified: w.goalNotified, boughtAt: w.boughtAt,
                               returnEntryID: w.returnEntryID, createdAt: w.createdAt, deletedAt: w.deletedAt,
                               purgeAfter: w.purgeAfter, budgetID: w.budget?.id, categoryID: w.category?.id)
        }
        file.trips = all(ShoppingTrip.self).map { t in
            BackupTrip(id: t.id, startedAt: t.startedAt, endedAt: t.endedAt, createdAt: t.createdAt, deletedAt: t.deletedAt,
                       purgeAfter: t.purgeAfter, budgetID: t.budget?.id, categoryID: t.category?.id)
        }
        file.estimates = all(OccurrenceEstimate.self).map { s in
            BackupEstimate(id: s.id, occurrenceDate: s.occurrenceDate, amount: s.amount, itemID: s.item?.id)
        }
        return file
    }

    static func exportData(_ context: ModelContext) throws -> Data {
        try encoder().encode(makeBackup(context))
    }

    /// Writes a backup to a temporary file named like "Your Budget Backup 2026-10-09.json".
    static func exportFile(_ context: ModelContext) throws -> URL {
        let day = Date().formatted(.iso8601.year().month().day())
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Your Budget Backup \(day).json")
        try exportData(context).write(to: url, options: .atomic)
        return url
    }

    // MARK: Import

    /// Reads and checks a backup without changing anything.
    static func read(_ data: Data) throws -> BackupFile {
        let file: BackupFile
        do {
            file = try decoder().decode(BackupFile.self, from: data)
        } catch {
            throw BackupError.notABackup
        }
        guard file.format == BackupFile.formatName else { throw BackupError.notABackup }
        return file.migrated()
    }

    /// Replaces all data and settings with the backup's contents.
    static func restore(_ file: BackupFile, into context: ModelContext, defaults: UserDefaults = .standard) {
        Store.eraseAll(context)

        if let s = file.settings {
            func set(_ value: Any?, _ key: String) { if let value { defaults.set(value, forKey: key) } }
            set(s.currencySymbol, SettingsKey.currencySymbol)
            set(s.currencyName, SettingsKey.currencyName)
            set(s.messageTemplate, SettingsKey.messageTemplate)
            set(s.overviewWindow, SettingsKey.overviewWindow)
            set(s.notificationsOn, SettingsKey.notificationsOn)
            set(s.featureBills, SettingsKey.featureBills)
            set(s.featureCategoryBudgets, SettingsKey.featureCategoryBudgets)
            set(s.featureMultipleBudgets, SettingsKey.featureMultipleBudgets)
            set(s.featurePeople, SettingsKey.featurePeople)
            set(s.featureTax, SettingsKey.featureTax)
            set(s.taxRate, SettingsKey.taxRate)
            set(s.featureOwed, SettingsKey.featureOwed)
            set(s.accentColor, SettingsKey.accentColor)
            set(s.reminderMinutes, SettingsKey.reminderMinutes)
            set(s.featureWishlist, SettingsKey.featureWishlist)
            set(s.featureTrips, SettingsKey.featureTrips)
            set(s.featureStreaks, SettingsKey.featureStreaks)
            set(s.streakExcludedCategories, SettingsKey.streakExcludedCategories)
            set(s.streakExcludedItems, SettingsKey.streakExcludedItems)
            set(s.streakExcludedBudgets, SettingsKey.streakExcludedBudgets)
            set(s.featureSpendingAlerts, SettingsKey.featureSpendingAlerts)
            set(s.spendingAlertPercent, SettingsKey.spendingAlertPercent)
        }

        var budgets: [UUID: Budget] = [:]
        for r in file.budgets ?? [] {
            let b = Budget(name: r.name ?? "My Budget", type: BudgetType(rawValue: r.typeRaw ?? "") ?? .basic, amount: r.amount ?? 0)
            b.id = r.id
            b.colorIndex = r.colorIndex ?? 0
            b.periodKindRaw = r.periodKindRaw ?? PeriodKind.monthly.rawValue
            b.weekday = r.weekday ?? 1
            b.anchor = r.anchor ?? Date()
            b.monthlyRuleRaw = r.monthlyRuleRaw ?? MonthlyRule.dayOfMonth.rawValue
            b.dayOfMonth = r.dayOfMonth ?? 1
            b.ordinal = r.ordinal ?? 1
            b.customCount = r.customCount ?? 2
            b.customUnitRaw = r.customUnitRaw ?? CustomUnit.weeks.rawValue
            b.rollover = r.rollover ?? false
            b.rolloverStart = r.rolloverStart
            b.rolloverKept = r.rolloverKept ?? 0
            b.rolloverKeptFrom = r.rolloverKeptFrom
            b.sortOrder = r.sortOrder ?? 0
            b.createdAt = r.createdAt ?? Date()
            b.deletedAt = r.deletedAt
            b.purgeAfter = r.purgeAfter
            context.insert(b)
            budgets[r.id] = b
        }

        var categories: [UUID: Category] = [:]
        for r in file.categories ?? [] {
            let c = Category(name: r.name ?? "Category", colorIndex: r.colorIndex ?? 0, icon: r.icon ?? "tag.fill", sortOrder: r.sortOrder ?? 0)
            c.id = r.id
            c.deletedAt = r.deletedAt
            c.purgeAfter = r.purgeAfter
            context.insert(c)
            categories[r.id] = c
        }

        for r in file.categoryItems ?? [] {
            let i = CategoryItem(name: r.name ?? "", sortOrder: r.sortOrder ?? 0)
            i.id = r.id
            i.deletedAt = r.deletedAt
            i.purgeAfter = r.purgeAfter
            i.category = r.categoryID.flatMap { categories[$0] }
            context.insert(i)
        }

        for r in file.categoryLimits ?? [] {
            guard let budget = r.budgetID.flatMap({ budgets[$0] }), let category = r.categoryID.flatMap({ categories[$0] }) else { continue }
            let l = CategoryLimit(amount: r.amount ?? 0, budget: budget, category: category)
            l.id = r.id
            l.rollover = r.rollover ?? false
            l.rolloverStart = r.rolloverStart
            l.rolloverKept = r.rolloverKept ?? 0
            l.rolloverKeptFrom = r.rolloverKeptFrom
            context.insert(l)
        }

        var people: [UUID: Person] = [:]
        for r in file.people ?? [] {
            let p = Person(firstName: r.firstName ?? "", phone: r.phone ?? "")
            p.id = r.id
            p.createdAt = r.createdAt ?? Date()
            p.deletedAt = r.deletedAt
            p.purgeAfter = r.purgeAfter
            context.insert(p)
            people[r.id] = p
        }

        var items: [UUID: RecurringItem] = [:]
        for r in file.recurringItems ?? [] {
            let item = RecurringItem(kind: EntryKind(rawValue: r.kindRaw ?? "") ?? .expense, name: r.name ?? "",
                                     amount: r.amount ?? 0, budget: r.budgetID.flatMap { budgets[$0] })
            item.id = r.id
            item.isVariable = r.isVariable ?? false
            item.isAutomatic = r.isAutomatic ?? true
            item.frequencyRaw = r.frequencyRaw ?? Frequency.monthly.rawValue
            item.startDate = r.startDate ?? Date()
            item.monthsInterval = r.monthsInterval ?? 3
            item.endDate = r.endDate
            item.paymentLimit = r.paymentLimit ?? 0
            item.includeInEstimate = r.includeInEstimate ?? true
            item.remindersOn = r.remindersOn ?? true
            item.countsTowardSpending = r.countsTowardSpending ?? true
            item.addsTax = r.addsTax ?? false
            item.itemName = r.itemName
            item.splitJSON = r.splitJSON ?? ""
            item.lastPostedThrough = r.lastPostedThrough
            item.createdAt = r.createdAt ?? Date()
            item.deletedAt = r.deletedAt
            item.purgeAfter = r.purgeAfter
            item.category = r.categoryID.flatMap { categories[$0] }
            item.person = r.personID.flatMap { people[$0] }
            item.otherPartyName = r.otherPartyName
            item.transferTo = r.transferToID.flatMap { budgets[$0] }
            context.insert(item)
            items[r.id] = item
        }

        for r in file.entries ?? [] {
            let e = Entry(kind: EntryKind(rawValue: r.kindRaw ?? "") ?? .expense, amount: r.amount ?? 0,
                          date: r.date ?? Date(), budget: r.budgetID.flatMap { budgets[$0] })
            e.id = r.id
            e.note = r.note ?? ""
            e.itemName = r.itemName
            e.countsTowardSpending = r.countsTowardSpending ?? true
            e.occurrenceDate = r.occurrenceDate
            e.closesOccurrence = r.closesOccurrence ?? true
            e.taxRate = r.taxRate ?? 0
            e.preTaxAmount = r.preTaxAmount ?? 0
            e.isEstimate = r.isEstimate ?? false
            e.createdAt = r.createdAt ?? Date()
            e.deletedAt = r.deletedAt
            e.purgeAfter = r.purgeAfter
            e.category = r.categoryID.flatMap { categories[$0] }
            e.person = r.personID.flatMap { people[$0] }
            e.recurringItem = r.recurringItemID.flatMap { items[$0] }
            e.otherPartyName = r.otherPartyName
            e.wishlistAllocJSON = r.wishlistAllocJSON ?? ""
            e.savingsUsed = r.savingsUsed ?? 0
            e.wishlistItemID = r.wishlistItemID
            e.transferTo = r.transferToID.flatMap { budgets[$0] }
            context.insert(e)
        }

        for r in file.wishlist ?? [] {
            let w = WishlistItem(name: r.name ?? "", price: r.price ?? 0, budget: r.budgetID.flatMap { budgets[$0] })
            w.id = r.id
            w.addsTax = r.addsTax ?? false
            w.notes = r.notes ?? ""
            w.link = r.link ?? ""
            w.itemName = r.itemName
            w.savingModeRaw = r.savingModeRaw ?? SavingMode.off.rawValue
            w.contribution = r.contribution ?? 0
            w.targetDate = r.targetDate
            w.paycheckID = r.paycheckID
            w.paused = r.paused ?? false
            w.savingStart = r.savingStart ?? Date()
            w.lastSavedThrough = r.lastSavedThrough
            w.goalNotified = r.goalNotified ?? false
            w.boughtAt = r.boughtAt
            w.returnEntryID = r.returnEntryID
            w.createdAt = r.createdAt ?? Date()
            w.deletedAt = r.deletedAt
            w.purgeAfter = r.purgeAfter
            w.category = r.categoryID.flatMap { categories[$0] }
            context.insert(w)
        }

        for r in file.trips ?? [] {
            guard let budget = r.budgetID.flatMap({ budgets[$0] }) else { continue }
            let t = ShoppingTrip(budget: budget, category: r.categoryID.flatMap { categories[$0] }, startedAt: r.startedAt ?? Date())
            t.id = r.id
            // A trip that was running when the backup was made is restored as finished.
            t.endedAt = r.endedAt ?? r.startedAt ?? Date()
            t.createdAt = r.createdAt ?? Date()
            t.deletedAt = r.deletedAt
            t.purgeAfter = r.purgeAfter
            context.insert(t)
        }

        for r in file.estimates ?? [] {
            guard let item = r.itemID.flatMap({ items[$0] }) else { continue }
            let s = OccurrenceEstimate(item: item, occurrenceDate: r.occurrenceDate ?? Date(), amount: r.amount ?? 0)
            s.id = r.id
            context.insert(s)
        }

        try? context.save()
        // Every version so far exports categories; this only guards against a hand-edited file.
        if file.categories == nil { Store.seedCategoriesIfNeeded(context) }
        defaults.set(true, forKey: SettingsKey.hasOnboarded)
        Store.refresh(context)
    }
}

// MARK: - Safety copies

/// A backup of what was in the app just before an import replaced it.
struct SafetyCopy: Identifiable {
    let url: URL
    let savedAt: Date
    var id: URL { url }

    var expiresAt: Date { savedAt.addingTimeInterval(SafetyCopies.keepFor) }
}

/// Before an import replaces the data, the old data is saved as a small backup file so it can be
/// brought back from Recently Deleted. Files live in Application Support (outside the database, so they
/// survive the import), are kept for 30 days, and at most `maxCopies` are kept.
enum SafetyCopies {
    static let keepFor: TimeInterval = 30 * 24 * 3600
    static let maxCopies = 3

    static var directory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Before Import", isDirectory: true)
    }

    /// True when there's nothing worth keeping (a fresh install has only the starting categories).
    static func isBlank(_ context: ModelContext) -> Bool {
        let counts = [
            (try? context.fetchCount(FetchDescriptor<Budget>())) ?? 0,
            (try? context.fetchCount(FetchDescriptor<Entry>())) ?? 0,
            (try? context.fetchCount(FetchDescriptor<RecurringItem>())) ?? 0,
            (try? context.fetchCount(FetchDescriptor<Person>())) ?? 0,
            (try? context.fetchCount(FetchDescriptor<WishlistItem>())) ?? 0,
        ]
        return counts.allSatisfy { $0 == 0 }
    }

    /// Saves the current data, unless it's blank. Returns the new copy.
    @discardableResult
    static func save(_ context: ModelContext, in dir: URL = directory, now: Date = .now) throws -> SafetyCopy? {
        guard !isBlank(context) else { return nil }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("before-import-\(Int(now.timeIntervalSince1970 * 1000)).json")
        try Backup.exportData(context).write(to: url, options: [.atomic, .completeFileProtection])
        purge(in: dir, now: now)
        return SafetyCopy(url: url, savedAt: now)
    }

    /// Newest first.
    static func list(in dir: URL = directory) -> [SafetyCopy] {
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        return files.compactMap { url -> SafetyCopy? in
            let name = url.deletingPathExtension().lastPathComponent
            guard url.pathExtension == "json", name.hasPrefix("before-import-"),
                  let millis = Double(name.dropFirst("before-import-".count)) else { return nil }
            return SafetyCopy(url: url, savedAt: Date(timeIntervalSince1970: millis / 1000))
        }
        .sorted { $0.savedAt > $1.savedAt }
    }

    /// Removes copies older than 30 days, and any beyond the newest `maxCopies`.
    static func purge(in dir: URL = directory, now: Date = .now) {
        for (index, copy) in list(in: dir).enumerated() where index >= maxCopies || copy.expiresAt <= now {
            try? FileManager.default.removeItem(at: copy.url)
        }
    }

    static func delete(_ copy: SafetyCopy) {
        try? FileManager.default.removeItem(at: copy.url)
    }

    static func deleteAll(in dir: URL = directory) {
        try? FileManager.default.removeItem(at: dir)
    }

    static func read(_ copy: SafetyCopy) throws -> BackupFile {
        try Backup.read(Data(contentsOf: copy.url))
    }
}

extension Backup {
    /// Restores a backup, first keeping a safety copy of the current data in Recently Deleted.
    static func restoreKeepingSafetyCopy(_ file: BackupFile, into context: ModelContext, defaults: UserDefaults = .standard) {
        _ = try? SafetyCopies.save(context)
        restore(file, into: context, defaults: defaults)
    }
}
