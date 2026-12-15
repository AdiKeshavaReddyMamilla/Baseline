import BaselineCore
import SwiftUI

// MARK: - Recovery

struct RecoveryDetailView: View {
    @Environment(AppModel.self) private var model
    var day: Date

    var body: some View {
        let scores = model.scores(for: day)
        let recovery = scores?.recovery
        let month = model.series(endingOn: day, count: 30)

        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .center, spacing: Theme.Space.xl) {
                    ScoreDial(fraction: recovery.map { $0.score / 100 }, color: Theme.recovery(recovery?.band),
                              figure: recovery.map { "\(Int($0.score.rounded()))" } ?? "", unit: "%",
                              title: "", lineWidth: 10, figureFont: .figureLarge)
                        .frame(width: 132)
                    VStack(alignment: .leading, spacing: Theme.Space.s) {
                        Text(recovery?.band.label ?? "Not enough data").font(.heading).foregroundStyle(Theme.text)
                        if let recovery {
                            Text(Insight.recovery(recovery)).font(.label).foregroundStyle(Theme.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .padding(.top, Theme.Space.l)

                if let recovery {
                    SectionLabel("What moved it")
                    ContributionList(contributions: recovery.contributions).card()
                }

                let hrvPoints = month.compactMap { pair in
                    pair.inputs.overnightHRV.map { TrendPoint(day: pair.inputs.day, value: $0) }
                }
                if hrvPoints.count > 1 {
                    SectionLabel("Heart rate variability", detail: "30 days · ms")
                    TrendChart(points: hrvPoints, color: Theme.recovery(recovery?.band),
                               normalRange: recovery?.hrv.map { ($0.mean - $0.standardDeviation)...($0.mean + $0.standardDeviation) })
                        .card()
                }

                let rhrPoints = month.compactMap { pair in
                    pair.inputs.restingHR.map { TrendPoint(day: pair.inputs.day, value: $0) }
                }
                if rhrPoints.count > 1 {
                    SectionLabel("Resting heart rate", detail: "30 days · bpm")
                    TrendChart(points: rhrPoints, color: Theme.text.opacity(0.8),
                               normalRange: recovery?.restingHR.map { ($0.mean - $0.standardDeviation)...($0.mean + $0.standardDeviation) },
                               height: 150)
                        .card()
                }

                let recoveryPoints = month.compactMap { pair in
                    pair.scores.recovery.map { TrendPoint(day: pair.inputs.day, value: $0.score, color: Theme.recovery($0.band)) }
                }
                if recoveryPoints.count > 1 {
                    SectionLabel("Recovery", detail: "30 days · %")
                    TrendChart(points: recoveryPoints, color: Theme.muted, style: .bars, yDomain: 0...100,
                               format: { Format.percent($0) }, height: 150)
                        .card()
                }
            }
            .padding(.horizontal, Theme.Space.l)
            .padding(.bottom, Theme.Space.xxl)
        }
        .screen()
        .navigationTitle("Recovery · \(Format.dayTitle(day))")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// How far each input pushed the score, as bars either side of a centre line.
struct ContributionList: View {
    var contributions: [RecoveryResult.Contribution]

    private func name(_ metric: RecoveryResult.Metric) -> String {
        switch metric {
        case .hrv: "Heart rate variability"
        case .restingHR: "Resting heart rate"
        case .sleep: "Sleep performance"
        case .respiratoryRate: "Respiratory rate"
        }
    }

    var body: some View {
        let scale = max(0.6, contributions.map { abs($0.weightedZ) }.max() ?? 0.6)
        VStack(spacing: Theme.Space.m) {
            ForEach(contributions, id: \.metric) { item in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(name(item.metric)).font(.label).foregroundStyle(Theme.secondary)
                        Spacer()
                        Text(item.weightedZ >= 0.05 ? "Raised" : item.weightedZ <= -0.05 ? "Lowered" : "Neutral")
                            .font(.caption12).foregroundStyle(Theme.muted)
                    }
                    GeometryReader { proxy in
                        let half = proxy.size.width / 2
                        let width = half * min(1, abs(item.weightedZ) / scale)
                        ZStack(alignment: .leading) {
                            Capsule().fill(Theme.raised)
                            Rectangle().fill(Theme.muted).frame(width: 1).offset(x: half)
                            Capsule()
                                .fill(item.weightedZ >= 0 ? Theme.recoveryHigh : Theme.recoveryLow)
                                .frame(width: max(2, width))
                                .offset(x: item.weightedZ >= 0 ? half : half - width)
                        }
                    }
                    .frame(height: 4)
                }
            }
        }
    }
}

// MARK: - Sleep

struct SleepDetailView: View {
    @Environment(AppModel.self) private var model
    var day: Date

    var body: some View {
        let inputs = model.inputs(for: day)
        let sleep = model.scores(for: day)?.sleep
        let night = inputs?.sleep
        let month = model.series(endingOn: day, count: 30)

        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if let night, let sleep {
                    HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
                        Text(Format.hours(night.asleep)).font(.figureHero).foregroundStyle(Theme.text)
                        Text("of \(Format.hours(sleep.need.total)) needed").font(.body15).foregroundStyle(Theme.secondary)
                    }
                    .padding(.top, Theme.Space.l)
                    Text(Insight.sleep(asleep: night.asleep, need: sleep.need))
                        .font(.body15).foregroundStyle(Theme.muted)

                    SectionLabel("Stages", detail: "\(Format.time(night.start))–\(Format.time(night.end))")
                    VStack(alignment: .leading, spacing: Theme.Space.xl) {
                        if night.hasStages { Hypnogram(night: night) }
                        StageBreakdown(night: night)
                    }
                    .card()

                    SectionLabel("Quality")
                    RowGroup {
                        MetricRow(label: "Sleep performance", value: Format.percent(sleep.performance * 100))
                        if let consistency = sleep.consistency {
                            MetricRow(label: "Consistency", value: Format.percent(consistency * 100),
                                      note: "Bed and wake times, last 4 nights")
                        }
                        MetricRow(label: "Efficiency", value: Format.percent(night.efficiency * 100),
                                  note: "Asleep share of time in bed")
                        MetricRow(label: "Disturbances", value: "\(night.disturbances)")
                    }

                    SectionLabel("Why you needed \(Format.hours(sleep.need.total))")
                    RowGroup {
                        MetricRow(label: "Baseline need", value: Format.hours(sleep.need.base))
                        MetricRow(label: "From yesterday's strain", value: "+" + Format.hours(sleep.need.fromStrain))
                        MetricRow(label: "From recent sleep debt", value: "+" + Format.hours(sleep.need.fromDebt))
                        if sleep.need.napCredit > 0 {
                            MetricRow(label: "Naps", value: "−" + Format.hours(sleep.need.napCredit))
                        }
                    }
                } else {
                    Text("No sleep recorded for this night")
                        .font(.heading).foregroundStyle(Theme.text).padding(.top, Theme.Space.l)
                    Text("Wear your Apple Watch to bed with Sleep Focus or a sleep schedule on, and stages appear here.")
                        .font(.body15).foregroundStyle(Theme.secondary)
                }

                let points = month.compactMap { pair in
                    pair.inputs.sleep.map { TrendPoint(day: pair.inputs.day, value: $0.asleep / 3600) }
                }
                if points.count > 1 {
                    SectionLabel("Hours of sleep", detail: "30 days")
                    TrendChart(points: points, color: Theme.sleep, style: .bars,
                               format: { Format.hours($0 * 3600) }, height: 160)
                        .card()
                }
            }
            .padding(.horizontal, Theme.Space.l)
            .padding(.bottom, Theme.Space.xxl)
        }
        .screen()
        .navigationTitle("Sleep · \(Format.dayTitle(day))")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Strain

struct StrainDetailView: View {
    @Environment(AppModel.self) private var model
    var day: Date

    var body: some View {
        let inputs = model.inputs(for: day)
        let scores = model.scores(for: day)
        let strain = scores?.strain ?? 0
        let month = model.series(endingOn: day, count: 30)

        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
                    Text(Format.strain(strain)).font(.figureHero).foregroundStyle(Theme.text)
                    Text(StrainLevel(strain: strain).label).font(.body15).foregroundStyle(Theme.secondary)
                }
                .padding(.top, Theme.Space.l)
                StrainTargetBar(strain: strain, target: scores?.strainTarget)
                    .padding(.top, Theme.Space.m)

                if let workouts = inputs?.workouts, !workouts.isEmpty {
                    SectionLabel("Activities")
                    RowGroup {
                        ForEach(workouts) { WorkoutRow(workout: $0) }
                    }
                }

                if let zones = inputs?.zoneMinutes, zones.reduce(0, +) > 0 {
                    SectionLabel("Heart rate zones", detail: "share of max HR")
                    ZoneBars(minutes: zones).card()
                }

                let points = month.map { TrendPoint(day: $0.inputs.day, value: $0.scores.strain,
                                                    color: $0.inputs.day == day ? Theme.strain : Theme.strain.opacity(0.45)) }
                if points.count > 1 {
                    SectionLabel("Strain", detail: "30 days")
                    TrendChart(points: points, color: Theme.strain, style: .bars, yDomain: 0...21,
                               format: { Format.strain($0) }, height: 160)
                        .card()
                }
            }
            .padding(.horizontal, Theme.Space.l)
            .padding(.bottom, Theme.Space.xxl)
        }
        .screen()
        .navigationTitle("Strain · \(Format.dayTitle(day))")
        .navigationBarTitleDisplayMode(.inline)
    }
}
