import Foundation
import SwiftData
import UserNotifications

/// Local reminders. Everything is scheduled on the phone; nothing goes through a server.
enum Notifications {
    /// Notifications arrive at the time chosen in Settings → Notification time (9 AM unless changed).
    static let defaultReminderMinutes = 9 * 60
    static var reminderMinutes: Int {
        UserDefaults.standard.object(forKey: SettingsKey.reminderMinutes) as? Int ?? defaultReminderMinutes
    }

    /// The notification time on a given day.
    static func reminderDate(on day: Date) -> Date? {
        let minutes = min(max(reminderMinutes, 0), 24 * 60 - 1)
        return Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: day)
    }

    static func date(fromMinutes minutes: Int) -> Date {
        Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: .now) ?? .now
    }

    static func minutes(from date: Date) -> Int {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (parts.hour ?? 9) * 60 + (parts.minute ?? 0)
    }
    /// The "anything left to check off?" nudge arrives at 6 PM the day before a budget resets.
    static let endOfPeriodHour = 18
    /// iOS allows 64 pending notifications per app; leave room for "Not yet" reminders.
    static let maxScheduled = 56
    static let autoPrefix = "auto-"
    static let snoozePrefix = "snooze-"

    static var enabled: Bool {
        UserDefaults.standard.object(forKey: SettingsKey.notificationsOn) as? Bool ?? true
    }

    @discardableResult
    static func requestPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    /// Replaces all automatically scheduled reminders with a fresh set based on the current data.
    static func reschedule(_ context: ModelContext, now: Date = .now) {
        // The notification center only exists inside a real app bundle (not in command-line tests).
        guard Bundle.main.bundleIdentifier != nil else { return }
        let budgets = (try? context.fetch(FetchDescriptor<Budget>())) ?? []
        let entries = (try? context.fetch(FetchDescriptor<Entry>())) ?? []
        let items = (try? context.fetch(FetchDescriptor<RecurringItem>())) ?? []
        let estimates = (try? context.fetch(FetchDescriptor<OccurrenceEstimate>())) ?? []
        let ledger = Ledger(budgets: budgets, entries: entries, items: items, estimates: estimates, now: now)
        let requests = enabled ? buildRequests(ledger, now: now) : []

        let center = UNUserNotificationCenter.current()
        center.getPendingNotificationRequests { pending in
            let old = pending.map(\.identifier).filter { $0.hasPrefix(autoPrefix) }
            center.removePendingNotificationRequests(withIdentifiers: old)
            for request in requests { center.add(request) }
        }
    }

    static func buildRequests(_ ledger: Ledger, now: Date) -> [UNNotificationRequest] {
        let cal = Calendar.current
        var planned: [(date: Date, id: String, title: String, body: String, itemID: String?)] = []
        let horizon = DateInterval(start: cal.startOfDay(for: now), end: now.addingTimeInterval(45 * 24 * 3600))

        // Due-day reminders for anything that has to be checked off.
        for item in ledger.items where !item.isAutomatic && item.remindersOn && item.frequency.hasDate {
            for date in item.recurrence.occurrences(in: horizon, budgetRule: item.budget?.periodRule) {
                guard ledger.isPending(item, on: date),
                      let fire = reminderDate(on: date),
                      fire > now else { continue }
                let text = reminderText(item, on: date, ledger: ledger)
                planned.append((fire, "\(autoPrefix)\(item.id.uuidString)-\(Int(date.timeIntervalSince1970))", text.title, text.body, item.id.uuidString))
            }
        }

        // Income logged ahead of time: ask for the real amount on the day it's expected.
        for entry in ledger.estimatedIncome where entry.date > now {
            guard let fire = reminderDate(on: entry.date) else { continue }
            planned.append((max(fire, entry.date), "\(autoPrefix)estimate-\(entry.id.uuidString)", "Did \(entry.displayTitle) come in?",
                            "You estimated \(Money.format(entry.amount)). Tap to enter the real amount.", nil))
        }

        // The day before each budget resets, if something is still waiting to be checked off.
        let waiting = ledger.checkOffList()
        for budget in ledger.budgets {
            let count = waiting.filter { $0.item.budget?.id == budget.id }.count
            guard count > 0 else { continue }
            let reset = budget.currentPeriod(now: now).end
            guard let dayBefore = cal.date(byAdding: .day, value: -1, to: reset),
                  let fire = cal.date(bySettingHour: endOfPeriodHour, minute: 0, second: 0, of: dayBefore),
                  fire > now else { continue }
            let things = count == 1 ? "1 item" : "\(count) items"
            planned.append((fire, "\(autoPrefix)period-\(budget.id.uuidString)", "\(budget.name)'s period ends tomorrow",
                            "You have \(things) left to check off. Anything not checked off won't count toward this period.", nil))
        }

        // No-spend streak encouragement: one a day while a streak is going, planned a week ahead
        // assuming nothing else is bought. Any purchase that counts reschedules these right away.
        let streaksOn = UserDefaults.standard.bool(forKey: SettingsKey.featureStreaks)
        if streaksOn {
            let current = ledger.streakSummary(rules: StreakRules.load()).current
            for ahead in 0..<7 {
                guard let day = cal.date(byAdding: .day, value: ahead, to: cal.startOfDay(for: now)),
                      let fire = reminderDate(on: day), fire > now else { continue }
                // If something was bought today (current is 0), tomorrow is day 1 of a new streak.
                let length = streakLength(current: current, daysAhead: ahead)
                guard length >= 2 else { continue }
                let text = streakText(length)
                planned.append((fire, "\(autoPrefix)streak-\(Int(day.timeIntervalSince1970))", text.title, text.body, nil))
            }
        }

        return planned
            .sorted { $0.date < $1.date }
            .prefix(maxScheduled)
            .map { request(id: $0.id, title: $0.title, body: $0.body, at: $0.date, itemID: $0.itemID) }
    }

    static func reminderText(_ item: RecurringItem, on date: Date, ledger: Ledger) -> (title: String, body: String) {
        let amount = Money.format(ledger.expectedAmount(item, on: date))
        let estimate = ledger.estimate(item, on: date)
        if item.isTransfer {
            let to = item.transferTo.map { $0.isTrashed ? "another budget" : $0.name } ?? "another budget"
            return ("Time to move \(amount) to \(to)", "\(item.name). Tap to check it off once you've moved it.")
        }
        if item.isIncome {
            if item.isVariable {
                if let estimate {
                    return ("Log your paycheck", "You estimated \(Money.format(estimate.amount)) for \(item.name). Tap to enter the real amount.")
                }
                return ("Log your paycheck", "It's payday for \(item.name). Tap to enter how much you received.")
            }
            if let name = item.counterpartyName {
                return ("Did \(name) pay \(amount) for \(item.name)?", "Tap to check it off once the money arrives.")
            }
            return ("Did you receive \(item.name)?", "\(amount) is expected today. Tap to check it off.")
        }
        if item.isVariable {
            if let estimate {
                return ("\(item.name) is due", "You estimated \(Money.format(estimate.amount)). Tap to enter the real amount.")
            }
            return ("\(item.name) is due", "Tap to enter how much it was so your budget stays accurate.")
        }
        if let name = item.counterpartyName {
            return ("Did you pay \(name) \(amount)?", "For \(item.name). Tap to check it off once you've paid.")
        }
        return ("Did you pay \(item.name)?", "\(amount) is due today. Tap to check it off.")
    }

    /// How long the streak will be `daysAhead` days from now if nothing that counts is bought.
    static func streakLength(current: Int, daysAhead: Int) -> Int {
        current > 0 ? current + daysAhead : daysAhead
    }

    static func streakText(_ days: Int) -> (title: String, body: String) {
        switch days {
        case 2: return ("You've started a no-spend streak! 🔥", "Two days without unnecessary spending. Skip the extras today and keep it going!")
        case 7: return ("One week without unnecessary spending! 🔥", "That's a 7-day streak. Keep it up!")
        case 14: return ("Two weeks strong! 🔥", "14 days without unnecessary spending. You're building a great habit.")
        case 30: return ("A whole month! 🔥", "30 days without unnecessary spending. That's seriously impressive.")
        case 50, 100, 200, 365: return ("\(days)-day no-spend streak! 🔥", "What a milestone. Keep going!")
        default:
            let lines = [
                "Keep it up! Every impulse buy you skip adds up.",
                "Think twice before any extras today.",
                "You're doing great. Stay focused on what you really need.",
                "Another day, another win for your budget.",
            ]
            return ("Day \(days) of your no-spend streak 🔥", lines[days % lines.count])
        }
    }

    /// "Not yet": ask again tomorrow morning.
    static func snooze(_ occurrence: Occurrence, ledger: Ledger, now: Date = .now) {
        guard enabled else { return }
        let cal = Calendar.current
        guard let tomorrow = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: now)),
              let fire = reminderDate(on: tomorrow) else { return }
        let text = reminderText(occurrence.item, on: occurrence.date, ledger: ledger)
        let id = "\(snoozePrefix)\(occurrence.id)"
        UNUserNotificationCenter.current().add(request(id: id, title: text.title, body: text.body, at: fire, itemID: occurrence.item.id.uuidString))
    }

    /// Shows a notification right away (used when a wishlist goal is reached).
    static func notifyNow(id: String, title: String, body: String) {
        guard enabled, Bundle.main.bundleIdentifier != nil else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
    }

    static func cancelAll() {
        UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
    }

    private static func request(id: String, title: String, body: String, at date: Date, itemID: String?) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        if let itemID { content.userInfo = ["itemID": itemID] }
        let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
        return UNNotificationRequest(identifier: id, content: content, trigger: trigger)
    }
}

/// Opens the check-off list when a reminder is tapped and shows banners while the app is open.
final class NotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationDelegate()
    /// Opens the check-off list. Set once the app's screens are up.
    var onOpenReminder: (() -> Void)? {
        didSet { if pendingOpen, let onOpenReminder { pendingOpen = false; onOpenReminder() } }
    }
    /// A notification was tapped before the screens were ready (the app wasn't running): open it once they are.
    private var pendingOpen = false

    // iOS must be told a notification was handled on the main thread, or it closes the app. These use completion
    // handlers called on the main thread (the async versions of these methods can finish on a background thread).
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        DispatchQueue.main.async { completionHandler([.banner, .sound, .list]) }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                let delegate = NotificationDelegate.shared
                if let open = delegate.onOpenReminder { open() } else { delegate.pendingOpen = true }
            }
            completionHandler()
        }
    }
}
