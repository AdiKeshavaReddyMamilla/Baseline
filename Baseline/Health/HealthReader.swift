import BaselineCore
import Foundation
import HealthKit

/// Reads Apple Health and reduces one calendar day to `DayInputs`.
struct HealthReader: Sendable {
    let store: HKHealthStore
    var calendar: Calendar = .current

    // MARK: Profile

    /// Age and sex from Apple Health, where the user has filled them in.
    func characteristics() -> (age: Int?, sex: BiologicalSex?) {
        var age: Int?
        if let birth = try? store.dateOfBirthComponents(), let date = calendar.date(from: birth) {
            age = calendar.dateComponents([.year], from: date, to: .now).year
        }
        var sex: BiologicalSex?
        switch (try? store.biologicalSex())?.biologicalSex {
        case .female: sex = .female
        case .male: sex = .male
        case .other: sex = .other
        default: sex = nil
        }
        return (age, sex)
    }

    /// The first day that has any heart-rate or sleep data, so the backfill knows where to stop.
    func earliestDataDate() async throws -> Date? {
        async let heart = earliest(HealthTypes.heartRate)
        async let sleep = earliest(HealthTypes.sleep)
        let dates = try await [heart, sleep].compactMap { $0 }
        return dates.min()
    }

    private func earliest(_ type: HKSampleType) async throws -> Date? {
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.sample(type: type)],
            sortDescriptors: [SortDescriptor(\.startDate, order: .forward)],
            limit: 1
        )
        return try await descriptor.result(for: store).first?.startDate
    }

    // MARK: One day

    func dayInputs(for day: Date, profile: Profile) async throws -> DayInputs {
        let dayStart = calendar.startOfDay(for: day)
        let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart)!
        let sleepFetchStart = calendar.date(byAdding: .hour, value: -12, to: dayStart)!

        async let segmentsTask = sleepSegments(from: sleepFetchStart, to: dayEnd)
        async let heartTask = quantitySamples(HealthTypes.heartRate, unit: .bpm, from: dayStart, to: dayEnd)
        async let restingTask = average(HealthTypes.restingHeartRate, unit: .bpm, from: dayStart, to: dayEnd)
        async let workoutsTask = workouts(from: dayStart, to: dayEnd)
        async let energyTask = sum(HealthTypes.activeEnergy, unit: .kilocalorie(), from: dayStart, to: dayEnd)
        async let stepsTask = sum(HealthTypes.steps, unit: .count(), from: dayStart, to: dayEnd)

        let sleep = SleepAnalyzer.analyze(segments: try await segmentsTask, day: dayStart, calendar: calendar)

        // Overnight signals are read inside the main sleep. Without a recorded sleep, the
        // early morning is the closest stand-in.
        let nightWindow: (Date, Date) = sleep.main.map { ($0.start, $0.end.addingTimeInterval(30 * 60)) }
            ?? (dayStart, calendar.date(byAdding: .hour, value: 10, to: dayStart)!)

        async let hrv = mean(HealthTypes.hrv, unit: .secondUnit(with: .milli), in: nightWindow)
        async let respiratory = mean(HealthTypes.respiratoryRate, unit: .bpm, in: nightWindow)
        async let oxygen = mean(HealthTypes.oxygenSaturation, unit: .percent(), in: nightWindow)
        async let temperature = mean(HealthTypes.wristTemperature, unit: .degreeCelsius(), in: nightWindow)

        let restingHR = try await restingTask
        let calculator = StrainCalculator(profile: profile, restingHR: restingHR ?? 60)
        let heart = try await heartTask.map { HeartRateSample(date: $0.date, bpm: $0.value) }
        let dayLoad = calculator.load(samples: heart, from: dayStart, to: dayEnd)

        let workoutSummaries = try await workoutsTask.map { workout -> WorkoutSummary in
            let load = calculator.load(samples: heart, from: workout.start, to: workout.end)
            return WorkoutSummary(
                id: workout.id, activityName: workout.activityName, symbolName: workout.symbolName,
                start: workout.start, end: workout.end,
                strain: StrainCalculator.strain(fromTRIMP: load.trimp),
                averageHR: load.averageHR, maxHR: load.maxHR,
                activeEnergyKcal: workout.activeEnergyKcal, distanceMeters: workout.distanceMeters,
                zoneMinutes: load.zoneMinutes
            )
        }

        return DayInputs(
            day: dayStart,
            overnightHRV: try await hrv,
            restingHR: restingHR,
            respiratoryRate: try await respiratory,
            oxygenSaturation: try await oxygen,
            wristTemperature: try await temperature,
            sleep: sleep.main,
            napDuration: sleep.napDuration,
            trimp: dayLoad.trimp,
            zoneMinutes: dayLoad.zoneMinutes,
            activeEnergyKcal: try await energyTask,
            steps: try await stepsTask,
            workouts: workoutSummaries
        )
    }

    // MARK: Queries

    private func quantitySamples(_ type: HKQuantityType, unit: HKUnit, from start: Date, to end: Date)
        async throws -> [(date: Date, value: Double)] {
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate)
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: type, predicate: predicate)],
            sortDescriptors: [SortDescriptor(\.startDate)]
        )
        return try await descriptor.result(for: store).map {
            ($0.startDate, $0.quantity.doubleValue(for: unit))
        }
    }

    private func mean(_ type: HKQuantityType, unit: HKUnit, in window: (Date, Date)) async throws -> Double? {
        let values = try await quantitySamples(type, unit: unit, from: window.0, to: window.1).map(\.value)
        guard !values.isEmpty else { return nil }
        return values.reduce(0, +) / Double(values.count)
    }

    private func average(_ type: HKQuantityType, unit: HKUnit, from start: Date, to end: Date) async throws -> Double? {
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate)
        let descriptor = HKStatisticsQueryDescriptor(
            predicate: .quantitySample(type: type, predicate: predicate),
            options: .discreteAverage
        )
        return try await descriptor.result(for: store)?.averageQuantity()?.doubleValue(for: unit)
    }

    private func sum(_ type: HKQuantityType, unit: HKUnit, from start: Date, to end: Date) async throws -> Double? {
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate)
        let descriptor = HKStatisticsQueryDescriptor(
            predicate: .quantitySample(type: type, predicate: predicate),
            options: .cumulativeSum
        )
        return try await descriptor.result(for: store)?.sumQuantity()?.doubleValue(for: unit)
    }

    private func sleepSegments(from start: Date, to end: Date) async throws -> [SleepSegment] {
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: [])
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.categorySample(type: HealthTypes.sleep, predicate: predicate)],
            sortDescriptors: [SortDescriptor(\.startDate)]
        )
        return try await descriptor.result(for: store).compactMap { sample in
            guard let stage = SleepStage(healthValue: sample.value) else { return nil }
            return SleepSegment(start: sample.startDate, end: sample.endDate, stage: stage,
                                source: sample.sourceRevision.source.bundleIdentifier)
        }
    }

    private func workouts(from start: Date, to end: Date) async throws -> [WorkoutInput] {
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate)
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.workout(predicate)],
            sortDescriptors: [SortDescriptor(\.startDate)]
        )
        return try await descriptor.result(for: store).map { workout in
            let distanceTypes: [HKQuantityType] = [
                HKQuantityType(.distanceWalkingRunning), HKQuantityType(.distanceCycling),
                HKQuantityType(.distanceSwimming),
            ]
            let distance = distanceTypes.lazy
                .compactMap { workout.statistics(for: $0)?.sumQuantity()?.doubleValue(for: .meter()) }
                .first
            return WorkoutInput(
                id: workout.uuid,
                activityName: workout.workoutActivityType.displayName,
                symbolName: workout.workoutActivityType.symbolName,
                start: workout.startDate,
                end: workout.endDate,
                activeEnergyKcal: workout.statistics(for: HealthTypes.activeEnergy)?
                    .sumQuantity()?.doubleValue(for: .kilocalorie()),
                distanceMeters: distance
            )
        }
    }
}

extension SleepStage {
    init?(healthValue: Int) {
        switch HKCategoryValueSleepAnalysis(rawValue: healthValue) {
        case .inBed: self = .inBed
        case .awake: self = .awake
        case .asleepCore: self = .core
        case .asleepDeep: self = .deep
        case .asleepREM: self = .rem
        case .asleepUnspecified: self = .asleepUnspecified
        default: return nil
        }
    }
}

extension HKWorkoutActivityType {
    var displayName: String {
        switch self {
        case .running: "Run"
        case .walking: "Walk"
        case .hiking: "Hike"
        case .cycling: "Ride"
        case .swimming: "Swim"
        case .rowing: "Row"
        case .elliptical: "Elliptical"
        case .stairClimbing, .stairs: "Stairs"
        case .traditionalStrengthTraining: "Strength training"
        case .functionalStrengthTraining: "Functional strength"
        case .highIntensityIntervalTraining: "HIIT"
        case .crossTraining: "Cross training"
        case .coreTraining: "Core training"
        case .yoga: "Yoga"
        case .pilates: "Pilates"
        case .mindAndBody: "Mind and body"
        case .flexibility: "Flexibility"
        case .cooldown: "Cooldown"
        case .dance, .socialDance, .cardioDance: "Dance"
        case .boxing, .kickboxing: "Boxing"
        case .martialArts: "Martial arts"
        case .soccer: "Soccer"
        case .basketball: "Basketball"
        case .tennis: "Tennis"
        case .badminton: "Badminton"
        case .cricket: "Cricket"
        case .tableTennis: "Table tennis"
        case .volleyball: "Volleyball"
        case .golf: "Golf"
        case .climbing: "Climbing"
        case .jumpRope: "Jump rope"
        case .mixedCardio: "Mixed cardio"
        default: "Workout"
        }
    }

    var symbolName: String {
        switch self {
        case .running: "figure.run"
        case .walking: "figure.walk"
        case .hiking: "figure.hiking"
        case .cycling: "figure.outdoor.cycle"
        case .swimming: "figure.pool.swim"
        case .rowing: "figure.rower"
        case .elliptical: "figure.elliptical"
        case .stairClimbing, .stairs: "figure.stairs"
        case .traditionalStrengthTraining: "figure.strengthtraining.traditional"
        case .functionalStrengthTraining: "figure.strengthtraining.functional"
        case .highIntensityIntervalTraining: "figure.highintensity.intervaltraining"
        case .crossTraining: "figure.cross.training"
        case .coreTraining: "figure.core.training"
        case .yoga: "figure.yoga"
        case .pilates: "figure.pilates"
        case .mindAndBody, .flexibility: "figure.mind.and.body"
        case .cooldown: "figure.cooldown"
        case .dance, .socialDance, .cardioDance: "figure.dance"
        case .boxing, .kickboxing: "figure.boxing"
        case .martialArts: "figure.martial.arts"
        case .soccer: "figure.soccer"
        case .basketball: "figure.basketball"
        case .tennis: "figure.tennis"
        case .badminton: "figure.badminton"
        case .cricket: "figure.cricket"
        case .tableTennis: "figure.table.tennis"
        case .volleyball: "figure.volleyball"
        case .golf: "figure.golf"
        case .climbing: "figure.climbing"
        case .jumpRope: "figure.jumprope"
        case .mixedCardio: "figure.mixed.cardio"
        default: "figure.mixed.cardio"
        }
    }
}
