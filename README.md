# Your Budget

The source code of **Your Budget**, a simple budgeting app for iPhone and Apple Watch, made by TwoToned Studios.
Simple to start, with plenty of tools when you want them. Everything stays on your device (and your own iCloud,
if you choose).

[Your Budget on the App Store](https://apps.apple.com/app/id6838123807)

## Features

- Basic and Full (paycheck-based) budgets, with periods, rollover and an overview of all of them
- Categories with items, category limits, and a calendar of spending
- Bills and subscriptions (automatic or check-off), paychecks, estimates and reminders
- Money owed (both ways), a wishlist for saving up, shopping trips with a Live Activity
- No-spend streaks, spending alerts, recaps and a year in review
- Home Screen and Lock Screen widgets, Shortcuts and Siri actions
- An Apple Watch app with complications
- iCloud sync, and backups that stay compatible with every earlier version
- Plain-English Help for every rule the app follows

## Building it

Requirements: Xcode 27 or later. The app runs on iOS 17 or later; the watch app on watchOS 10 or later.

1. Open `Your Budget.xcodeproj`.
2. For each of the four targets (Your Budget, YourBudgetLiveActivity, YourBudgetWatch, YourBudgetWatchWidgets), open
   Signing & Capabilities and choose your own Team.
3. Replace `com.example` with your own reverse domain everywhere it appears (Find and Replace in the project).
   This covers the bundle IDs, the App Group `group.com.example.YourBudget` and the iCloud container
   `iCloud.com.example.YourBudget`, which must all be registered to your team.
4. Choose an iPhone simulator or your device and press Run.

App Groups and iCloud need a paid Apple Developer account. Without one, the app still runs, but widgets, the
watch app and iCloud sync won't get their data.

## How it's organized

- `Your Budget/Models`: the SwiftData models (CloudKit-compatible: every property has a default)
- `Your Budget/Logic`: periods, recurrences, the `Ledger` (all the budget math), `Store` (every change to data),
  notifications, backups and theme
- `Your Budget/Views`: one folder per area of the app
- `Your Budget/App`: app setup, iCloud sync, Shortcuts, widget and watch syncing
- `YourBudgetLiveActivity`: the iPhone widgets and the shopping trip Live Activity
- `Watch` and `WatchWidgets`: the Apple Watch app and its complications
- `Shared` and `Common`: code compiled into more than one target

## License

The code is released under the MIT License (see `LICENSE`).

The **Your Budget** name, the app icon, and the **TwoToned Studios** name and logo are not covered by that license.
If you publish your own app based on this code, give it a different name and icon.
