import SwiftUI

/// In-depth explanations of how every part of the app works, so its behavior is never a surprise.
struct HelpView: View {
    @Environment(\.accent) private var accent
    var body: some View {
        List {
            Section {
                topicRows(HelpTopic.guides, color: Palette.color(1))
            } header: {
                Text("Guides")
            } footer: {
                Text("Step-by-step walkthroughs. New here? Start with the first one.")
            }
            Section {
                topicRows(HelpTopic.all, color: accent.color)
            } header: {
                Text("How it works")
            } footer: {
                Text("Every rule the app follows is explained here, so you always know why a number is what it is.")
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("Help")
    }

    private func topicRows(_ topics: [HelpTopic], color: Color) -> some View {
        ForEach(topics) { topic in
            NavigationLink {
                HelpTopicView(topic: topic, color: color)
            } label: {
                HStack(spacing: 12) {
                    IconBadge(systemName: topic.icon, color: color, size: 34)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(topic.title).font(.body.weight(.medium))
                        Text(topic.summary).font(.footnote).foregroundStyle(Theme.secondaryText).lineLimit(2)
                    }
                }
            }
        }
    }
}

struct HelpTopicView: View {
    @Environment(\.accent) private var accent
    private var tint: Color { color ?? accent.color }
    let topic: HelpTopic
    /// Defaults to the accent color.
    var color: Color? = nil

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack(spacing: 14) {
                    IconBadge(systemName: topic.icon, color: tint, size: 48)
                    Text(topic.title).font(Theme.display(28))
                }
                ForEach(topic.sections) { section in
                    VStack(alignment: .leading, spacing: 8) {
                        if let heading = section.heading {
                            Text(heading).font(.headline)
                        }
                        if !section.body.isEmpty {
                            Text(section.body)
                                .font(.body)
                                .foregroundStyle(.primary.opacity(0.85))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        ForEach(Array(section.steps.enumerated()), id: \.offset) { index, step in
                            HStack(alignment: .top, spacing: 12) {
                                Text("\(index + 1)")
                                    .font(.subheadline.weight(.bold).monospacedDigit())
                                    .foregroundStyle(.white)
                                    .frame(width: 26, height: 26)
                                    .background(tint, in: Circle())
                                Text(step)
                                    .font(.body)
                                    .foregroundStyle(.primary.opacity(0.85))
                                    .fixedSize(horizontal: false, vertical: true)
                                    .padding(.top, 2)
                            }
                        }
                        if let example = section.example {
                            HStack(alignment: .top, spacing: 10) {
                                Image(systemName: "lightbulb.fill").foregroundStyle(Theme.warning)
                                Text(example).font(.subheadline)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .padding(14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Theme.warning.opacity(0.1), in: RoundedRectangle(cornerRadius: Theme.smallRadius, style: .continuous))
                        }
                    }
                }
            }
            .padding(20)
        }
        .background(Theme.background.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct HelpTopic: Identifiable {
    struct Part: Identifiable {
        let id = UUID()
        var heading: String?
        var body: String = ""
        var steps: [String] = []
        var example: String?
    }

    let id: String
    let icon: String
    let title: String
    let summary: String
    let sections: [Part]

    /// Step-by-step walkthroughs for getting things done, as opposed to the rules in `all`.
    static let guides: [HelpTopic] = [
        HelpTopic(id: "guide-start", icon: "star.fill", title: "Start here: your first week", summary: "The simple habit that makes budgeting work.", sections: [
            Part(body: "Your Budget works best with one small habit: log things when you buy them. It takes a few seconds, and your \"Left to spend\" number is always right."),
            Part(heading: "Your first week", steps: [
                "Each time you buy something, tap + at the top of Home and choose \"Log spending\".",
                "Type the amount and tap Save. Picking a category is optional. You can skip it when you're in a hurry.",
                "Glance at the big number on Home. That's what you can still spend before your budget period ends.",
                "At the end of the week, open Calendar to look back at where your money went.",
            ]),
            Part(heading: "Most tools start off", body: "To keep things simple, everything beyond a basic budget is off when you start: bills, more budgets, category limits, spending alerts, people, the wishlist, streaks, shopping trips, money owed and sales tax. If you can't find something, like a way to add a bill, turn it on in Settings (the gear at the top of Home) under \"Features\"."),
            Part(heading: "Keep it simple", body: "You don't need any of the extra features to start. Use the app as-is for a few weeks. When you're comfortable, look through the feature switches in Settings (the gear at the top of Home) and turn on only what you'd find useful.", example: "Most people do best starting with just a spending limit and logging purchases. Add bills, paychecks or more budgets later."),
        ]),
        HelpTopic(id: "guide-home", icon: "chart.pie.fill", title: "Reading your Home screen", summary: "What each part of Home is telling you.", sections: [
            Part(heading: "The big card", body: "The card at the top is your budget at a glance. The big number in the middle is how much you have left to spend. Under it is your total budget for this period."),
            Part(heading: "The ring", body: "The ring fills in as you spend, with each color showing a category. The faint part is what you have left. If you go over, the number turns red and a red line wraps around the ring."),
            Part(heading: "Your daily pace", body: "Under the ring, a line like \"About $42 a day for the next 12 days\" spreads what's left over the days left in the period, today included. If bills are still to come this period, they're taken off first, so the number is what you can really spend each day. If nothing is left, it says so in red."),
            Part(heading: "Spent and Estimated", body: "\"Spent\" is what you've spent so far. Once you add bills, \"Estimated\" appears too. It's what you'll have spent once this period's upcoming bills are paid, so you can see what's coming before it happens."),
            Part(heading: "Recent activity", body: "Your latest spending and income. Tap any of it to change or delete it. Tap \"See all\" for everything, with search and filters."),
            Part(heading: "More detail", body: "Tap \"Details\" (or a budget's card, if you have more than one) to see spending by category, your bills, and past periods."),
        ]),
        HelpTopic(id: "guide-log", icon: "plus.circle.fill", title: "Logging and fixing entries", summary: "Add spending or income, and fix mistakes.", sections: [
            Part(heading: "Log spending", steps: [
                "Tap + at the top of Home, then \"Log spending\".",
                "Type the amount.",
                "Optionally pick a category, then an item (like Food, then Groceries).",
                "Optionally add a note like \"Lunch with Sam\", or change the date and time if it happened earlier.",
                "Tap Save.",
            ]),
            Part(heading: "Log income", body: "Tap + and choose \"Log income\" for money that comes in, like a paycheck, a gift or a refund."),
            Part(heading: "Log the same thing again", steps: [
                "Press and hold any purchase in a list and choose \"Log again\". Or tap + → \"Log spending\" and switch to the \"Re-log\" tab to pick from your recent purchases.",
                "Everything is filled in from the original (amount, category, item, budget, note and tax), dated right now.",
                "Change anything you need to, then tap Save.",
            ]),
            Part(heading: "Find something you logged", body: "Tap \"See all\" under Recent activity. Search by name, or use the filters at the top to show one budget, category, type (spending, income or transfers) or time, like last month. The total of what's shown appears under the filters. The Calendar has the same filters (apart from dates), so you can see where one category's spending falls."),
            Part(heading: "Fix a mistake", body: "Tap the entry anywhere you see it (Home, a budget's page, the Calendar, or \"See all\") to change it. To remove it, tap Delete at the bottom."),
            Part(heading: "Deleted by accident?", body: "Open Settings → Recently Deleted and swipe left on it to restore it."),
            Part(heading: "Forgot to log something?", body: "Open the Calendar, tap the day it happened, and tap \"Log\". It's added to that day."),
        ]),
        HelpTopic(id: "guide-bills", icon: "repeat", title: "Setting up bills & subscriptions", summary: "Stop re-entering the same bills every month.", sections: [
            Part(body: "If you pay the same things regularly, like a phone bill or streaming services, add them once and the app handles them for you."),
            Part(steps: [
                "Open Settings (the gear on Home) and turn on \"Bills & repeating income\".",
                "Back on Home, tap + and choose \"Add a bill or subscription\".",
                "Give it a name and amount, choose how often it repeats, and pick the due date.",
                "Leave \"Pay automatically\" on for things that are charged without you doing anything. Turn it off for bills you pay yourself, so they only count once you check them off.",
                "Tap Save. It now shows up in \"Estimated\" and on the Calendar.",
            ]),
            Part(heading: "Checking bills off", body: "Bills you pay yourself show up as \"things to check off\" on Home. Tap it, confirm the amount, and tap \"Mark as paid\". If you didn't pay a bill this time, just leave it. It won't count once the period ends."),
            Part(heading: "Paying something off?", body: "For a financing plan, set \"Ends\" when adding the bill, either the date of the last payment or how many payments are left. The bill's row shows how many remain."),
            Part(heading: "Bills that change", body: "For something like electricity, turn on \"Amount changes each time\". You'll type in the real amount when you check it off. Before then, you can tap it under \"Coming up\" to enter an estimate."),
            Part(heading: "Prices before tax", body: "If a subscription lists its price before tax, turn on \"Sales tax\" in Settings, then turn on \"Add sales tax\" for that bill. Tax is added to every charge."),
        ]),
        HelpTopic(id: "guide-paycheck", icon: "banknote.fill", title: "Tracking your paychecks", summary: "Use your income as your budget.", sections: [
            Part(body: "If you want your income to be your budget, use a Full budget. You can switch any budget to Full from its Edit screen. You'll be asked how much you have right now, so you start with a starting balance instead of $0."),
            Part(heading: "Same amount every time", steps: [
                "Open a budget's page and tap the + next to \"Income\".",
                "Name it (like \"Paycheck\") and type the amount.",
                "Choose how often you're paid and pick a payday.",
                "Leave \"Add automatically\" on. Each paycheck is added for you on payday.",
            ]),
            Part(heading: "Different amount each time", body: "Follow the same steps, but turn on \"Amount changes each time\". On payday you'll get a reminder to log your paycheck. Just type in what you received."),
            Part(heading: "Got a rough idea?", steps: [
                "On the budget's page, find the paycheck under \"Coming up\".",
                "Tap it and type your best guess. The screen shows that it's an estimate.",
                "Tap \"Save estimate\". It shows as expected income, and the \"After expected income\" line helps you plan.",
                "On payday, you'll be asked for the real amount, with your estimate already filled in.",
            ]),
            Part(heading: "Before payday", body: "Paychecks that haven't arrived yet show as \"Expected income\". They only become spendable once they arrive, so you never plan around money you don't have yet."),
        ]),
        HelpTopic(id: "guide-roommate", icon: "person.2.fill", title: "Getting paid back by someone", summary: "Remember who owes you, and remind them.", sections: [
            Part(body: "Great for a roommate paying their share of rent, or a friend paying you back."),
            Part(steps: [
                "In Settings, turn on \"People\", then open Settings → People.",
                "Tap \"Add someone\", or \"Choose from Contacts\" to pick them from your phone.",
                "Open their name and tap \"Add money they owe you\". Type the amount, what it's for, and when it's due.",
                "If it's money that's already spoken for (like rent you pass on), turn off \"Add to my spending money\".",
                "On the due date you'll be asked \"Did they pay?\". Tap it to check it off, or tap \"Not yet\" to be reminded tomorrow.",
            ]),
            Part(heading: "Sending a reminder", body: "Tap \"Text\" and Messages opens with a friendly reminder already written. You can change the wording in Settings → Text message."),
        ]),
        HelpTopic(id: "guide-iou", icon: "arrow.left.arrow.right", title: "Keeping track of IOUs", summary: "Split a bill or lend money, and remember it.", sections: [
            Part(steps: [
                "In Settings, turn on \"Money owed\".",
                "On Home, tap + and choose \"Add money owed\".",
                "Choose \"They owe me\" or \"I owe them\", then who, how much, what it's for, and when it's due.",
                "Tap Save. On the due date you'll be reminded, and it stays on your check-off list until it's paid.",
                "When the money moves, tap it in \"To check off\" and mark it as paid. Partial payments are fine.",
            ]),
            Part(heading: "See what's outstanding", body: "Settings → Money owed shows totals for what you're owed and what you owe."),
            Part(heading: "From your Action button", body: "The \"Log Money Owed\" action in the Shortcuts app adds money owed without opening the app, so you can put it on your Action button. See \"Shortcuts & Siri\" in How it works."),
        ]),
        HelpTopic(id: "guide-wishlist", icon: "gift.fill", title: "Saving up for something", summary: "Use the wishlist to buy things without blowing your budget.", sections: [
            Part(steps: [
                "In Settings, turn on \"Wishlist\".",
                "Tap + on Home and choose \"Add to wishlist\". Enter what it is, the price, and optionally a link.",
                "Turn on \"Save for this\" and pick how: every budget period, every paycheck, by a date, or only when you add money.",
                "Watch it fill up on the Wishlist tile on Home. Add extra anytime with \"Add money\".",
                "When you buy it, tap \"I bought it\". The money you saved pays for that part, so your budget isn't hit twice.",
            ]),
        ]),
        HelpTopic(id: "guide-trip", icon: "cart.fill", title: "Going shopping", summary: "Keep an eye on your budget while you're out.", sections: [
            Part(steps: [
                "In Settings, turn on \"Shopping trips\".",
                "Before you head out, tap the Shopping trip tile on Home and tap \"Start a shopping trip\".",
                "Optionally choose a category to follow, like Shopping, if it has a limit.",
                "Lock your phone: what's left is on your Lock Screen. After each purchase, tap \"Log purchase\" and enter the amount.",
                "When you're done, tap End to see your trip total.",
            ]),
            Part(heading: "Make it automatic", body: "In the Shortcuts app, add Start Shopping Trip to an automation, like when you arrive at a store, or put it on your Action button."),
        ]),
        HelpTopic(id: "guide-shortcut", icon: "square.on.square", title: "Make a one-tap logging button", summary: "Log your most common purchase in two taps.", sections: [
            Part(body: "Great for things you buy often, like fast food or coffee."),
            Part(steps: [
                "Open the Shortcuts app and tap + to make a new shortcut.",
                "Tap Add Action, search \"Log Spending\" and tap it.",
                "Tap \"Spent On\" and pick the item, like Fast food. Its category is filled in for you. Leave the amount empty.",
                "Name the shortcut (like \"Fast food\") and tap Done.",
                "Put it on your Action button (Settings → Action Button → Shortcut), your Home Screen, or just say \"Hey Siri, fast food\". It asks how much, and it's logged.",
            ]),
            Part(heading: "More ideas", body: "A morning notification with what's left to spend, a Safari share button that adds a product to your wishlist, or a \"skipped coffee\" shortcut that puts $5 toward a wishlist item. See \"Shortcuts & Siri\" in How it works for every action."),
        ]),
        HelpTopic(id: "guide-multiple", icon: "square.grid.2x2.fill", title: "Using more than one budget", summary: "Separate Personal, Business and more.", sections: [
            Part(steps: [
                "In Settings, turn on \"Multiple budgets\".",
                "On Home, scroll down and tap \"New budget\" (or tap + and choose \"New budget\").",
                "Name it, pick a color, choose Basic or Full, and set how long each budget period is.",
                "When you log something, choose which budget it belongs to.",
            ]),
            Part(heading: "The overview", body: "The big card on Home now adds every budget together. The outer ring shows each budget's spending in its color, and the inner ring shows spending by category. Use the button at the top of the card to switch between this week, month or year."),
            Part(heading: "Each budget", body: "Scroll down to see each budget on its own card. Tap one for its details."),
        ]),
        HelpTopic(id: "guide-transfer", icon: "arrow.triangle.swap", title: "Moving money between budgets", summary: "Put money toward another budget, once or on a schedule.", sections: [
            Part(heading: "Move money once", steps: [
                "You need at least two budgets, and the money has to come from a Full budget.",
                "On Home, tap + and choose \"Move money between budgets\". Or open a Full budget's page, scroll to Transfers, tap + and choose \"Move money now\".",
                "Type the amount and pick where it's going. You'll see what's left in both budgets before and after.",
                "Tap Move. It shows in both budgets' activity, and you can tap it there to change or delete it.",
            ]),
            Part(heading: "Save part of every paycheck", steps: [
                "Make a Full budget for your savings, like \"Savings\".",
                "Open your main Full budget's page, scroll to Transfers, tap + and choose \"Repeating transfer\".",
                "Pick Savings, type the amount, and choose how often. To match your paycheck, use the same schedule and due date as the paycheck.",
                "Leave \"Move automatically\" on and it moves on each date by itself. Turn it off to check it off yourself instead, for example once you've moved the money at your bank.",
            ]),
        ]),
        HelpTopic(id: "guide-recap", icon: "chart.bar.doc.horizontal", title: "Looking back at a period", summary: "See where the money went, and where to cut back.", sections: [
            Part(steps: [
                "Open a budget's page and tap the left arrow beside the dates to go back a period.",
                "Tap \"See the recap\" at the top.",
                "Check what you ended with, then look at \"Where it went\". Each category shows how it changed from the period before.",
                "Tap a category to see its biggest purchases and which items they were. The categories that grew are the easiest places to find more room.",
            ]),
            Part(heading: "Right after a period ends", body: "For the first 3 days of a new period, the budget's page shows \"Your recap is ready\" for the period that just ended, so you don't have to go looking."),
        ]),
        HelpTopic(id: "guide-limits", icon: "slider.horizontal.3", title: "Finding where your money goes", summary: "Categories, limits and the calendar.", sections: [
            Part(heading: "See what you spend most on", body: "Open a budget's page to see spending by category, biggest first. The Categories tab shows this month's total for each category across all budgets. For a finished period, the recap compares each category with the period before."),
            Part(heading: "Set a limit for a category", steps: [
                "In the Categories tab, tap \"Set category limits\" (or \"Turn on category limits\" if they're off). With more than one budget, pick which one. You can also open a budget's page and tap \"Set limits\".",
                "Type a limit for any category you want to keep an eye on, like $400 for Food.",
                "Saving up for something? Turn on \"Roll over leftovers\" for that category and unspent money carries into next time.",
                "The budget's page now shows a bar for each one, and tells you when you've gone over.",
            ]),
            Part(heading: "Make categories your own", body: "In the Categories tab, tap a category to rename it, change its color or icon, or add items. Tap + to make a new one. Swipe left to delete one you never use."),
        ]),
        HelpTopic(id: "guide-widgets", icon: "square.grid.2x2", title: "Adding widgets", summary: "Your numbers on the Home Screen and Lock Screen.", sections: [
            Part(heading: "On the Home Screen", steps: [
                "Press and hold an empty spot on your Home Screen until the apps jiggle, then tap Edit → Add Widget.",
                "Search for \"Your Budget\" and pick a widget: Budget Ring, Left to Spend, Spent, No-Spend Streak or Recent Activity.",
                "Swipe to choose a size, then tap Add Widget.",
                "To choose which budget a widget follows, press and hold it, tap Edit Widget, and pick a budget (or Overview for all of them).",
            ]),
            Part(heading: "On the Lock Screen", steps: [
                "Press and hold your Lock Screen, tap Customize, then Lock Screen.",
                "Tap the line above the clock (where the date is) and choose Your Budget → Next Paycheck or No-Spend Streak.",
                "Or tap the widget area under the clock for the round and rectangle versions, including Left to Spend.",
            ]),
        ]),
        HelpTopic(id: "guide-watch", icon: "applewatch", title: "Using your Apple Watch", summary: "Log purchases from your wrist.", sections: [
            Part(heading: "Getting it on your watch", steps: [
                "Open the Watch app on your iPhone, scroll to Available Apps, and tap Install next to Your Budget. (It may already be installed automatically.)",
                "Open Your Budget on the watch. If it asks you to open the iPhone app, do that once so your budgets come over.",
            ]),
            Part(heading: "Logging a purchase", steps: [
                "Tap Log, type the amount, and tap Next.",
                "Pick what it was for. Categories with items (like Food) open a list of their items; pick the item, or the whole category.",
                "To use a different budget, or add sales tax, change them at the top of the list before you pick.",
                "You'll see what's left. Tap Undo if it was a mistake.",
            ]),
            Part(heading: "On your watch face", steps: [
                "Press and hold your watch face, tap Edit, and swipe to the complications.",
                "Tap a spot and choose Your Budget: Left to Spend (a percentage), Your Budget (just the symbol, with no numbers) or No-Spend Streak.",
            ]),
        ]),
        HelpTopic(id: "guide-tips", icon: "lightbulb.fill", title: "Tips for staying on budget", summary: "Small habits that make a big difference.", sections: [
            Part(heading: "Log right away", body: "Logging at the moment you pay is the easiest way to keep your numbers right. Waiting until later is how purchases get forgotten."),
            Part(heading: "Check before you buy", body: "Before a bigger purchase, open the app and look at \"Left to spend\". It's much easier to stay on track when you know the number."),
            Part(heading: "Watch \"Estimated\"", body: "If \"Estimated\" is close to your budget early in the month, your bills already use up most of it. Plan the rest of your spending around that."),
            Part(heading: "Go easy on yourself", body: "Going over one month isn't failing. Look at which categories went over, set a limit on one of them next month, and try again."),
            Part(heading: "Use rollover as a reward", body: "Turn on \"Roll over leftovers\" in a budget's Edit screen and unspent money carries into next period. It's a nice way to save up for something."),
        ]),
    ]

    static let all: [HelpTopic] = [
        HelpTopic(id: "start", icon: "flag.fill", title: "Basic vs. Full budgets", summary: "The two kinds of budget and how to choose.", sections: [
            Part(body: "Every budget is either Basic or Full. You pick when you create it and can switch anytime in the budget's Edit screen."),
            Part(heading: "Basic", body: "You type in a spending limit, like $2,000 a month. Everything you spend is taken away from it. Income you log is shown on its own line (only once you've logged some) but never changes your limit.", example: "Limit $2,000, spent $750 → $1,250 left to spend."),
            Part(heading: "Full", body: "Your income is your budget. There's no limit to type in. Each paycheck or other income you receive (and choose to add to your spending money) increases what you can spend. Spending takes it away.", example: "You've received $1,800 this month and spent $600 → $1,200 left to spend."),
            Part(heading: "Starting balance", body: "When you create a Full budget (or switch a budget to Full), you're asked how much you have to spend right now, like the money in your account. It's logged as income called \"Starting balance\", so you're not shown as over budget while you wait for your next paycheck. It's optional."),
            Part(heading: "Leftovers carry forward", body: "New Full budgets have \"Roll over leftovers\" turned on, so they work like an account: your starting balance and any income you don't spend carry into the next period. You can turn this off in the budget's Edit screen, and then each period starts at $0 until income arrives."),
            Part(heading: "Expected income", body: "In a Full budget, paychecks that are scheduled but haven't arrived yet show under \"Expected income\". They aren't counted as spendable until they actually arrive, so you never budget money you don't have yet."),
            Part(heading: "After upcoming bills", body: "For the period happening now, the last line under your numbers shows what you'd have left once this period's upcoming bills (and planned wishlist savings) are paid, plus any scheduled transfers. When income is expected too, it's called \"After expected income\" and includes that income once it arrives. It's a more realistic picture than today's \"Left to spend\", which always shows real money only.", example: "$300 left to spend, an $850 paycheck expected, and a $55 phone bill coming up → $1,095 after expected income. With no paycheck coming: $300 − $55 → $245 after upcoming bills."),
            Part(heading: "Looking ahead", body: "On a Full budget's page, tap the right arrow to see future periods. Their budget is projected from expected income: salaries, your estimates, or what a changing paycheck was last time. It's clearly marked \"Projected\" until the money arrives."),
        ]),
        HelpTopic(id: "math", icon: "function", title: "How your numbers are worked out", summary: "Left to spend, spent, and the ring.", sections: [
            Part(heading: "Left to spend", body: "What you can spend this period minus what you've spent. For Basic budgets, what you can spend is your limit. For Full budgets, it's the income you've received that adds to your spending money. Rollover (if turned on) adds or subtracts whatever carried over from last time, and money moved in from (or out to) your other budgets is added (or taken away)."),
            Part(heading: "Spent", body: "Everything you've logged this period, plus automatic bills whose date has arrived, plus bills you've checked off."),
            Part(heading: "Daily pace", body: "Left to spend, minus bills (and wishlist savings) still to come this period, divided by the days left, today included. It only shows for the period happening now.", example: "$600 left, $120 of bills still to come, 15 days left (today is the 17th of a month that ends on the 31st) → about $32 a day."),
            Part(heading: "The ring", body: "The ring is your budget. Colored parts are what you've spent, colored by category. The faint part is what's left. If you go over, the ring fills up and a red line wraps around it showing how far over you are."),
            Part(heading: "Periods", body: "Spending counts toward the period it happened in, based on its date and time. A period includes its first day and ends just before the next period starts."),
        ]),
        HelpTopic(id: "aboutNumbers", icon: "info.circle.fill", title: "About the numbers", summary: "What the app's numbers are, and what they aren't.", sections: [
            Part(body: "Your Budget is a tool for keeping track of your own money. It adds up what you enter and follows the rules explained in Help. It isn't financial, tax or legal advice, and it doesn't know your whole situation."),
            Part(heading: "Only as accurate as what you enter", body: "The app never connects to your bank, so its numbers come from what you log. A purchase you forget, or a bill set up with the wrong amount, changes the result. Now and then, compare your balance with your bank's."),
            Part(heading: "Estimates are guides", body: "\"Estimated\", \"Expected income\", \"After upcoming bills\", the daily pace, projected periods and finish dates for saving up are worked out from what you've set up. They help you plan, but they aren't promises. Real bills and paychecks can be different."),
            Part(heading: "Tips", body: "Suggestions like \"Try cutting back here\" or a recap pointing out a category that grew are general ideas based only on your own entries. For big money decisions, talk to a qualified professional."),
        ]),
        HelpTopic(id: "estimate", icon: "chart.line.uptrend.xyaxis", title: "Estimated spending", summary: "What \"Estimated\" means and how it's calculated.", sections: [
            Part(body: "\"Estimated\" is what you've spent so far plus the bills still to come this period. It shows what the period will really cost, even before you've spent anything. It appears once you've added at least one bill."),
            Part(heading: "What's included", body: "Automatic bills whose date hasn't arrived yet, and check-off bills you haven't checked off yet (with or without a date)."),
            Part(heading: "Amounts that change", body: "For a bill whose amount changes each time, the app uses your estimate if you've typed one in. Otherwise it uses what you paid last time, or $0 if it's never been paid.", example: "Your electricity bill was $84 last month, so this month it's estimated at $84, unless you tap it under \"Coming up\" and enter your own estimate, like $95."),
            Part(heading: "Leaving bills out", body: "Every bill has an \"Include in my estimate\" switch. Turn it off for bills you only pay some of the time, like car insurance you only have in the summer, so the estimate doesn't count them when you won't pay them."),
        ]),
        HelpTopic(id: "bills", icon: "repeat", title: "Bills & subscriptions", summary: "Automatic vs. check-off, fixed vs. changing.", sections: [
            Part(body: "Turn on \"Bills & repeating income\" in Settings to add things that repeat: daily, weekly, every 2 weeks, monthly, every few months, yearly, or once each budget period with no set date."),
            Part(heading: "Automatic", body: "An automatic bill counts on its own when its date arrives. Use this for things that are charged without you doing anything, like streaming subscriptions or a phone plan on autopay. It shows as upcoming until the date arrives."),
            Part(heading: "Check-off", body: "A check-off bill only counts once you mark it as paid. It appears in \"To check off\" during each period. If you don't check it off by the time the period ends, it doesn't count for that period, and nothing carries over.", example: "Car insurance you only have in summer: make it a check-off bill and only check it off in the months you pay it."),
            Part(heading: "Amount changes each time", body: "For bills like electricity, turn on \"Amount changes each time\". There's no default amount. You type in what it was when you check it off. Bills like this can't be automatic, because the app can't know the amount."),
            Part(heading: "No set date", body: "\"Once each budget period\" bills don't have a due date. They appear on your check-off list at the start of every period. These always need checking off."),
            Part(heading: "Bills that end", body: "For something like a financing plan, set \"Ends\" to \"On a date\" or \"After a number of payments\". The editor shows the last payment date and how many are left. After the last payment, the bill stops counting, stops sending reminders and disappears from the Calendar. It stays in your list marked \"Ended\" so you keep the history, and you can delete it whenever you like. Repeating income can end the same way.", example: "A phone on a 24-month plan with 6 payments left: pick your next due date, then \"After a number of payments\" → 6."),
            Part(heading: "Adding an old subscription", body: "When you add an automatic bill, it only starts counting from the beginning of the current budget period, even if you pick a due date years ago. This stops your history filling up with past charges."),
            Part(heading: "Changing a due date", body: "If you change when a bill or income is due after paying it, the payment moves with it to the new due date in the same budget period, so you're never asked twice or charged twice. If the new schedule has nothing due in that period (for example, moving next payment to next month), the payment stays where it was, since it really happened. This also applies to money owed, estimates, and changing a budget's period.", example: "Rent from Sam was due Oct 1 and you checked it off. It actually starts next month, so change its due date to Nov 1: October's payment stays, and Nov 1 is due once."),
            Part(heading: "Editing a payment", body: "Tapping a payment you checked off lets you fix its amount or date (it can't be in the future, since the money already moved). It stays tied to the due date it paid. To change when something is due, edit the bill or income itself."),
            Part(heading: "Editing or deleting", body: "Changing or deleting a bill doesn't change anything already logged from it. To fix one past charge, tap it in your activity and edit it there."),
        ]),
        HelpTopic(id: "income", icon: "arrow.down.left", title: "Income & paychecks", summary: "Salary, changing pay, and money from others.", sections: [
            Part(heading: "Salary (same amount)", body: "Set it to add automatically and it's added to your budget on each payday, with no need to open the app."),
            Part(heading: "Pay that changes", body: "For hourly pay or tips, turn on \"Amount changes each time\". On payday you get a \"Log your paycheck\" reminder, and the paycheck appears in \"To check off\" until you enter how much you got."),
            Part(heading: "Estimating a paycheck", body: "For pay that changes, you can type a rough guess before payday. Tap the upcoming paycheck under \"Coming up\" on the budget's page (or on the Calendar) and enter an estimate. You can type one even if you've never been paid before. The estimate shows as expected income and helps you plan, but it's never spendable."),
            Part(heading: "On payday", body: "Estimates are assumed to be a little off, so on payday you're always asked for the real amount. The screen opens with your estimate filled in, so if it was right you just tap to confirm."),
            Part(heading: "Logging income by hand", body: "Tap + and choose \"Log income\" anytime, for a one-off like a gift or a refund."),
            Part(heading: "Income with a future date", body: "If you log income with a date that hasn't arrived yet, it's saved as an estimate. On that day you get a reminder, and it appears in \"To check off\" so you can confirm the real amount. It only counts once confirmed.", example: "A client says they'll pay about $400 next Friday. Log it with Friday's date. On Friday, confirm what actually came in."),
            Part(heading: "Add to my spending money", body: "Income has an \"Add to my spending money\" switch. When it's off, the money is tracked (so you remember to collect it) but doesn't increase what you can spend. This only matters for Full budgets, because Basic budgets never add income to the limit.", example: "Your roommate pays you their $500 share of rent. That money is already spoken for, so turn this off. You'll still be reminded to collect it."),
        ]),
        HelpTopic(id: "owed", icon: "person.2.fill", title: "Money people owe you", summary: "Reminders, partial payments, and texts.", sections: [
            Part(body: "Turn on \"People\" in Settings to save people, either by typing them in or picking them from Contacts. Only their first name and phone number are saved."),
            Part(heading: "Repeating payments", body: "Add expected income and pick who pays you, like rent from a roommate on the 1st of every month. On that day you'll be asked \"Did Alex pay $500 for Rent?\", and it only counts once you check it off."),
            Part(heading: "Not yet", body: "If the money hasn't arrived, tap \"Not yet, remind me tomorrow\" and you'll get another reminder the next morning. It stays on your check-off list either way."),
            Part(heading: "Partial payments", body: "If you receive less than expected, enter what you got. Leave \"Expect the rest later\" on and the payment stays on your list showing how much has come in so far. Turn it off to mark it as done anyway."),
            Part(heading: "Texting a reminder", body: "Tap \"Text\" to open Messages with a reminder already written. You always tap Send yourself. The app never sends anything on its own. Change the wording in Settings → Text message."),
            Part(heading: "Fill-in words", body: "In your message, {name} becomes their first name, {amount} how much is still owed, {reason} the name of the payment (like Rent), and {date} the day it was due."),
        ]),
        HelpTopic(id: "oneTimeOwed", icon: "arrow.left.arrow.right", title: "One-time money owed", summary: "IOUs in either direction, until they're paid.", sections: [
            Part(body: "Turn on \"Money owed\" in Settings to track one-time amounts someone owes you, or that you owe someone, like splitting concert tickets. Add one from the + button on Home, from Settings → Money owed, or from a person's page."),
            Part(heading: "Who", body: "With People turned on, pick someone you've saved, add someone new (they're saved to People), or choose \"Someone else (don't save)\" to type a name that's only used for this one. With People turned off, you just type their name."),
            Part(heading: "Until it's paid", body: "Unlike regular bills, money owed never quietly disappears when a period ends. It stays on your check-off list, marked \"Overdue\" once the due date passes, until you check it off or delete it."),
            Part(heading: "Partial payments", body: "Works in both directions. If Sam pays $20 of $50, enter $20 and leave \"Expect the rest later\" on. It stays on the list showing what's left."),
            Part(heading: "How it counts", body: "Money owed to you counts as income once it's paid (in a Full budget, you choose whether it adds to your spending money). Money you owe counts as spending once you pay it, unless you turn off \"Take from my spending money\" (for example, when the money comes from somewhere else): then it's only tracked, so you remember to pay it, and paying it doesn't change what you can spend. Before then, it shows as expected income or in \"Estimated\" (tracked-only debts don't), in the period it's due, or in the current period once it's overdue. It's never counted twice."),
            Part(heading: "Seeing it all", body: "Settings → Money owed lists everything still unpaid in both directions, with totals, plus anything paid in the last 30 days."),
        ]),
        HelpTopic(id: "wishlist", icon: "gift.fill", title: "Wishlist & saving up", summary: "Plan for things you want, and how saving for them works.", sections: [
            Part(body: "Turn on \"Wishlist\" in Settings to keep a list of things you want. Each item shows how buying it today would change what's left to spend, in red if it would put you over."),
            Part(heading: "Save for this", body: "Turn on \"Save for this\" on an item to set money aside for it. Each time, the money is taken from your budget (it counts as spending, shown as \"Saving for…\" in your activity) and added to the item. When you buy it, the saved part doesn't count again."),
            Part(heading: "How it saves", body: "Every budget period: a set amount at the start of each period. Every paycheck: a set amount on each payday of a paycheck you choose. By a date: the app works out how much to set aside each period to be ready by your date, and adjusts if you add money yourself. Only when I add money: nothing happens on its own. Scheduled saving starts with the next period or payday after you turn it on, never backdated."),
            Part(heading: "Adding money anytime", body: "Tap \"Add money\" on an item (or swipe left on it) to put extra toward it right now."),
            Part(heading: "Several items at once", body: "Items that save on the same day share one entry in your activity, \"Saving for wishlist\". Tap it to see how it was split."),
            Part(heading: "Reaching the goal", body: "Saving stops once there's enough, and the last contribution only takes what's left. You get a notification when an item is fully saved for."),
            Part(heading: "Buying it", body: "Tap \"I bought it\" and confirm the price. It's logged as a purchase in its category, but only the part that wasn't already saved counts toward this period. Bought items stay in the Bought section for 30 days.", example: "Headphones cost $300 and you've saved $250. The purchase shows $300 with \"$250 from savings\", and this period only goes down by $50."),
            Part(heading: "Changing your mind", body: "Removing an item puts the money saved for it back into its budget's current period, as \"Returned from wishlist savings\". If you lower an item's price below what's saved, or it costs less when you buy it, the extra goes back the same way. Restoring an item from Recently Deleted takes its savings back."),
            Part(heading: "Pausing", body: "\"Pause saving\" in an item's Edit screen stops new contributions. What's saved stays saved."),
            Part(heading: "On Home and the Calendar", body: "Upcoming contributions count toward \"Estimated\" and show as hollow gold rings on the Calendar. The Wishlist tile on Home shows the item closest to being paid for."),
        ]),
        HelpTopic(id: "trips", icon: "cart.fill", title: "Shopping trips", summary: "See what's left on your Lock Screen while you shop.", sections: [
            Part(body: "Turn on \"Shopping trips\" in Settings. Start a trip from its tile on Home, the + button, or the Start Shopping Trip action in Shortcuts. While it's running, your Lock Screen and Dynamic Island show how much you have left, and update every time you log a purchase."),
            Part(heading: "Following one category", body: "When starting, choose \"Only count\" to follow one category, like Shopping. The trip then shows what's left of that category's limit, and only purchases in it count toward the trip. If your budget as a whole has less left than the category, the trip shows the budget's amount instead (labeled \"Left to spend\"), because staying under a category limit doesn't help if the budget runs out. Only categories with a limit in that budget can be chosen (turn on Category limits, then use Set limits on the budget's page)."),
            Part(heading: "What counts", body: "Purchases you log while the trip is running (in its budget, and its category if you chose one). Bills that are paid automatically or checked off during the trip, and wishlist savings, aren't shopping, so they don't count toward the trip. Everything still counts toward your budget as usual."),
            Part(heading: "Wishlist items", body: "Buying a wishlist item during a trip counts as a trip purchase. \"Spent this trip\" shows the full price you paid, like a receipt, but what's left only goes down by the part you hadn't already saved.", example: "Shoes cost $100 and you'd saved $70: the trip total goes up by $100, and what's left goes down by $30."),
            Part(heading: "Logging during a trip", body: "Tap \"Log purchase\" on the Live Activity to jump straight to Log spending with the budget and category filled in. Logging through a Shortcut, like a one-tap button, updates the trip too."),
            Part(heading: "Ending", body: "Tap End on the Live Activity, on the banner at the top of Home, or on the trip's page. Swiping the Live Activity away from your Lock Screen ends the trip too. You'll see a summary like \"Trip total $86.40 across 4 purchases\". Trips end on their own after 8 hours, which is as long as iOS keeps a Live Activity running. Only one trip runs at a time, and past trips are kept so you can look back at them."),
            Part(heading: "If it doesn't appear", body: "Check that Live Activities are allowed: iPhone Settings → Your Budget → Live Activities. The trip still works inside the app either way. The Live Activity updates whenever the app or one of its Shortcuts runs, but not on its own while the app is closed."),
        ]),
        HelpTopic(id: "streaks", icon: "flame.fill", title: "No-spend streaks", summary: "How streaks are counted, and what doesn't break them.", sections: [
            Part(body: "Turn on \"No-spend streaks\" in Settings. A streak is two or more days in a row without buying anything that counts. Today counts as soon as it starts, so the streak grows each day you don't spend, and a purchase that counts resets it to 0 right away."),
            Part(heading: "What breaks a streak", body: "Everyday purchases, in any budget. These never break it: bills and subscriptions (automatic or checked off), paying back money you owe, wishlist savings, transfers between budgets, and income. Buying a wishlist item does count, unless its category or item is excluded."),
            Part(heading: "What doesn't count", body: "On the streak page, tap \"What doesn't count\" to pick essentials that won't break a streak: whole categories, single items like Gas or Groceries, or whole budgets (handy for a business budget). Nothing is excluded to start with, since everyone's categories are different."),
            Part(heading: "Always up to date", body: "Streaks are worked out from your purchases every time, so they're never out of date. Deleting a purchase brings a streak back, logging a forgotten purchase for an earlier day can break a past streak, and changing what doesn't count updates everything right away. Counting starts from the first day you used the app."),
            Part(heading: "On the calendar", body: "A soft orange band behind the dates joins up the days of each streak (two days or more), so you can see how long each one lasted and where it broke."),
            Part(heading: "The streak page", body: "Shows your current streak, your longest streak, your most recent streak and the purchase that ended it, plus the last 30 days as dots (filled for days without spending that counts)."),
            Part(heading: "Encouragement", body: "The day a streak reaches 2 days you'll get a notification at your notification time, then one every day it keeps going, with special ones at 7, 14 and 30 days. They stop if a purchase breaks the streak and start again with the next one."),
        ]),
        HelpTopic(id: "widgets", icon: "rectangle.3.group.fill", title: "Widgets", summary: "What each widget shows and how it stays up to date.", sections: [
            Part(heading: "Budget Ring", body: "Like the ring on Home: what's left in the middle, spending by category around it. The medium size adds Spent, Left, and when your next paycheck comes or your budget resets."),
            Part(heading: "Left to Spend", body: "What's left, out of your total. Under it: \"Payday in 4 days\" for a Full budget with a paycheck, otherwise \"Resets in 12 days\" (when the budget period ends)."),
            Part(heading: "Spent", body: "What you've spent this period (or this week, month or year for Overview, following the choice on Home), and how that compares with all of last time, in green if it's less and red if it's more."),
            Part(heading: "No-Spend Streak and Next Paycheck", body: "Your current streak and your longest one, and the days until your next paycheck across all budgets. Both come in Lock Screen sizes, including the line above the clock."),
            Part(heading: "Recent Activity", body: "Your latest spending, income and transfers: 3 in the small size, 4 in medium and 8 in large."),
            Part(heading: "Overview or one budget", body: "Budget Ring, Left to Spend and Spent can follow all your budgets together (Overview, the default) or just one. Press and hold the widget and tap Edit Widget to choose."),
            Part(heading: "Tapping a widget", body: "A widget that follows one budget opens that budget's page. Recent Activity opens All activity. The rest open Home."),
            Part(heading: "Staying up to date", body: "Widgets update whenever the app or one of its Shortcuts saves something. Days left, streaks and new budget periods change on their own at midnight, even if you haven't opened the app. Things the app adds by itself, like an automatic bill, show up once the app (or a Shortcut) next runs."),
        ]),
        HelpTopic(id: "watch", icon: "applewatch", title: "Apple Watch", summary: "What the watch shows, and how it stays in step with your iPhone.", sections: [
            Part(heading: "The main screen", body: "What's left this period in the budget you choose (or Overview, for all of them), out of the total, with a Log button. Tap the list button at the top to choose. Swipe up for your 10 latest entries. Your no-spend streak shows under the Log button when streaks are on."),
            Part(heading: "Same rules as the app", body: "Purchases from the watch are added by your iPhone, exactly like the Log Spending Shortcut: the same sales tax, the same categories, and they count toward your budget, limits and streak like anything else. New purchases go to the budget on the watch's main screen, or your first budget when it shows Overview."),
            Part(heading: "Away from your iPhone", body: "The watch gets its numbers from your iPhone, so it works whether iCloud sync is on or off. If your iPhone isn't nearby, purchases wait on the watch (it says \"Waiting for iPhone\") and are taken off what's left right away. They're added as soon as your iPhone is back in range."),
            Part(heading: "Undo", body: "Undo right after logging takes it back. If your iPhone already added it, it moves to Recently Deleted, like deleting it in the app."),
            Part(heading: "Complications", body: "Left to Spend shows the share of the budget that's left as a percentage, never an amount. Your Budget shows only the app's symbol, so nothing private shows on an always-on display. No-Spend Streak shows your current streak. They follow the budget on the watch's main screen."),
            Part(heading: "Siri", body: "Say \"Log spending in Your Budget\" to your watch. Siri asks how much and logs it under Other, in the budget on the watch's main screen. For a category, use the Log button."),
        ]),
        HelpTopic(id: "tiles", icon: "square.grid.2x2", title: "Home tiles", summary: "The small cards under your budget.", sections: [
            Part(body: "Below the big card on Home, small tiles give you a quick look at other things. With Multiple budgets on, your other budgets come first. Then there's a tile for each feature you've turned on: Wishlist, Money owed, Next paycheck (once you've added a paycheck), Bills this week, Shopping trip and No-spend streak. Tap a tile to open it."),
            Part(heading: "Empty spots", body: "Tiles come in pairs. If one is left over, the spot next to it offers \"New budget\" (with Multiple budgets on) or \"Turn on more features\", which opens Settings at the feature switches. With no features on, Home stays as just your budget."),
        ]),
        HelpTopic(id: "split", icon: "chart.pie", title: "Splitting income between budgets", summary: "How percentage splits and auto-fill work.", sections: [
            Part(body: "With more than one budget, expected income can be split between them by percentage, like 50% to Personal and 50% to Business. Each budget gets its share every time the income arrives."),
            Part(heading: "Getting to 100%", body: "The percentages must add up to 100%. If you're short by 15% or less, the app shares the gap evenly between the budgets you filled in and tells you what it added. If you're short by more than 15%, or over 100%, you'll be asked to fix the numbers.", example: "30% + 30% + 30% = 90%. The app adds 3.33% to each, giving 33.33% + 33.33% + 33.34%."),
            Part(heading: "Leaving budgets out", body: "Leave a budget empty or at 0% and it isn't part of the split."),
            Part(heading: "If a budget is deleted", body: "A deleted budget's share goes to the first budget in the split instead, so no income goes missing."),
            Part(heading: "Split or transfer?", body: "A split divides income as it arrives, so each budget simply receives its share as income. A transfer moves money that's already in a Full budget to another budget, once or on a schedule. Use a split when a paycheck really belongs to several budgets, and a transfer when you want to set money aside, like putting $200 of each paycheck into savings."),
        ]),
        HelpTopic(id: "transfers", icon: "arrow.triangle.swap", title: "Transfers between budgets", summary: "Moving money from one budget to another.", sections: [
            Part(body: "A transfer moves money from a Full budget to any of your other budgets. It's not spending and not income: it lowers what's left in the budget it comes from and raises it in the budget it goes to.", example: "Personal (Full) has $900 left. Move $200 to Savings: Personal has $700 left and Savings has $200 more. Nothing is added to Spent or Income in either one."),
            Part(heading: "Which budgets", body: "Only Full budgets can move money out, since their money comes from income you've actually received. Any budget can receive it."),
            Part(heading: "Into a Basic budget", body: "A Basic budget's limit goes up by the amount moved, for the period the money arrives in.", example: "Fun money has a $75 weekly limit. Move $20 into it on Friday and that week's limit is $95. Next week it's back to $75."),
            Part(heading: "Where it shows", body: "In both budgets' activity (\"Moved to Savings\" in one, \"Moved from Personal\" in the other) and as \"Moved in\" or \"Moved out\" under the budget's numbers. Transfers don't appear in categories, don't count as spending, and never break a no-spend streak."),
            Part(heading: "Not enough left?", body: "You can still move it. The app warns you first, and the budget it came from shows as over budget."),
            Part(heading: "Repeating transfers", body: "Set one up from a Full budget's page under Transfers. It repeats like a bill, with the same choices: how often, a due date, and an optional end. \"Move automatically\" moves it on each date by itself. With it off, it waits on your check-off list until you mark it as moved, and you can be reminded on the day. Scheduled transfers still to come this period are included in the \"After upcoming bills\" line."),
            Part(heading: "Rollover", body: "With rollover on, money moved in or out carries forward like any other leftovers."),
            Part(heading: "The overview", body: "Transfers between budgets cancel out when all your budgets are added together, since the money is still yours."),
            Part(heading: "If a budget is deleted", body: "Money already moved stays moved. Repeating transfers into a deleted budget wait, and catch up if you restore it from Recently Deleted. Deleting the budget the money came from also hides its transfers, until it's restored."),
        ]),
        HelpTopic(id: "periods", icon: "arrow.clockwise", title: "Budget periods & rollover", summary: "When budgets start over, and carrying money forward.", sections: [
            Part(heading: "Budget periods", body: "A budget period can be a week (starting on a weekday you pick), 2 weeks (from a start date), a month, a year, or a custom length (so many days, weeks or months). Monthly periods start on the 1st by default, but can start on any date, like the 15th, or a weekday like \"the first Monday\". When a period ends, the next one begins. Home shows how many days are left with \"Period ends in X days\"."),
            Part(heading: "Short months", body: "If a monthly period starts on the 29th, 30th or 31st, months without that day start the period on their last day instead."),
            Part(heading: "Rollover", body: "With \"Roll over leftovers\" on, money you didn't spend is added to the next period, and overspending is taken from it. It starts counting from the period you turn it on in (turning it off and on again starts fresh), and uses the budget's current limit for past periods."),
            Part(heading: "Looking back", body: "On a budget's page, use the arrows beside the dates to see past periods. Each past period has a recap."),
        ]),
        HelpTopic(id: "recaps", icon: "chart.bar.doc.horizontal", title: "Recaps", summary: "A simple look back at each finished period.", sections: [
            Part(body: "Every finished period has a recap. Go back a period on a budget's page and tap \"See the recap\". For the first 3 days of a new period, the budget's page offers the one that just ended. There's no notification."),
            Part(heading: "What's in it", body: "What you ended with (or how far over you went), then what made up the period: income for Full budgets (or the limit for Basic budgets), anything rolled over, money moved in or out, and what you spent."),
            Part(heading: "Bills on their own", body: "Bills, subscriptions and money you paid back are shown as one line, \"Bills & subscriptions\", because they're the same every time. The categories below them are your everyday spending, which is where you can actually cut back."),
            Part(heading: "Compared with last time", body: "Each line shows how it changed from the period before, like \"↑ $85 vs September\". The category that grew the most is pointed out at the top. If nothing was logged in the period before (like a budget's first period), there's nothing to compare with, so it shows the amounts only."),
            Part(heading: "Tap to see more", body: "Tap a category to see its purchases, largest first, and how they split between items, like Groceries vs Dining out. Tap \"Bills & subscriptions\" to see each bill."),
        ]),
        HelpTopic(id: "year", icon: "sparkles", title: "Year in review", summary: "A look back at a whole year.", sections: [
            Part(body: "Settings → Year in review shows any year you've logged something in, including this year so far. From December 26 to January 31, Home also shows a card for the year that's ending."),
            Part(heading: "What's in it", body: "What you spent and earned, money moved between budgets, what you set aside for your wishlist, a bar for each month (the busiest month is highlighted), and where it went: bills on their own, then each category, compared with the year before. Tap any line for its purchases."),
            Part(heading: "All budgets or one", body: "It starts with all your budgets together. Use the menu at the top to see one budget on its own, including money moved in and out of it."),
            Part(heading: "Highlights", body: "Your longest no-spend streak in that year (with streaks on, for all budgets) and the things you bought from your wishlist."),
            Part(heading: "Calendar years", body: "Years run from January 1 to December 31, whatever your budget periods are."),
        ]),
        HelpTopic(id: "alerts", icon: "exclamationmark.bubble.fill", title: "Spending alerts", summary: "A heads-up before you run out.", sections: [
            Part(body: "Turn on \"Spending alerts\" in Settings to get a notification when you've spent 50%, 80% and 100% of a budget. With category limits on, each category with a limit gets them too."),
            Part(heading: "Your own warning", body: "The middle alert is 80% to start. Change it with \"Warn me at\" under the switch, anywhere from 55% to 95%. The 50% and 100% alerts are always included."),
            Part(heading: "When they come", body: "Right away, the moment a purchase (or an automatic bill) crosses the line. Each one comes once per budget period. If one purchase crosses two lines at once, you only get the higher one.", example: "A $1,000 budget at $400 spent. You log $450 more: you get the 80% alert, not the 50% one as well."),
            Part(heading: "Full budgets", body: "Measured against what you can spend this period: income received, plus anything rolled over or moved in. A Full budget with nothing to spend yet doesn't send alerts."),
            Part(heading: "Turning them on", body: "Lines you've already passed this period aren't sent when you first turn alerts on, so you don't get a pile of old news."),
            Part(heading: "Needs Reminders on", body: "Alerts are notifications, so Settings → Reminders has to be on for them to arrive."),
        ]),
        HelpTopic(id: "overview", icon: "circle.circle", title: "The overview", summary: "How all your budgets are added together.", sections: [
            Part(body: "With \"Multiple budgets\" on, the big card on Home adds all your budgets together for this week, this month or this year. Pick which with the button at the top of the card. Weeks start on Sunday, months on the 1st, and years on January 1st."),
            Part(heading: "Total budget", body: "Basic budgets count their limit once for every period that starts inside the window. Full budgets count the income they've received inside the window.", example: "Showing October: a weekly $100 budget that starts 5 weeks in October adds $500. A monthly $2,000 budget adds $2,000. A yearly budget only adds its amount in the month its year starts."),
            Part(heading: "Transfers", body: "Money moved between your budgets cancels out here, so it doesn't change the total."),
            Part(heading: "Spending", body: "Everything spent inside the window counts at its real date, whatever budget it belongs to. A yearly bill shows in full in the month it's due, and a weekly bill shows 4 or 5 times in a month."),
            Part(heading: "The two rings", body: "The outer ring shows spending by budget, in each budget's color. The inner ring shows the same spending by category. Each budget's own card further down follows that budget's own period, not the overview's window."),
        ]),
        HelpTopic(id: "tax", icon: "percent", title: "Sales tax", summary: "Let the app add tax to prices for you.", sections: [
            Part(body: "Turn on \"Sales tax\" in Settings and enter your rate. The app won't turn it on without a rate. Then you can type prices before tax and turn on \"Add sales tax\" to have it added for you."),
            Part(heading: "Your rate", body: "Use one combined rate. If your area has more than one sales tax, add them together. Decimals work too, like 8.875%.", example: "5% GST + 7% PST = 12%."),
            Part(heading: "Logging a purchase", body: "When logging spending, check \"Add sales tax\". You'll see the breakdown as you type, like \"$10.00 + $1.30 tax = $11.30\". The total with tax is what counts toward your budget and shows in your lists. It starts unchecked each time."),
            Part(heading: "Bills", body: "Bills have an \"Add sales tax\" switch too. It's useful for subscriptions that show their price before tax, like AppleCare in your iPhone's Subscriptions list. Tax is added to every charge. For bills whose amount changes, it's added to whatever you enter each time."),
            Part(heading: "Changing the rate", body: "Purchases you've already logged keep the rate they were logged with. Bills set to add tax use the new rate from their next charge."),
            Part(heading: "Income", body: "Tax is never added to income."),
        ]),
        HelpTopic(id: "categories", icon: "square.grid.2x2.fill", title: "Categories & limits", summary: "Organizing spending and category limits.", sections: [
            Part(body: "Categories are shared by all your budgets. The starting ones are only suggestions. You can rename, recolor, reorder or delete any of them, and add your own. Each category can have items (like Groceries inside Food) that you can pick when logging."),
            Part(heading: "Other", body: "Picking a category is optional. Anything without one is grouped as \"Other\"."),
            Part(heading: "Category limits", body: "In the Categories tab, tap \"Set category limits\" (or open a budget and tap \"Set limits\"). If category limits are off, the button says \"Turn on category limits\", and saving a limit turns them on. You can also tap a budget under Limits on a category's page. Each budget can give a category its own limit, like $400 for Food in Personal and $100 in Business. Limits start over with each new budget period."),
            Part(heading: "Rolling over a category", body: "Each category limit has its own \"Roll over leftovers\" switch in \"Set limits\". Money you don't spend in that category is added to its next limit, and overspending is taken off it. It starts from the period you turn it on in.", example: "Give Tech $100 a month with rollover on. Spend nothing for two months and Tech has $300 available in the third month."),
            Part(heading: "Category rollover and your total", body: "Category rollover only changes that category's limit, not the budget's total. Spending the $300 you saved for Tech still comes out of that month's overall budget. To carry money forward in the overall budget too, turn on rollover for the budget itself in its Edit screen."),
            Part(heading: "Limits adding up to more than the budget", body: "That's allowed. The app shows a gentle warning, because hitting every limit would put you over budget."),
            Part(heading: "Deleting a category", body: "Its spending shows as \"Other\". Restore it from Recently Deleted within 30 days and everything moves back."),
        ]),
        HelpTopic(id: "calendar", icon: "calendar", title: "The calendar", summary: "What the lines and dots mean.", sections: [
            Part(heading: "Streaks", body: "With No-spend streaks on, a soft orange band behind the dates connects the days of each streak."),
            Part(heading: "Lines", body: "A colored line under a date means a budget starts a new period that day, in that budget's color. If several budgets start a new period the same day, the line is split into pieces."),
            Part(heading: "Dots", body: "Filled dots are things you've spent, colored by category. Green dots are income, and blue dots are money moved between budgets. Hollow rings are bills, income or transfers still to come. If there are more than three, a + appears. Tap the day to see everything."),
            Part(heading: "Filters", body: "Use the buttons above the calendar to show only one budget, one category or one type (spending, income or transfers). The dots and each day's list follow the filter. No-spend streaks always show in full."),
            Part(heading: "What's shown", body: "Upcoming items only show while they still count. A check-off bill from a period that has already ended disappears, because it no longer counts."),
        ]),
        HelpTopic(id: "deleted", icon: "trash.fill", title: "Recently Deleted", summary: "How long deleted things are kept.", sections: [
            Part(heading: "Spending, income and bills", body: "Kept until their budget period ends, but always for at least 3 days.", example: "A monthly budget's period ends at the end of the month (the next starts on the 1st). Delete something on the 10th and it's kept until the 1st. Delete it on the 31st and it's kept for 3 days, until the 3rd."),
            Part(heading: "Budgets, categories, items and people", body: "Kept for 30 days. Deleting a budget also hides its spending and bills, and restoring it brings them all back."),
            Part(heading: "Data from before an import", body: "Importing a backup saves a copy of what was in the app first. It's kept for 30 days (at most 3 copies). \"Erase all data\" removes these copies too."),
            Part(heading: "Restoring", body: "Go to Settings → Recently Deleted and swipe left on anything to restore it, or to delete it forever right away."),
        ]),
        HelpTopic(id: "reminders", icon: "bell.fill", title: "Reminders", summary: "Every notification the app can send.", sections: [
            Part(heading: "Only what matters", body: "The app only sends the notifications listed here, about things you've set up. It never sends ads or reminders just to get you to open it."),
            Part(heading: "Notification time", body: "Notifications come at 9 AM unless you change it in Settings → Notification time. That covers due-date reminders, \"Not yet\" reminders, income you logged ahead of time, and no-spend streak encouragement. The only exception is the reminder before a budget period ends (6 PM the evening before)."),
            Part(heading: "No-spend streaks", body: "With No-spend streaks on, you get a notification the day a streak reaches 2 days, then one every day it keeps going, with extra-special ones at 7, 14 and 30 days. A purchase that breaks the streak stops them until a new streak starts."),
            Part(heading: "Due-day reminders", body: "At your notification time on the due day of any check-off bill or income with \"Remind me on the due date\" on: \"Did you pay…?\", \"Did Alex pay…?\", \"Log your paycheck\" or, for a check-off transfer, \"Time to move $200 to Savings\"."),
            Part(heading: "Before a period ends", body: "At 6 PM the day before a budget period ends, if anything is still waiting to be checked off, so it can count before the period ends."),
            Part(heading: "Estimates", body: "If you entered an estimate, the due-day reminder says so, like \"You estimated $850. Tap to enter the real amount.\" Income logged with a future date gets a reminder at your notification time on that day (or at the time you logged it for, if later)."),
            Part(heading: "Spending alerts", body: "With Spending alerts on, a notification when spending reaches 50%, your chosen percentage (80% to start) and 100% of a budget or category limit. They come right away, once per period."),
            Part(heading: "Not yet", body: "Tapping \"Not yet\" sends one more reminder at your notification time the next day."),
            Part(heading: "Automatic items", body: "Automatic bills and salaries don't send reminders. They just count on their date."),
            Part(heading: "Turning them off", body: "Settings → Reminders turns off all notifications. Each bill also has its own reminder switch."),
        ]),
        HelpTopic(id: "shortcuts", icon: "square.on.square", title: "Shortcuts & Siri", summary: "What Shortcuts are, and every action Your Budget adds.", sections: [
            Part(heading: "What Shortcuts are", body: "Shortcuts is a free Apple app that comes with your iPhone. A shortcut is a list of steps (called actions) that run one after another when you tap it, ask Siri, press your Action button, or when something happens, like arriving home. Apps add their own actions, and the output of one action can be passed into the next."),
            Part(heading: "Making a shortcut", body: "Open the Shortcuts app, tap +, then tap Add Action and search for \"Your Budget\" to see its actions. Tap an action to add it, then tap the blue words in it to fill in details. Anything you leave empty is asked when the shortcut runs. Name the shortcut at the top, and you're done."),
            Part(heading: "Where to run them", body: "From the Shortcuts app, as an icon on your Home Screen (share the shortcut → Add to Home Screen), with the Action button (Settings → Action Button → Shortcut), with Back Tap (Settings → Accessibility → Touch → Back Tap), or by saying its name to Siri."),
            Part(heading: "Logging actions", body: "Log Spending: amount, what it was spent on (a category, or an item inside one, like Fast food), budget, note, date (empty means right now), and Add Sales Tax. Log Income: amount, budget, note and date. A future date is saved as an estimate, just like in the app. Log Money Owed: they owe me or I owe them, how much, who (linked to People when the name matches), what it's for, due date (empty means a week from today), budget, Counts Toward Spending Money (turn it off to only track it, in either direction) and Remind Me. It's the same as \"Add money owed\" in the app, so it stays on your check-off list until it's paid. All three save without opening the app."),
            Part(heading: "Question actions", body: "Get Left to Spend, Get Spent This Period and Get Days Until Payday say the answer and also pass the number on, so later actions can use it, like showing it in a notification."),
            Part(heading: "Wishlist actions", body: "Get Wishlist gives back every item you haven't bought, each with details: Name, Price, Saved, Amount Left, Percent Saved, Date Added, Estimated Finish Date, Link and Budget. Use \"Get Details of\" or \"Repeat with Each\" to work with them. Add Money to Wishlist Item, Add to Wishlist and Buy from Wishlist do the same as their buttons in the app, and accept an item straight from Get Wishlist."),
            Part(heading: "Shopping trip actions", body: "Start Shopping Trip (optionally in one budget, following one category with a limit) and End Shopping Trip. Starting one from a Shortcut also starts its Live Activity."),
            Part(heading: "Ask Siri", body: "These work without any setup: \"Log Fast food in Your Budget\" (Siri asks how much), \"Log spending in Your Budget\", \"How much do I have left in Your Budget\", \"How much have I spent in Your Budget\", and \"When is my next paycheck in Your Budget\". Any item, category or budget name works in place of Fast food."),
        ]),
        HelpTopic(id: "icloud", icon: "icloud.fill", title: "iCloud sync", summary: "Keeping your data safe and the same on every device.", sections: [
            Part(body: "With iCloud sync on (it starts on), everything you enter (budgets, spending, bills, categories, people, wishlist and so on) is kept in your private iCloud, as well as on this iPhone. Only you can see it. Your settings sync too, like your accent color, which features are on and the tax rate."),
            Part(heading: "If you delete the app or get a new phone", body: "Install Your Budget again while signed in to the same iCloud account, and open it. Your data comes back from iCloud by itself after a moment. Setup is skipped as soon as it arrives, so give it a few seconds on the first screen before setting up a new budget."),
            Part(heading: "On more than one device", body: "Changes show up on your other devices on their own, usually within a few seconds while they're online. If both devices made the starting categories before they synced, the matching ones are merged into one, with everything in them kept."),
            Part(heading: "Turning it off", body: "Settings → iCloud sync. It takes effect after you close and reopen the app. Your data stays on this iPhone, and the copy in iCloud is kept, so turning sync back on picks up where you left off."),
            Part(heading: "Erasing and importing", body: "With sync on, \"Erase all data\" and importing a backup change your data everywhere: in iCloud and on your other devices too."),
            Part(heading: "iCloud and backups", body: "iCloud keeps your devices in step and safe if your phone is lost. A backup is a file you keep, to go back to how things were at a certain time. It's still a good idea to export one now and then."),
            Part(heading: "If it doesn't sync", body: "Make sure you're signed in to iCloud (iPhone Settings → your name) and that iCloud Drive is allowed some space. Settings → iCloud sync shows a warning if iCloud isn't available."),
        ]),
        HelpTopic(id: "data", icon: "lock.fill", title: "Your data, backups & currency", summary: "Privacy, backups, and the currency symbol.", sections: [
            Part(heading: "Private", body: "Everything you enter is stored on this iPhone and, with iCloud sync on, in your own private iCloud, where only you can see it. The app never connects to your bank and never sends your information to anyone else."),
            Part(heading: "Accent color", body: "Settings → Accent color changes the color of buttons, links and switches. Every option is tuned to stay easy to read in light and dark mode. Income amounts always stay green."),
            Part(heading: "Currency symbol", body: "Settings → Currency symbol changes the symbol shown next to amounts, like $ or €. It only changes the symbol. Nothing is converted."),
            Part(heading: "Backups", body: "Settings → Your data → \"Export a backup\" saves everything (budgets, spending, bills, estimates, categories, people, Recently Deleted and your settings) into one file. Save it to Files, or AirDrop or email it to yourself."),
            Part(heading: "Restoring a backup", body: "Settings → Your data → \"Import a backup\", then pick the file. You'll see what's in it before anything changes. Importing replaces everything currently in the app. On a brand-new install, tap \"Restore from a backup\" on the welcome screen."),
            Part(heading: "Changed your mind after importing?", body: "Before an import replaces your data, the app saves a copy of what was there. Find it in Settings → Recently Deleted under \"Before an import\" for 30 days. Swipe left to bring it back (what's in the app at that point is saved too, so you can switch back again), or to share it as a backup file. Nothing is saved if the app was empty, and only the 3 most recent copies are kept. They're small, usually well under a megabyte."),
            Part(heading: "Older backups", body: "Backups made with any earlier version of Your Budget can always be imported into newer versions. Automatic bills and paychecks that came due since the backup was made are added when you restore it."),
            Part(heading: "Export to a spreadsheet", body: "Settings → Your data → \"Export to a spreadsheet\" makes a CSV file of your activity, for everything or a range of dates. Each row has the date, time, type (spending, income, transfer or wishlist savings), amount, tax, any amount paid from wishlist savings, category, item, budget, where a transfer went, note and who it was with. Amounts are always positive; the type says which way the money went. It opens in Numbers, Excel or Google Sheets."),
            Part(heading: "Spreadsheet or backup?", body: "A spreadsheet is a copy for reading and can't be imported back. Estimates aren't included, since they haven't happened yet. To keep everything safe or move to a new phone, use \"Export a backup\"."),
            Part(heading: "Off to start", body: "Every feature beyond a basic budget starts off, so the app stays simple until you want more. If something seems to be missing, like adding a bill, check the switches under \"Features\" in Settings."),
            Part(heading: "Turning features off", body: "Turning off a feature in Settings only hides it. Anything you've added keeps working and counting. The only exception is \"Multiple budgets\", which can only be turned off once you're down to one budget."),
        ]),
    ]
}
