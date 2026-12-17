import Foundation
import SwiftData
import WatchConnectivity

/// The iPhone side of the Apple Watch app. After every change it sends the watch the same summary the widgets
/// use (plus categories for logging), and it adds purchases logged on the watch with the same rules as Siri and
/// Shortcuts (`Store.logSpending`). The watch has no database of its own, so this works with iCloud sync on or off.
@MainActor
final class WatchSync: NSObject {
    static let shared = WatchSync()

    private var context: ModelContext?
    /// The last summary sent (without its time stamp), so an unchanged one isn't sent again.
    private var lastSent: Data?
    /// What the complications show, so the limited complication updates are only spent on real changes.
    private var lastFaceKey: String?
    private static let receivedKey = "watchReceivedLogIDs"

    /// Call at launch (including background launches, which is how purchases from the watch arrive).
    static func start(_ context: ModelContext) {
        shared.context = context
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = shared
        WCSession.default.activate()
    }

    static func update(_ context: ModelContext, snapshot: WidgetSnapshot) {
        shared.push(snapshot: snapshot, context: context)
    }

    private var session: WCSession? {
        guard WCSession.isSupported() else { return nil }
        let session = WCSession.default
        guard session.activationState == .activated, session.isPaired, session.isWatchAppInstalled else { return nil }
        return session
    }

    private func push(snapshot: WidgetSnapshot, context: ModelContext) {
        guard let session else { return }
        let payload = makeContext(snapshot: snapshot, context: context)
        var stale = payload
        stale.snapshot.updatedAt = .distantPast
        let comparable = WatchPayload.encode(stale)
        guard comparable != lastSent, let data = WatchPayload.encode(payload) else { return }
        do {
            try session.updateApplicationContext([WatchPayload.contextKey: data])
            lastSent = comparable
        } catch {
            return
        }
        // A complication on the watch face can be woken a limited number of times a day, so only when what it
        // shows (money left or the streak) has changed.
        let faceKey = ([snapshot.overview] + snapshot.budgets)
            .map { "\($0.id):\(($0.periods.first?.remaining ?? 0).rounded())" }.joined(separator: ",")
            + "|\(snapshot.streakCleanFrom?.timeIntervalSince1970 ?? 0)"
        if session.isComplicationEnabled, faceKey != lastFaceKey, session.remainingComplicationUserInfoTransfers > 0 {
            session.transferCurrentComplicationUserInfo([WatchPayload.contextKey: data])
            lastFaceKey = faceKey
        }
    }

    private func makeContext(snapshot: WidgetSnapshot, context: ModelContext) -> WatchPayload.Context {
        // Most-used categories and items (over the last 90 days) come first on the watch.
        let since = Calendar.current.date(byAdding: .day, value: -90, to: .now) ?? .distantPast
        let entries = (try? context.fetch(FetchDescriptor<Entry>(predicate: #Predicate { $0.date >= since }))) ?? []
        var categoryUse: [UUID: Int] = [:]
        var itemUse: [String: Int] = [:]
        for entry in entries where entry.isExpense && !entry.isTrashed {
            guard let category = entry.category else { continue }
            categoryUse[category.id, default: 0] += 1
            if let item = entry.itemName { itemUse["\(category.id)|\(item)", default: 0] += 1 }
        }
        let categories = IntentData.categories().enumerated()
            .sorted { (categoryUse[$1.element.id] ?? 0, $1.offset) < (categoryUse[$0.element.id] ?? 0, $0.offset) }
            .map(\.element)
            .map { category in
                let hex = Palette.hex(category.colorIndex)
                let items = category.activeItems.enumerated()
                    .sorted {
                        (itemUse["\(category.id)|\($1.element.name)"] ?? 0, $1.offset)
                            < (itemUse["\(category.id)|\($0.element.name)"] ?? 0, $0.offset)
                    }
                    .map { WatchPayload.SpendingItem(id: $0.element.id, name: $0.element.name) }
                return WatchPayload.SpendingCategory(id: category.id, name: category.name, icon: category.icon,
                                                     light: hex.light, dark: hex.dark, items: items)
            }
        let taxOn = UserDefaults.standard.bool(forKey: SettingsKey.featureTax)
        return WatchPayload.Context(
            snapshot: snapshot, currencySymbol: Money.symbol, taxRate: taxOn ? Tax.rate : 0,
            categories: categories, receivedLogIDs: received
        )
    }

    // MARK: - Purchases from the watch

    /// Ids of purchases (and undos) from the watch already handled, newest last.
    private var received: [UUID] {
        get { (UserDefaults.standard.stringArray(forKey: Self.receivedKey) ?? []).compactMap(UUID.init) }
        set { UserDefaults.standard.set(newValue.suffix(100).map(\.uuidString), forKey: Self.receivedKey) }
    }

    fileprivate func receive(_ message: [String: Any]) {
        guard let context else { return }
        if let log = WatchPayload.decode(WatchPayload.Log.self, from: message[WatchPayload.logKey]) {
            add(log, context: context)
        } else if let id = WatchPayload.decode(UUID.self, from: message[WatchPayload.undoKey]) {
            undo(id, context: context)
        }
    }

    private func add(_ log: WatchPayload.Log, context: ModelContext) {
        // Sent twice (it was retried, or undone before it arrived): only handle it once.
        guard !received.contains(log.id), entry(log.id, context: context) == nil, log.amount > 0 else { return }
        let budgets = IntentData.budgets()
        guard let budget = budgets.first(where: { $0.id == log.budgetID }) ?? budgets.first else { return }
        let category = IntentData.categories().first { $0.id == log.categoryID }
        let item = category?.activeItems.first { $0.id == log.itemID }
        Store.logSpending(log.amount, addTax: log.addTax, category: category, item: item, budget: budget,
                          date: log.date, id: log.id, context: context)
        received.append(log.id)
        lastSent = nil
        Store.save(context)
        Store.flushFollowUps(context)
    }

    /// Undo on the watch moves the purchase to Recently Deleted, like deleting it in the app.
    private func undo(_ id: UUID, context: ModelContext) {
        if !received.contains(id) { received.append(id) }
        lastSent = nil
        if let entry = entry(id, context: context), !entry.isTrashed {
            Store.trash(entry)
            Store.save(context)
            Store.flushFollowUps(context)
        } else {
            Store.refresh(context)
            Store.flushFollowUps(context)
        }
    }

    private func entry(_ id: UUID, context: ModelContext) -> Entry? {
        var descriptor = FetchDescriptor<Entry>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }

    /// Sends the latest summary now (after activation, or when the watch app is installed).
    fileprivate func resend() {
        lastSent = nil
        lastFaceKey = nil
        guard let context else { return }
        Store.refresh(context)
        Store.flushFollowUps(context)
    }
}

extension WatchSync: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        Task { @MainActor in WatchSync.shared.resend() }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        // Switched to a different watch.
        session.activate()
    }

    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in WatchSync.shared.resend() }
    }

    /// The watch sends purchases as messages when the iPhone is nearby (this wakes the app in the background)...
    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any],
                             replyHandler: @escaping ([String: Any]) -> Void) {
        let info = message.compactMapValues { $0 as? Data }
        Task { @MainActor in
            WatchSync.shared.receive(info)
            replyHandler([:])
        }
    }

    /// ...and as transfers otherwise, which arrive the next time the app runs.
    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        let info = userInfo.compactMapValues { $0 as? Data }
        Task { @MainActor in WatchSync.shared.receive(info) }
    }
}
