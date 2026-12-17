import Foundation
import Observation
import SwiftData

/// One shared, up-to-date set of numbers for every screen. Fetching every entry from the database is
/// the slowest thing the app does, so it happens once after each save (instead of once per screen),
/// and all screens read the same `ledger`, including its remembered results.
@MainActor
@Observable
final class LedgerStore {
    static let shared = LedgerStore()

    private(set) var ledger: Ledger

    @ObservationIgnored private var reloadPending = false
    @ObservationIgnored private var observer: NSObjectProtocol?
    @ObservationIgnored private var timer: Timer?

    private init() {
        ledger = Store.ledger(AppData.container.mainContext)
        // Several saves in a row (a change, then posting what came due) are combined into one reload.
        observer = NotificationCenter.default.addObserver(forName: ModelContext.didSave, object: nil, queue: nil) { _ in
            MainActor.assumeIsolated { LedgerStore.shared.scheduleReload() }
        }
        // "Today" moves on even when nothing is saved (a new day, a period ending), so refresh now and then.
        timer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { _ in
            MainActor.assumeIsolated { LedgerStore.shared.reload() }
        }
    }

    func scheduleReload() {
        guard !reloadPending else { return }
        reloadPending = true
        DispatchQueue.main.async {
            self.reloadPending = false
            self.reload()
        }
    }

    func reload() {
        ledger = Store.ledger(AppData.container.mainContext)
    }
}
