import CloudKit
import CoreData
import SwiftData
import SwiftUI

/// iCloud sync: the database is mirrored to the user's private iCloud database, so it's kept safe and the same on
/// every device. Settings sync separately (see `SettingsSync`). Changes made on another device arrive in the
/// background, and the app's numbers, notifications and widgets are refreshed when they do.
@MainActor
enum CloudSync {
    static let containerID = "iCloud.com.example.YourBudget"

    /// On unless the user turned it off. Takes effect the next time the app opens (the database is opened once).
    static var isOn: Bool {
        UserDefaults.standard.object(forKey: SettingsKey.iCloudSync) as? Bool ?? true
    }

    /// Whether this launch actually opened the database with iCloud (it falls back to on-device if it can't).
    private(set) static var activeThisLaunch = false
    private(set) static var startProblem: String?

    /// Opens the database, with iCloud when it's on. If iCloud can't be set up, the app still opens with the same
    /// data on the device, so nothing is ever locked away.
    static func makeContainer(_ schema: Schema, inMemory: Bool) throws -> ModelContainer {
        let wantsCloud = !inMemory && isOn
        #if DEBUG
        if wantsCloud { initializeSchemaIfRequested() }
        #endif
        if wantsCloud {
            do {
                let config = ModelConfiguration(schema: schema, cloudKitDatabase: .private(containerID))
                let container = try ModelContainer(for: schema, configurations: config)
                activeThisLaunch = true
                return container
            } catch {
                startProblem = error.localizedDescription
            }
        }
        let local = ModelConfiguration(schema: schema, isStoredInMemoryOnly: inMemory, cloudKitDatabase: .none)
        return try ModelContainer(for: schema, configurations: local)
    }

    #if DEBUG
    /// Release prep, once, on a real iPhone signed in to iCloud: launch with `-initCloudSchema` to create every record
    /// type in iCloud's Development environment (normally a type only appears once data of that kind syncs). Then
    /// deploy the schema to Production in the CloudKit Console. Uses a throwaway database, so real data isn't touched.
    /// Apple's documented approach for SwiftData.
    private static func initializeSchemaIfRequested() {
        guard ProcessInfo.processInfo.arguments.contains("-initCloudSchema") else { return }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("SchemaSetup-\(UUID().uuidString).store")
        let description = NSPersistentStoreDescription(url: url)
        description.cloudKitContainerOptions = NSPersistentCloudKitContainerOptions(containerIdentifier: containerID)
        description.shouldAddStoreAsynchronously = false
        guard let model = NSManagedObjectModel.makeManagedObjectModel(for: [
            Budget.self, Entry.self, Category.self, CategoryItem.self, CategoryLimit.self, Person.self,
            RecurringItem.self, OccurrenceEstimate.self, WishlistItem.self, ShoppingTrip.self,
        ]) else { return }
        let container = NSPersistentCloudKitContainer(name: "SchemaSetup", managedObjectModel: model)
        container.persistentStoreDescriptions = [description]
        var loadError: Error?
        container.loadPersistentStores { _, error in loadError = error }
        var result = "Schema created in iCloud (Development). Now deploy it to Production in the CloudKit Console."
        if let loadError {
            result = "Couldn't open the setup database: \(loadError.localizedDescription)"
        } else {
            do {
                try container.initializeCloudKitSchema()
            } catch {
                let underlying = (error as NSError).userInfo[NSUnderlyingErrorKey].map { " (\($0))" } ?? ""
                result = "Couldn't create the schema: \(error.localizedDescription)\(underlying) Make sure this iPhone is signed in to iCloud and online, then try again."
            }
            for store in container.persistentStoreCoordinator.persistentStores {
                try? container.persistentStoreCoordinator.remove(store)
            }
        }
        try? FileManager.default.removeItem(at: url)
        schemaSetupResult = result
        print("[iCloud schema] \(result)")
    }

    /// Shown on Home after `-initCloudSchema` runs, so the result can be read on the phone.
    static var schemaSetupResult: String?
    #endif

    private static var observers: [NSObjectProtocol] = []
    private static var refreshPending = false

    /// Watches for changes downloaded from iCloud. Only finished downloads count: reacting to the app's own uploads
    /// would refresh, save and upload again, round and round.
    static func startObserving(_ context: ModelContext) {
        guard activeThisLaunch, observers.isEmpty else { return }
        observers = [NotificationCenter.default.addObserver(
            forName: NSPersistentCloudKitContainer.eventChangedNotification, object: nil, queue: .main
        ) { note in
            guard let event = note.userInfo?[NSPersistentCloudKitContainer.eventNotificationUserInfoKey] as? NSPersistentCloudKitContainer.Event,
                  event.type == .import, event.endDate != nil, event.succeeded else { return }
            MainActor.assumeIsolated { scheduleRefresh(context) }
        }]
    }

    /// Many changes can arrive at once, so they're handled together a moment later.
    private static func scheduleRefresh(_ context: ModelContext) {
        guard !refreshPending else { return }
        refreshPending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            refreshPending = false
            // Rows cached from before the download would show old numbers.
            LedgerRowCache.shared.removeAll()
            Store.refresh(context)
            LedgerStore.shared.reload()
        }
    }

    enum AccountState { case available, noAccount, unavailable(String) }

    static func accountState() async -> AccountState {
        do {
            switch try await CKContainer(identifier: containerID).accountStatus() {
            case .available: return .available
            case .noAccount: return .noAccount
            case .restricted: return .unavailable("iCloud is restricted on this iPhone (for example by Screen Time).")
            case .temporarilyUnavailable: return .unavailable("iCloud is temporarily unavailable. Check iPhone Settings → your name.")
            default: return .unavailable("iCloud isn't available right now.")
            }
        } catch {
            return .unavailable(error.localizedDescription)
        }
    }
}

/// Settings (accent color, which features are on, tax rate, streak exclusions and so on) sync through iCloud
/// key-value storage, so a new device is set up the same way. The same settings a backup includes.
@MainActor
enum SettingsSync {
    static let keys = [
        SettingsKey.currencySymbol, SettingsKey.currencyName, SettingsKey.messageTemplate, SettingsKey.overviewWindow,
        SettingsKey.notificationsOn, SettingsKey.featureBills, SettingsKey.featureCategoryBudgets,
        SettingsKey.featureMultipleBudgets, SettingsKey.featurePeople, SettingsKey.featureTax, SettingsKey.taxRate,
        SettingsKey.featureOwed, SettingsKey.accentColor, SettingsKey.reminderMinutes, SettingsKey.featureWishlist,
        SettingsKey.featureTrips, SettingsKey.featureStreaks, SettingsKey.streakExcludedCategories,
        SettingsKey.streakExcludedItems, SettingsKey.streakExcludedBudgets, SettingsKey.featureSpendingAlerts,
        SettingsKey.spendingAlertPercent,
    ]

    private static var observers: [NSObjectProtocol] = []
    private static var applying = false

    static func start() {
        guard CloudSync.isOn, observers.isEmpty else { return }
        let cloud = NSUbiquitousKeyValueStore.default
        cloud.synchronize()
        // iCloud is the source of truth for settings it already has; anything else is sent up.
        pull(keys)
        push()
        observers.append(NotificationCenter.default.addObserver(
            forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification, object: cloud, queue: .main
        ) { note in
            let changed = note.userInfo?[NSUbiquitousKeyValueStoreChangedKeysKey] as? [String] ?? keys
            MainActor.assumeIsolated { pull(changed.filter(keys.contains)) }
        })
        observers.append(NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { if !applying { push() } }
        })
    }

    private static func pull(_ list: [String]) {
        let cloud = NSUbiquitousKeyValueStore.default
        applying = true
        defer { applying = false }
        for key in list {
            guard let value = cloud.object(forKey: key) else { continue }
            if !((UserDefaults.standard.object(forKey: key) as? NSObject)?.isEqual(value) ?? false) {
                UserDefaults.standard.set(value, forKey: key)
            }
        }
    }

    private static func push() {
        let cloud = NSUbiquitousKeyValueStore.default
        for key in keys {
            guard let value = UserDefaults.standard.object(forKey: key) else { continue }
            if !((cloud.object(forKey: key) as? NSObject)?.isEqual(value) ?? false) {
                cloud.set(value, forKey: key)
            }
        }
    }
}
