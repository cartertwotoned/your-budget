import SwiftUI

/// The last 10 things logged, with purchases still waiting for the iPhone at the top.
struct RecentPage: View {
    @Environment(WatchStore.self) private var store

    var body: some View {
        List {
            ForEach(store.pending.reversed()) { log in
                ActivityRow(icon: log.icon, color: WidgetShared.hex(log.dark), title: log.label,
                            detail: "Waiting for iPhone", amount: "−" + store.money(log.total), incoming: false)
            }
            ForEach(store.snapshot?.recent ?? []) { entry in
                ActivityRow(icon: entry.icon, color: WidgetShared.hex(entry.dark), title: entry.title,
                            detail: entry.detail.isEmpty ? relative(entry.date) : entry.detail,
                            amount: entry.amountText, incoming: entry.flow == "in")
            }
            if store.pending.isEmpty && (store.snapshot?.recent.isEmpty ?? true) {
                Text("Nothing logged yet.")
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Recent")
    }

    private func relative(_ date: Date) -> String {
        Calendar.current.isDateInToday(date) ? "Today" : date.formatted(.dateTime.month(.abbreviated).day())
    }
}

struct ActivityRow: View {
    var icon: String
    var color: Color
    var title: String
    var detail: String
    var amount: String
    var incoming: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(color)
                .frame(width: 26, height: 26)
                .background(color.opacity(0.2), in: Circle())
            VStack(alignment: .leading, spacing: 1) {
                HStack(alignment: .firstTextBaseline) {
                    Text(title)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Text(amount)
                        .monospacedDigit()
                        .foregroundStyle(incoming ? Color.green : Color.primary)
                        .lineLimit(1)
                        .layoutPriority(1)
                }
                .font(.footnote.weight(.medium))
                Text(detail)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
