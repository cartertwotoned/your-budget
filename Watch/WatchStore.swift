import Foundation
import Observation
import SwiftUI
import WatchConnectivity
import WidgetKit

/// The watch side of the iPhone connection. Shows the iPhone's latest numbers, minus any purchases logged here
/// that the iPhone hasn't added yet, so logging feels instant even when the iPhone is out of range.
@MainActor
@Observable
final class WatchStore: NSObject {
    static let shared = WatchStore()

    private(set) var context: WatchPayload.Context?
    /// Purchases logged here that the iPhone hasn't added yet, oldest first.
    private(set) var pending: [WatchPayload.Log] = []
    /// The budget (or the overview) shown on the main screen and on the complications.
    var chosenCardID: String? {
        didSet {
            defaults.set(chosenCardID, forKey: Self.chosenKey)
            publish()
        }
    }
    /// Whether the iPhone is in range right now.
    private(set) var phoneReachable = false

    @ObservationIgnored private let defaults = WidgetShared.defaults ?? .standard
    private static let contextKey = "watch.context"
    private static let pendingKey = "watch.pending"
    private static let chosenKey = "watch.chosenCard"

    override init() {
        super.init()
        context = WatchPayload.decode(WatchPayload.Context.self, from: defaults.data(forKey: Self.contextKey))
        pending = WatchPayload.decode([WatchPayload.Log].self, from: defaults.data(forKey: Self.pendingKey)) ?? []
        chosenCardID = defaults.string(forKey: Self.chosenKey)
        #if DEBUG
        if WatchDebug.isDemo {
            context = WatchDebug.demoContext
            pending = WatchDebug.demoPending
            return
        }
        #endif
        if WCSession.isSupported() {
            WCSession.default.delegate = self
            WCSession.default.activate()
        }
    }

    // MARK: - What's shown

    var snapshot: WidgetSnapshot? { context?.snapshot }
    var symbol: String { context?.currencySymbol ?? "$" }
    var taxRate: Double { context?.taxRate ?? 0 }
    var categories: [WatchPayload.SpendingCategory] { context?.categories ?? [] }
    var accent: Color { WidgetShared.hex(snapshot?.accent[1] ?? 0x6CC596) }
    var hasBudget: Bool { !(snapshot?.budgets.isEmpty ?? true) }

    func money(_ value: Double) -> String { WatchMoney.format(value, symbol: symbol) }
    func compact(_ value: Double) -> String { WatchMoney.compact(value, symbol: symbol) }

    /// The overview (when there's more than one budget) and each budget.
    var cards: [WidgetSnapshot.Card] {
        guard let snapshot else { return [] }
        return (snapshot.multipleBudgets ? [snapshot.overview] : []) + snapshot.budgets
    }

    var card: WidgetSnapshot.Card? {
        guard let snapshot, hasBudget else { return nil }
        return snapshot.card(chosenCardID)
    }

    /// New purchases go to the budget on the main screen, or the first budget when it shows the overview.
    var defaultBudget: WidgetSnapshot.Card? {
        guard let snapshot else { return nil }
        return snapshot.budgets.first { $0.id == card?.id } ?? snapshot.budgets.first
    }

    struct Numbers {
        var available: Double
        var spent: Double
        var remaining: Double { available - spent }
        var isOver: Bool { spent > available + 0.004 }
        /// Share left, for the ring.
        var fractionLeft: Double { available > 0 ? min(1, max(0, remaining / available)) : 0 }
    }

    /// A card's current period, with purchases still waiting for the iPhone counted.
    func numbers(_ card: WidgetSnapshot.Card, at date: Date = .now) -> Numbers? {
        guard let period = card.period(at: date) else { return nil }
        let waiting = pending
            .filter { counts($0, toward: card) && period.start <= $0.date && $0.date < period.end }
            .reduce(0) { $0 + $1.total }
        return Numbers(available: period.available, spent: period.spent + waiting)
    }

    private func counts(_ log: WatchPayload.Log, toward card: WidgetSnapshot.Card) -> Bool {
        if card.id == WidgetShared.overviewID { return true }
        let budgetID = log.budgetID?.uuidString ?? snapshot?.budgets.first?.id
        return budgetID == card.id
    }

    /// "$284 left in Groceries" or "$12 over in Groceries", for after logging.
    func leftText(in card: WidgetSnapshot.Card) -> String? {
        guard let numbers = numbers(card) else { return nil }
        return numbers.isOver
            ? "\(money(-numbers.remaining)) over in \(card.name)"
            : "\(money(numbers.remaining)) left in \(card.name)"
    }

    // MARK: - Logging

    @discardableResult
    func log(amount: Double, addTax: Bool, category: WatchPayload.SpendingCategory?, item: WatchPayload.SpendingItem?,
             budgetID: String?) -> WatchPayload.Log {
        let log = WatchPayload.Log(
            id: UUID(), date: .now, amount: amount, addTax: addTax && taxRate > 0, taxRate: taxRate,
            categoryID: category?.id, itemID: item?.id, budgetID: budgetID.flatMap(UUID.init),
            label: item?.name ?? category?.name ?? "Other", icon: category?.icon ?? "ellipsis.circle.fill",
            dark: category?.dark ?? 0x7A7A7A
        )
        pending.append(log)
        savePending()
        send([WatchPayload.logKey: WatchPayload.encode(log)])
        publish()
        return log
    }

    func undo(_ log: WatchPayload.Log) {
        pending.removeAll { $0.id == log.id }
        savePending()
        // Cancel it if it hasn't left the watch yet, and tell the iPhone in case it has.
        #if DEBUG
        if WatchDebug.isDemo { publish(); return }
        #endif
        for transfer in WCSession.default.outstandingUserInfoTransfers
        where WatchPayload.decode(WatchPayload.Log.self, from: transfer.userInfo[WatchPayload.logKey])?.id == log.id {
            transfer.cancel()
        }
        send([WatchPayload.undoKey: WatchPayload.encode(log.id)])
        publish()
    }

    /// Sends straight away when the iPhone is in range (this wakes the iPhone app), otherwise queues it for
    /// when the iPhone is back. The iPhone ignores anything it already has, so sending twice is safe.
    private func send(_ message: [String: Data?]) {
        let message = message.compactMapValues { $0 }
        #if DEBUG
        if WatchDebug.isDemo { return }
        #endif
        let session = WCSession.default
        guard WCSession.isSupported(), session.activationState == .activated else { return }
        if session.isReachable {
            session.sendMessage(message, replyHandler: { _ in }, errorHandler: { _ in
                WCSession.default.transferUserInfo(message)
            })
        } else {
            session.transferUserInfo(message)
        }
    }

    /// Sends anything still waiting once the iPhone is back in range.
    func retryPending() {
        let session = WCSession.default
        guard WCSession.isSupported(), session.activationState == .activated, session.isReachable else { return }
        for log in pending {
            session.sendMessage([WatchPayload.logKey: WatchPayload.encode(log) ?? Data()], replyHandler: { _ in },
                                errorHandler: { _ in })
        }
    }

    func becameActive() {
        phoneReachable = WCSession.isSupported() && WCSession.default.isReachable
        retryPending()
        publish()
    }

    // MARK: - Saving and complications

    private func savePending() {
        defaults.set(WatchPayload.encode(pending), forKey: Self.pendingKey)
    }

    fileprivate func apply(_ newContext: WatchPayload.Context) {
        context = newContext
        defaults.set(WatchPayload.encode(newContext), forKey: Self.contextKey)
        let handled = Set(newContext.receivedLogIDs)
        pending.removeAll { handled.contains($0.id) }
        savePending()
        publish()
    }

    fileprivate func reachabilityChanged(_ reachable: Bool) {
        phoneReachable = reachable
        if reachable { retryPending() }
    }

    /// Saves what the complications show and redraws them when it changed.
    func publish() {
        guard let snapshot, let card else { return }
        let periods = card.periods.map { period in
            let waiting = pending.filter { counts($0, toward: card) && period.start <= $0.date && $0.date < period.end }
                .reduce(0) { $0 + $1.total }
            return WatchFace.Period(start: period.start, end: period.end, available: period.available,
                                    remaining: period.remaining - waiting)
        }
        let face = WatchFace(name: card.name, periods: periods, streaksOn: snapshot.streaksOn,
                             streakCleanFrom: snapshot.streakCleanFrom, longestStreak: snapshot.longestStreak,
                             accent: snapshot.accent[1])
        guard face != WatchFace.load() else { return }
        WidgetShared.defaults?.set(WatchPayload.encode(face), forKey: WatchFace.key)
        WidgetCenter.shared.reloadAllTimelines()
    }
}

extension WatchStore: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        let data = session.receivedApplicationContext[WatchPayload.contextKey] as? Data
        let reachable = session.isReachable
        Task { @MainActor in
            if let context = WatchPayload.decode(WatchPayload.Context.self, from: data) { WatchStore.shared.apply(context) }
            WatchStore.shared.reachabilityChanged(reachable)
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        let data = applicationContext[WatchPayload.contextKey] as? Data
        Task { @MainActor in
            if let context = WatchPayload.decode(WatchPayload.Context.self, from: data) { WatchStore.shared.apply(context) }
        }
    }

    /// Complication updates from the iPhone (these can wake the watch app in the background).
    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        let data = userInfo[WatchPayload.contextKey] as? Data
        Task { @MainActor in
            if let context = WatchPayload.decode(WatchPayload.Context.self, from: data) { WatchStore.shared.apply(context) }
        }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        let reachable = session.isReachable
        Task { @MainActor in WatchStore.shared.reachabilityChanged(reachable) }
    }
}
