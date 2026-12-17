import SwiftUI

struct RingSegment: Identifiable {
    let id: String
    let color: Color
    let value: Double
}

/// An outline pie chart. Colored arcs show what's been spent; the faint track is what's left.
/// When spending passes the total, the ring fills and a red arc wraps around for the amount over.
struct RingLayer: View {
    let segments: [RingSegment]
    let total: Double
    var lineWidth: CGFloat
    var trackColor: Color = .primary.opacity(0.08)

    @State private var progress: CGFloat = 0

    private var spent: Double { segments.reduce(0) { $0 + max(0, $1.value) } }

    /// Each segment's [start, end] as a fraction of the circle.
    private var arcs: [(RingSegment, CGFloat, CGFloat)] {
        let denominator = max(total, spent, 0.0001)
        var cursor: CGFloat = 0
        var result: [(RingSegment, CGFloat, CGFloat)] = []
        for segment in segments where segment.value > 0 {
            let length = CGFloat(segment.value / denominator)
            result.append((segment, cursor, cursor + length))
            cursor += length
        }
        return result
    }

    private var overFraction: CGFloat {
        guard spent > total else { return 0 }
        guard total > 0 else { return 1 }
        return min(1, CGFloat((spent - total) / total))
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke(trackColor, lineWidth: lineWidth)
            ForEach(Array(arcs.enumerated()), id: \.offset) { index, arc in
                let gap: CGFloat = arcs.count > 1 ? 0.004 : 0
                Circle()
                    .trim(from: arc.1 * progress, to: max(arc.1 * progress, arc.2 * progress - gap))
                    .stroke(arc.0.color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .butt))
                    .rotationEffect(.degrees(-90))
            }
            if overFraction > 0 {
                Circle()
                    .trim(from: 0, to: overFraction * progress)
                    .stroke(Theme.danger, style: StrokeStyle(lineWidth: lineWidth * 0.55, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .shadow(color: .black.opacity(0.25), radius: 3)
            }
        }
        .padding(lineWidth / 2)
        .onAppear {
            withAnimation(.spring(duration: 0.9, bounce: 0.1)) { progress = 1 }
        }
    }
}

/// Ring with an optional second ring inside it.
struct RingView<Center: View>: View {
    let outer: [RingSegment]
    var inner: [RingSegment]? = nil
    let total: Double
    var lineWidth: CGFloat = 16
    @ViewBuilder var center: () -> Center

    var body: some View {
        ZStack {
            RingLayer(segments: outer, total: total, lineWidth: lineWidth)
            if let inner {
                RingLayer(segments: inner, total: total, lineWidth: lineWidth * 0.6)
                    .padding(lineWidth + 6)
            }
            center()
                .padding(inner == nil ? lineWidth + 8 : lineWidth * 2.2 + 10)
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

extension Array where Element == CategorySpend {
    var ringSegments: [RingSegment] {
        map { RingSegment(id: $0.id, color: $0.color, value: $0.amount) }
    }
}

extension Array where Element == BudgetSpend {
    var ringSegments: [RingSegment] {
        map { RingSegment(id: $0.id.uuidString, color: $0.budget.color, value: $0.amount) }
    }
}

extension CategorySpend {
    var color: Color { isSavings ? Theme.savings : category.color }
    var name: String { isSavings ? "Wishlist savings" : category.displayName }
    var icon: String { isSavings ? "gift.fill" : category.iconName }
}
