import BaselineCore
import SwiftUI

/// Label on the left, figure and its comparison on the right.
struct MetricRow: View {
    var label: String
    var value: String
    var unit: String?
    var note: String?
    var noteColor: Color = Theme.muted

    var body: some View {
        HStack(alignment: .center, spacing: Theme.Space.m) {
            Text(label)
                .font(.body15)
                .foregroundStyle(Theme.secondary)
            Spacer(minLength: Theme.Space.s)
            VStack(alignment: .trailing, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(value).font(.figure).foregroundStyle(Theme.text)
                    if let unit { Text(unit).font(.label).foregroundStyle(Theme.muted) }
                }
                if let note {
                    Text(note).font(.caption12).foregroundStyle(noteColor)
                }
            }
        }
        .padding(.vertical, Theme.Space.m)
        .accessibilityElement(children: .combine)
    }
}

/// Rows inside one card, separated by hairlines.
struct RowGroup<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) {
            Group(subviews: content) { subviews in
                ForEach(Array(subviews.enumerated()), id: \.offset) { index, subview in
                    if index > 0 { Rectangle().fill(Theme.hairline).frame(height: 1) }
                    subview
                }
            }
        }
        .padding(.horizontal, Theme.Space.l)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
            .strokeBorder(Theme.hairline, lineWidth: 1))
    }
}

/// Colors a change by whether it is good for the user, not by its sign.
enum ChangeTone {
    static func color(for comparison: BaselineComparison, higherIsBetter: Bool) -> Color {
        let z = higherIsBetter ? comparison.zScore : -comparison.zScore
        if z > 0.75 { return Theme.recoveryHigh }
        if z < -0.75 { return Theme.recoveryLow }
        return Theme.muted
    }
}

/// The live sync indicator: a dot that is solid while data is fresh.
struct SyncStatus: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            HStack(spacing: 6) {
                Circle()
                    .fill(dotColor(now: context.date))
                    .frame(width: 6, height: 6)
                Text(text(now: context.date))
                    .font(.caption12)
                    .foregroundStyle(Theme.muted)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func text(now: Date) -> String {
        switch model.syncState {
        case .backfilling(let done, let total): "Reading history \(done) of \(total) days"
        case .updating: "Updating from Apple Health"
        case .unavailable: "Apple Health is not available on this device"
        case .idle:
            if let last = model.lastUpdate { "Live · updated \(Format.relative(last, now: now))" } else { "Not synced yet" }
        }
    }

    private func dotColor(now: Date) -> Color {
        switch model.syncState {
        case .backfilling, .updating: Theme.strain
        case .unavailable: Theme.recoveryLow
        case .idle:
            if let last = model.lastUpdate, now.timeIntervalSince(last) < 3 * 3600 { Theme.recoveryHigh } else { Theme.muted }
        }
    }
}
