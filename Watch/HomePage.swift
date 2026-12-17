import SwiftUI

/// What's left to spend in the chosen budget (or the overview), with a big Log button.
struct HomePage: View {
    @Environment(WatchStore.self) private var store
    var onLog: () -> Void
    @State private var choosing = false

    var body: some View {
        VStack(spacing: 4) {
            if let card = store.card, let numbers = store.numbers(card) {
                LeftRing(numbers: numbers)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Spacer()
            }
            Button(action: onLog) {
                Label("Log", systemImage: "plus")
                    .font(.headline)
                    .foregroundStyle(.black)
                    .frame(maxWidth: .infinity, minHeight: 30)
                    .background(store.accent, in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 22)
            .padding(.top, 2)
            footer
        }
        .padding(.bottom, -6)
        .navigationTitle(store.card?.name ?? "Your Budget")
        .toolbar {
            if store.cards.count > 1 {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { choosing = true } label: {
                        Image(systemName: "list.bullet")
                            .foregroundStyle(.white)
                    }
                    .accessibilityLabel("Choose a budget")
                }
            }
        }
        .sheet(isPresented: $choosing) {
            BudgetChooser()
        }
    }

    @ViewBuilder
    private var footer: some View {
        let waiting = store.pending.count
        if waiting > 0 {
            Label(waiting == 1 ? "1 waiting for iPhone" : "\(waiting) waiting for iPhone", systemImage: "clock")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        } else if let snapshot = store.snapshot, snapshot.streaksOn {
            let days = snapshot.streak(on: .now)
            Label(days == 1 ? "1-day no-spend streak" : "\(days)-day no-spend streak", systemImage: "flame.fill")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
    }
}

struct LeftRing: View {
    @Environment(WatchStore.self) private var store
    var numbers: WatchStore.Numbers

    var body: some View {
        GeometryReader { proxy in
            let size = min(proxy.size.width, proxy.size.height)
            let line = max(9, size * 0.09)
            let color = numbers.isOver ? Color.red : store.accent
            ZStack {
                Circle()
                    .stroke(color.opacity(0.22), lineWidth: line)
                    .padding(line / 2)
                Circle()
                    .trim(from: 0, to: numbers.isOver ? 1 : max(0.001, numbers.fractionLeft))
                    .stroke(color, style: StrokeStyle(lineWidth: line, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .padding(line / 2)
                VStack(spacing: 0) {
                    Text(store.compact(abs(numbers.remaining)))
                        .font(.system(size: size * 0.2, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    Text(numbers.isOver ? "over" : "left of \(store.compact(numbers.available))")
                        .font(.system(size: max(11, size * 0.085)))
                        .foregroundStyle(numbers.isOver ? .red : .secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                .padding(.horizontal, line + 6)
            }
            .frame(width: size, height: size)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Picks what the main screen and complications show.
struct BudgetChooser: View {
    @Environment(WatchStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List(store.cards, id: \.id) { card in
            Button {
                store.chosenCardID = card.id
                dismiss()
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(card.name)
                            .lineLimit(1)
                        if let numbers = store.numbers(card) {
                            Text(numbers.isOver ? "\(store.compact(-numbers.remaining)) over" : "\(store.compact(numbers.remaining)) left")
                                .font(.footnote)
                                .foregroundStyle(numbers.isOver ? .red : .secondary)
                        }
                    }
                    Spacer()
                    if card.id == store.card?.id {
                        Image(systemName: "checkmark")
                            .foregroundStyle(.tint)
                    }
                }
            }
        }
        .navigationTitle("Show")
    }
}
