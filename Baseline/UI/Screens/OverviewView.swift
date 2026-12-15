import BaselineCore
import SwiftUI

struct OverviewView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var day: Date
    /// Opened from History: the day is fixed and there is no day switcher.
    var isPinned = false

    init(initialDay: Date = Calendar.current.startOfDay(for: .now), isPinned: Bool = false) {
        _day = State(initialValue: Calendar.current.startOfDay(for: initialDay))
        self.isPinned = isPinned
    }

    private var inputs: DayInputs? { model.inputs(for: day) }
    private var scores: DayScores? { model.scores(for: day) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header
                dials
                    .padding(.top, Theme.Space.xl)
                if sizeClass == .regular {
                    // iPad: the verdict and activities on the left, the measurements beside them.
                    HStack(alignment: .top, spacing: Theme.Space.l) {
                        VStack(alignment: .leading, spacing: 0) {
                            summary
                            activities
                        }
                        VStack(alignment: .leading, spacing: 0) {
                            metrics
                        }
                    }
                    .padding(.top, Theme.Space.xl)
                } else {
                    summary
                        .padding(.top, Theme.Space.xl)
                    metrics
                    activities
                }
            }
            .padding(.horizontal, Theme.Space.l)
            .padding(.bottom, Theme.Space.xxl)
        }
        .screen()
        .navigationTitle(isPinned ? Format.dayTitle(day) : "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(isPinned ? .visible : .hidden, for: .navigationBar)
        .refreshable { await model.refresh(days: [day]) }
        .gesture(swipe, including: isPinned ? .subviews : .all)
        .sensoryFeedback(.selection, trigger: day)
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            if !isPinned {
                HStack {
                    Text(Format.dayTitle(day))
                        .font(.screenTitle)
                        .foregroundStyle(Theme.text)
                        .contentTransition(.opacity)
                    Spacer()
                    dayButton("chevron.left", by: -1, label: "Previous day")
                    dayButton("chevron.right", by: 1, label: "Next day")
                        .disabled(day >= model.today)
                }
            }
            SyncStatus()
        }
        .padding(.top, Theme.Space.l)
    }

    private func dayButton(_ symbol: String, by offset: Int, label: String) -> some View {
        Button {
            move(by: offset)
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .medium))
                .frame(width: 36, height: 36)
                .background(Theme.card, in: Circle())
                .overlay(Circle().strokeBorder(Theme.hairline))
        }
        .foregroundStyle(Theme.secondary)
        .accessibilityLabel(label)
    }

    private var swipe: some Gesture {
        DragGesture(minimumDistance: 40).onEnded { value in
            guard abs(value.translation.width) > abs(value.translation.height) * 2 else { return }
            move(by: value.translation.width < 0 ? 1 : -1)
        }
    }

    private func move(by offset: Int) {
        guard let next = Calendar.current.date(byAdding: .day, value: offset, to: day), next <= model.today else { return }
        withAnimation(Theme.ease) { day = next }
    }

    // MARK: Dials

    private var dials: some View {
        HStack(alignment: .top, spacing: Theme.Space.l) {
            NavigationLink(value: Route.sleep(day)) {
                ScoreDial(
                    fraction: scores?.sleep?.performance,
                    color: Theme.sleep,
                    figure: scores?.sleep.map { "\(Int(($0.performance * 100).rounded()))" } ?? "",
                    unit: "%",
                    title: "Sleep"
                )
            }
            NavigationLink(value: Route.recovery(day)) {
                ScoreDial(
                    fraction: scores?.recovery.map { $0.score / 100 },
                    color: Theme.recovery(scores?.recovery?.band),
                    figure: scores?.recovery.map { "\(Int($0.score.rounded()))" } ?? "",
                    unit: "%",
                    title: "Recovery",
                    lineWidth: 10,
                    figureFont: .figureLarge
                )
            }
            .frame(maxWidth: .infinity)
            .layoutPriority(1)
            NavigationLink(value: Route.strain(day)) {
                ScoreDial(
                    fraction: scores.map { $0.strain / StrainCalculator.maximumStrain },
                    color: Theme.strain,
                    figure: scores.map { Format.strain($0.strain) } ?? "",
                    title: "Strain"
                )
            }
        }
        .buttonStyle(.plain)
        .frame(maxWidth: 520)
        .frame(maxWidth: .infinity)
    }

    // MARK: Summary

    @ViewBuilder
    private var summary: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            if let recovery = scores?.recovery {
                HStack(spacing: Theme.Space.s) {
                    Circle().fill(Theme.recovery(recovery.band)).frame(width: 8, height: 8)
                    Text(recovery.band.label).font(.heading).foregroundStyle(Theme.text)
                    if recovery.isCalibrating {
                        Text("Calibrating").font(.caption12).foregroundStyle(Theme.muted)
                    }
                }
                Text(Insight.recovery(recovery))
                    .font(.body15)
                    .foregroundStyle(Theme.secondary)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text(inputs == nil ? "No data for this day" : "Recovery needs four mornings of data")
                    .font(.heading).foregroundStyle(Theme.text)
                Text(inputs == nil
                     ? "Wear your Apple Watch to sleep and Baseline fills this in the moment Apple Health receives it."
                     : "Baseline compares each morning with your recent normal, so it needs a few nights of HRV and resting heart rate first.")
                    .font(.body15).foregroundStyle(Theme.secondary)
            }

            if let scores {
                StrainTargetBar(strain: scores.strain, target: scores.strainTarget)
                    .padding(.top, Theme.Space.s)
            }
        }
        .card()
    }

    // MARK: Metrics

    @ViewBuilder
    private var metrics: some View {
        if let inputs {
            SectionLabel("Body")
            RowGroup {
                if let hrv = inputs.overnightHRV {
                    MetricRow(label: "Heart rate variability", value: Format.number(hrv), unit: "ms",
                              note: scores?.recovery?.hrv.map { Format.change($0, unit: " ms") },
                              noteColor: scores?.recovery?.hrv.map { ChangeTone.color(for: $0, higherIsBetter: true) } ?? Theme.muted)
                }
                if let rhr = inputs.restingHR {
                    MetricRow(label: "Resting heart rate", value: Format.number(rhr), unit: "bpm",
                              note: scores?.recovery?.restingHR.map { Format.change($0, unit: " bpm") },
                              noteColor: scores?.recovery?.restingHR.map { ChangeTone.color(for: $0, higherIsBetter: false) } ?? Theme.muted)
                }
                if let rate = inputs.respiratoryRate {
                    MetricRow(label: "Respiratory rate", value: Format.number(rate, digits: 1), unit: "rpm",
                              note: scores?.recovery?.respiratoryRate.map { Format.change($0, digits: 1) })
                }
                if let oxygen = inputs.oxygenSaturation {
                    MetricRow(label: "Blood oxygen", value: Format.number(oxygen * 100), unit: "%")
                }
                if let temperature = inputs.wristTemperature {
                    MetricRow(label: "Wrist temperature", value: Format.number(temperature, digits: 1), unit: "°C")
                }
            }

            SectionLabel("Day")
            RowGroup {
                if let night = inputs.sleep, let need = scores?.sleep?.need {
                    MetricRow(label: "Hours of sleep", value: Format.hours(night.asleep),
                              note: "Needed \(Format.hours(need.total))")
                }
                if let energy = inputs.activeEnergyKcal {
                    MetricRow(label: "Active calories", value: Format.number(energy), unit: "kcal")
                }
                if let steps = inputs.steps {
                    MetricRow(label: "Steps", value: Format.number(steps))
                }
            }
        }
    }

    @ViewBuilder
    private var activities: some View {
        if let workouts = inputs?.workouts, !workouts.isEmpty {
            SectionLabel("Activities", detail: "\(workouts.count)")
            RowGroup {
                ForEach(workouts) { workout in
                    NavigationLink(value: Route.strain(day)) {
                        WorkoutRow(workout: workout)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

struct WorkoutRow: View {
    var workout: WorkoutSummary

    var body: some View {
        HStack(spacing: Theme.Space.m) {
            Image(systemName: workout.symbolName)
                .font(.system(size: 17))
                .foregroundStyle(Theme.secondary)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(workout.activityName).font(.body15).foregroundStyle(Theme.text)
                Text("\(Format.time(workout.start)) · \(Format.duration(workout.duration))")
                    .font(.caption12).foregroundStyle(Theme.muted)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(Format.strain(workout.strain)).font(.figure).foregroundStyle(Theme.strain)
                if let avg = workout.averageHR {
                    Text("\(Format.number(avg)) bpm avg").font(.caption12).foregroundStyle(Theme.muted)
                }
            }
        }
        .padding(.vertical, Theme.Space.m)
        .contentShape(Rectangle())
    }
}
