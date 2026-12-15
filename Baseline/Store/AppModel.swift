import BaselineCore
import Foundation
import HealthKit
import Observation
import OSLog
import SwiftData

/// Holds every day's inputs and scores, and keeps them in step with Apple Health.
///
/// Sync has three parts:
/// 1. Backfill: on first run, every day from the first heart-rate or sleep sample to
///    today is read, newest first, so today appears within seconds and history fills in.
/// 2. Live: an observer query per type, with background delivery, wakes the app as soon
///    as Apple Health receives new samples (for example when the watch syncs). An anchored
///    query then finds exactly which days the new samples touch, and only those are re-read.
/// 3. Catch-up: when the app comes to the foreground the last three days are re-read, in
///    case a wake-up was missed while the phone was locked.
@MainActor
@Observable
final class AppModel {
    static let shared = AppModel()

    enum SyncState: Equatable {
        case idle
        case backfilling(done: Int, total: Int)
        case updating
        case unavailable
    }

    private(set) var inputs: [Date: DayInputs] = [:]
    private(set) var scores: [Date: DayScores] = [:]
    /// All stored days, newest first.
    private(set) var days: [Date] = []
    private(set) var syncState: SyncState = .idle
    private(set) var lastUpdate: Date?
    private(set) var lastError: String?
    var profile: Profile {
        didSet {
            ProfileStore().save(profile)
            rescore()
        }
    }

    private(set) var hasRequestedAccess = UserDefaults.standard.bool(forKey: "health.requested") {
        didSet { UserDefaults.standard.set(hasRequestedAccess, forKey: "health.requested") }
    }

    let healthStore: HKHealthStore
    let container: ModelContainer
    @ObservationIgnored private var reader: HealthReader
    @ObservationIgnored private var observing = false
    @ObservationIgnored private var pendingDays: Set<Date> = []
    @ObservationIgnored private let log = Logger(subsystem: "app.baseline", category: "sync")
    private var calendar: Calendar { .current }

    private init() {
        let store = HKHealthStore()
        healthStore = store
        container = try! ModelContainer(for: DayRecord.self)
        reader = HealthReader(store: store)
        profile = ProfileStore().load() ?? Profile()
        loadStored()
    }

    // MARK: Reading the store

    var today: Date { calendar.startOfDay(for: .now) }

    func inputs(for day: Date) -> DayInputs? { inputs[calendar.startOfDay(for: day)] }
    func scores(for day: Date) -> DayScores? { scores[calendar.startOfDay(for: day)] }

    /// Scores and inputs for the `count` days ending on `end`, oldest first. Days with no
    /// data are left out.
    func series(endingOn end: Date, count: Int) -> [(inputs: DayInputs, scores: DayScores)] {
        (0..<count).reversed().compactMap { offset in
            guard let day = calendar.date(byAdding: .day, value: -offset, to: calendar.startOfDay(for: end)),
                  let i = inputs[day], let s = scores[day] else { return nil }
            return (i, s)
        }
    }

    private func loadStored() {
        let context = container.mainContext
        let records = (try? context.fetch(FetchDescriptor<DayRecord>())) ?? []
        for record in records {
            if let value = record.inputs() { inputs[record.day] = value }
        }
        lastUpdate = records.map(\.updatedAt).max()
        rescore()
    }

    private func rescore() {
        let scored = DayScorer(profile: profile, calendar: calendar).score(Array(inputs.values))
        scores = Dictionary(uniqueKeysWithValues: scored.map { ($0.day, $0) })
        days = inputs.keys.sorted(by: >)
    }

    private func store(_ values: [DayInputs]) {
        let context = container.mainContext
        for value in values {
            inputs[value.day] = value
            let day = value.day
            let existing = try? context.fetch(FetchDescriptor<DayRecord>(predicate: #Predicate { $0.day == day })).first
            do {
                if let existing { try existing.update(with: value) } else { context.insert(try DayRecord(inputs: value)) }
            } catch {
                log.error("Could not store \(day): \(error.localizedDescription)")
            }
        }
        try? context.save()
        lastUpdate = .now
        rescore()
    }

    // MARK: Access

    func requestAccess() async {
        guard HKHealthStore.isHealthDataAvailable() else {
            syncState = .unavailable
            return
        }
        do {
            try await healthStore.requestAuthorization(toShare: [], read: HealthTypes.read)
            hasRequestedAccess = true
            adoptHealthCharacteristics()
            startObserving()
            await backfill()
        } catch {
            lastError = error.localizedDescription
        }
    }

    private func adoptHealthCharacteristics() {
        let found = reader.characteristics()
        var updated = profile
        if let age = found.age { updated.age = age }
        if let sex = found.sex { updated.sex = sex }
        if updated != profile { profile = updated }
    }

    // MARK: Live sync

    /// Registers observers and background delivery. Called at every launch, including
    /// background launches, because HealthKit only delivers to observers that exist.
    func startObserving() {
        guard hasRequestedAccess, HKHealthStore.isHealthDataAvailable(), !observing else { return }
        observing = true

        for type in HealthTypes.observed {
            let query = HKObserverQuery(sampleType: type, predicate: nil) { [weak self] _, completion, error in
                if let error {
                    Logger(subsystem: "app.baseline", category: "sync").error("Observer: \(error.localizedDescription)")
                    completion()
                    return
                }
                Task { @MainActor in
                    await self?.handleChange(of: type)
                    completion()
                }
            }
            healthStore.execute(query)
            healthStore.enableBackgroundDelivery(for: type, frequency: .immediate) { [log] success, error in
                if !success { log.error("Background delivery for \(type.identifier): \(error?.localizedDescription ?? "refused")") }
            }
        }
    }

    /// Finds the days touched by samples added or deleted since the last look, and re-reads them.
    private func handleChange(of type: HKSampleType) async {
        var affected: Set<Date> = []
        do {
            let anchor = AnchorStore.anchor(for: type)
            // Only recent samples can change a score that matters now; this also keeps the
            // first query after install from returning the whole history.
            let since = calendar.date(byAdding: .day, value: -10, to: .now)!
            let predicate = HKQuery.predicateForSamples(withStart: since, end: nil)
            let descriptor = HKAnchoredObjectQueryDescriptor(
                predicates: [.sample(type: type, predicate: predicate)],
                anchor: anchor
            )
            let result = try await descriptor.result(for: healthStore)
            AnchorStore.save(result.newAnchor, for: type)

            for sample in result.addedSamples {
                affected.formUnion(days(touchedBy: sample))
            }
            if anchor == nil || !result.deletedObjects.isEmpty {
                affected.formUnion(recentDays(3))
            }
        } catch {
            // Most often the phone is locked and Apple Health is encrypted. Retry on unlock.
            log.info("Deferred update: \(error.localizedDescription)")
            pendingDays.formUnion(recentDays(2))
            return
        }
        guard !affected.isEmpty else { return }
        await refresh(days: affected)
    }

    /// A sleep or overnight sample counts toward the day on which the sleep ends, and its
    /// strain toward the day it happened, so both days are refreshed.
    private func days(touchedBy sample: HKSample) -> Set<Date> {
        var result: Set<Date> = [calendar.startOfDay(for: sample.startDate), calendar.startOfDay(for: sample.endDate)]
        if let next = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: sample.endDate)),
           next <= today {
            result.insert(next)
        }
        return result.filter { $0 <= today }
    }

    private func recentDays(_ count: Int) -> Set<Date> {
        Set((0..<count).compactMap { calendar.date(byAdding: .day, value: -$0, to: today) })
    }

    /// Called when the app comes to the foreground.
    func catchUp() async {
        guard hasRequestedAccess else { return }
        startObserving()
        let days = pendingDays.union(recentDays(3))
        pendingDays = []
        await refresh(days: days)
        if inputs.count < 2 { await backfill() }
    }

    func refresh(days: Set<Date>) async {
        if syncState == .idle { syncState = .updating }
        defer { if syncState == .updating { syncState = .idle } }
        let profile = profile
        let reader = reader
        do {
            let values = try await withThrowingTaskGroup(of: DayInputs.self) { group in
                for day in days { group.addTask { try await reader.dayInputs(for: day, profile: profile) } }
                return try await group.reduce(into: [DayInputs]()) { $0.append($1) }
            }
            store(values)
            lastError = nil
        } catch {
            pendingDays.formUnion(days)
            lastError = error.localizedDescription
        }
    }

    // MARK: History

    /// Reads every day from the first recorded data to today that is not stored yet.
    func backfill(force: Bool = false) async {
        if case .backfilling = syncState { return }
        guard let earliest = try? await reader.earliestDataDate() else { return }
        var missing: [Date] = []
        var day = today
        let first = calendar.startOfDay(for: earliest)
        while day >= first {
            if force || inputs[day] == nil { missing.append(day) }
            day = calendar.date(byAdding: .day, value: -1, to: day)!
        }
        guard !missing.isEmpty else { return }

        syncState = .backfilling(done: 0, total: missing.count)
        let profile = profile
        let reader = reader
        var done = 0
        // Small batches keep memory flat on years of heart-rate data and let the
        // screens fill in as it goes.
        for batch in missing.chunked(into: 7) {
            let values: [DayInputs] = (try? await withThrowingTaskGroup(of: DayInputs.self) { group in
                for day in batch { group.addTask { try await reader.dayInputs(for: day, profile: profile) } }
                return try await group.reduce(into: [DayInputs]()) { $0.append($1) }
            }) ?? []
            store(values.filter(\.hasAnyData))
            done += batch.count
            syncState = .backfilling(done: done, total: missing.count)
        }
        syncState = .idle
    }

    /// Clears everything and reads all history again, for example after changing the profile.
    func rebuild() async {
        await backfill(force: true)
    }
}

private extension Array {
    func chunked(into size: Int) -> [[Element]] {
        stride(from: 0, to: count, by: size).map { Array(self[$0..<Swift.min($0 + size, count)]) }
    }
}

extension DayInputs {
    var hasAnyData: Bool {
        overnightHRV != nil || restingHR != nil || sleep != nil || trimp > 0 || (steps ?? 0) > 0
    }
}

/// Remembers, per type, how far the app has read Apple Health.
enum AnchorStore {
    private static func key(_ type: HKSampleType) -> String { "anchor.\(type.identifier)" }

    static func anchor(for type: HKSampleType) -> HKQueryAnchor? {
        guard let data = UserDefaults.standard.data(forKey: key(type)) else { return nil }
        return try? NSKeyedUnarchiver.unarchivedObject(ofClass: HKQueryAnchor.self, from: data)
    }

    static func save(_ anchor: HKQueryAnchor, for type: HKSampleType) {
        if let data = try? NSKeyedArchiver.archivedData(withRootObject: anchor, requiringSecureCoding: true) {
            UserDefaults.standard.set(data, forKey: key(type))
        }
    }
}
