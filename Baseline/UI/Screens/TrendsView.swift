import BaselineCore
import SwiftUI

struct TrendsView: View {
    @Environment(AppModel.self) private var model
    @State private var range: TrendRange = .month

    enum TrendRange: String, CaseIterable, Identifiable {
        case week = "1W", month = "1M", quarter = "3M", year = "1Y", all = "All"
        var id: String { rawValue }
        var days: Int? {
            switch self {
            case .week: 7
            case .month: 30
            case .quarter: 90
            case .year: 365
            case .all: nil
            }
        }
    }

    var body: some View {
        let count = range.days ?? max(1, model.days.count)
        let series = model.series(endingOn: model.today, count: count)
        // Long ranges are averaged by week so the line stays readable.
        let bucket = count > 120 ? 7 : 1

        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Picker("Range", selection: $range) {
                    ForEach(TrendRange.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding(.top, Theme.Space.l)

                averages(series)

                chart("Recovery", unit: "%", series: series, bucket: bucket, color: Theme.recoveryHigh, domain: 0...100,
                      format: { Format.percent($0) }) { $0.scores.recovery?.score }
                chart("Heart rate variability", unit: "ms", series: series, bucket: bucket, color: Theme.recoveryHigh) {
                    $0.inputs.overnightHRV
                }
                chart("Resting heart rate", unit: "bpm", series: series, bucket: bucket, color: Theme.text.opacity(0.8)) {
                    $0.inputs.restingHR
                }
                chart("Strain", unit: "0–21", series: series, bucket: bucket, color: Theme.strain, domain: 0...21,
                      format: { Format.strain($0) }) { $0.scores.strain }
                chart("Hours of sleep", unit: "h", series: series, bucket: bucket, color: Theme.sleep,
                      format: { Format.hours($0 * 3600) }) { $0.inputs.sleep.map { $0.asleep / 3600 } }
                chart("Respiratory rate", unit: "rpm", series: series, bucket: bucket, color: Theme.secondary,
                      format: { Format.number($0, digits: 1) }) { $0.inputs.respiratoryRate }
            }
            .padding(.horizontal, Theme.Space.l)
            .padding(.bottom, Theme.Space.xxl)
        }
        .screen()
        .navigationTitle("Trends")
    }

    private func averages(_ series: [(inputs: DayInputs, scores: DayScores)]) -> some View {
        func avg(_ values: [Double]) -> Double? { values.isEmpty ? nil : values.reduce(0, +) / Double(values.count) }
        let recovery = avg(series.compactMap { $0.scores.recovery?.score })
        let strain = avg(series.map(\.scores.strain))
        let sleep = avg(series.compactMap { $0.inputs.sleep?.asleep })
        return HStack(spacing: Theme.Space.m) {
            stat("Avg recovery", recovery.map { Format.percent($0) })
            stat("Avg strain", strain.map { Format.strain($0) })
            stat("Avg sleep", sleep.map { Format.hours($0) })
        }
        .padding(.top, Theme.Space.l)
    }

    private func stat(_ label: String, _ value: String?) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            Text(label).font(.label).foregroundStyle(Theme.secondary)
            Text(value ?? "–").font(.figureLarge).foregroundStyle(Theme.text)
        }
        .card()
    }

    @ViewBuilder
    private func chart(_ title: String, unit: String, series: [(inputs: DayInputs, scores: DayScores)], bucket: Int,
                       color: Color, domain: ClosedRange<Double>? = nil,
                       format: @escaping (Double) -> String = { Format.number($0) },
                       value: ((inputs: DayInputs, scores: DayScores)) -> Double?) -> some View {
        let raw = series.compactMap { pair in value(pair).map { TrendPoint(day: pair.inputs.day, value: $0) } }
        let points = bucket > 1 ? Self.weekly(raw) : raw
        if points.count > 1 {
            SectionLabel(title, detail: unit)
            TrendChart(points: points, color: color, yDomain: domain, format: format, height: 160).card()
        }
    }

    static func weekly(_ points: [TrendPoint]) -> [TrendPoint] {
        let calendar = Calendar.current
        let groups = Dictionary(grouping: points) { calendar.dateInterval(of: .weekOfYear, for: $0.day)?.start ?? $0.day }
        return groups.map { week, items in
            TrendPoint(day: week, value: items.map(\.value).reduce(0, +) / Double(items.count))
        }
        .sorted { $0.day < $1.day }
    }
}
