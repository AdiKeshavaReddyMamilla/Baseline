import HealthKit

/// Every Apple Health type the app reads, and the ones it watches for changes.
enum HealthTypes {
    static let heartRate = HKQuantityType(.heartRate)
    static let restingHeartRate = HKQuantityType(.restingHeartRate)
    static let hrv = HKQuantityType(.heartRateVariabilitySDNN)
    static let respiratoryRate = HKQuantityType(.respiratoryRate)
    static let oxygenSaturation = HKQuantityType(.oxygenSaturation)
    static let wristTemperature = HKQuantityType(.appleSleepingWristTemperature)
    static let activeEnergy = HKQuantityType(.activeEnergyBurned)
    static let steps = HKQuantityType(.stepCount)
    static let sleep = HKCategoryType(.sleepAnalysis)
    static let workout = HKWorkoutType.workoutType()

    static let read: Set<HKObjectType> = [
        heartRate, restingHeartRate, hrv, respiratoryRate, oxygenSaturation, wristTemperature,
        activeEnergy, steps, sleep, workout,
        HKCharacteristicType(.dateOfBirth), HKCharacteristicType(.biologicalSex),
    ]

    /// Types whose changes trigger a recompute. Each is registered for background delivery.
    static let observed: [HKSampleType] = [
        heartRate, restingHeartRate, hrv, respiratoryRate, oxygenSaturation, wristTemperature,
        activeEnergy, sleep, workout,
    ]
}

extension HKUnit {
    static let bpm = HKUnit.count().unitDivided(by: .minute())
}
