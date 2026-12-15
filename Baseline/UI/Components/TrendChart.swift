import Charts
import SwiftUI

struct TrendPoint: Identifiable {
    var day: Date
    var value: Double
    var color: Color? = nil
    var id: Date { day }
}

/// A smooth line over muted gridlines, with the user's normal range drawn behind it.
struct TrendChart: View {
    enum Style { case line, bars }

    var points: [TrendPoint]
    var color: Color
    var style: Style = .line
    /// Mean ± one standard deviation of the series, drawn as a band.
    var normalRange: ClosedRange<Double>?
    var yDomain: ClosedRange<Double>?
    var format: (Double) -> String = { Format.number($0) }
    var height: CGFloat = 200

    @State private var selected: Date?

    private var selectedPoint: TrendPoint? {
        guard let selected else { return nil }
        return points.min { abs($0.day.timeIntervalSince(selected)) < abs($1.day.timeIntervalSince(selected)) }
    }

    var body: some View {
        Chart {
            if let normalRange, let first = points.first?.day, let last = points.last?.day {
                RectangleMark(xStart: .value("Start", first), xEnd: .value("End", last),
                              yStart: .value("Low", normalRange.lowerBound),
                              yEnd: .value("High", normalRange.upperBound))
                    .foregroundStyle(Theme.raised.opacity(0.9))
            }
            ForEach(points) { point in
                switch style {
                case .line:
                    LineMark(x: .value("Day", point.day, unit: .day), y: .value("Value", point.value))
                        .interpolationMethod(.monotone)
                        .foregroundStyle(color)
                        .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
                    if points.count <= 45 {
                        PointMark(x: .value("Day", point.day, unit: .day), y: .value("Value", point.value))
                            .symbolSize(point.day == points.last?.day ? 36 : 0)
                            .foregroundStyle(color)
                    }
                case .bars:
                    BarMark(x: .value("Day", point.day, unit: .day), y: .value("Value", point.value), width: .ratio(0.6))
                        .foregroundStyle(point.color ?? color)
                        .cornerRadius(2)
                }
            }
            if let point = selectedPoint {
                RuleMark(x: .value("Selected", point.day, unit: .day))
                    .foregroundStyle(Theme.muted.opacity(0.6))
                    .lineStyle(StrokeStyle(lineWidth: 1))
                    .annotation(position: .top, spacing: 4, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                        VStack(spacing: 2) {
                            Text(format(point.value)).font(.label.monospacedDigit()).foregroundStyle(Theme.text)
                            Text(point.day.formatted(.dateTime.month(.abbreviated).day()))
                                .font(.caption12).foregroundStyle(Theme.muted)
                        }
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(Theme.raised, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
            }
        }
        .chartXSelection(value: $selected)
        .chartYScale(domain: yDomain ?? autoDomain)
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { value in
                AxisGridLine().foregroundStyle(Theme.hairline)
                AxisValueLabel {
                    if let v = value.as(Double.self) { Text(format(v)).font(.caption12).foregroundStyle(Theme.muted) }
                }
            }
        }
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                    .font(.caption12)
                    .foregroundStyle(Theme.muted)
            }
        }
        .frame(height: height)
    }

    private var autoDomain: ClosedRange<Double> {
        let values = points.map(\.value) + [normalRange?.lowerBound, normalRange?.upperBound].compactMap { $0 }
        guard let lo = values.min(), let hi = values.max() else { return 0...1 }
        let pad = max((hi - lo) * 0.15, 1)
        return style == .bars ? 0...(hi + pad) : (lo - pad)...(hi + pad)
    }
}
