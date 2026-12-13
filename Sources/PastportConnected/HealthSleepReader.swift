import Foundation
import PastportKit

#if canImport(HealthKit)
import HealthKit
#endif

/// Reads sleep intervals the person has already stored in Health. It does not read browsing.
@MainActor
public enum HealthSleepReader {
    public struct Read: Sendable, Equatable {
        public var spans: [SleepSpan]
        public var note: String
    }

    /// Samples that overlap `start`..<`end`. An empty note means the read ran. An empty span list means Health had none.
    public static func read(from start: Date, to end: Date) async -> Read {
        #if canImport(HealthKit)
        guard HKHealthStore.isHealthDataAvailable() else {
            return Read(spans: [], note: "Health data is not available here.")
        }
        let store = HKHealthStore()
        let sleepType = HKCategoryType(.sleepAnalysis)
        do {
            try await store.requestAuthorization(toShare: [], read: [sleepType])
        } catch {
            return Read(spans: [], note: "Health did not allow a sleep read. \(error.localizedDescription)")
        }
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: [])
        let samples: [HKCategorySample] = await withCheckedContinuation { continuation in
            let query = HKSampleQuery(
                sampleType: sleepType,
                predicate: predicate,
                limit: HKObjectQueryNoLimit,
                sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)]
            ) { _, results, _ in
                continuation.resume(returning: (results as? [HKCategorySample]) ?? [])
            }
            store.execute(query)
        }
        let spans = samples.compactMap { sample -> SleepSpan? in
            guard let stage = SleepStage(healthValue: sample.value) else { return nil }
            return SleepSpan(start: sample.startDate, end: sample.endDate, stage: stage)
        }
        return Read(spans: spans, note: "")
        #else
        return Read(spans: [], note: "Health data is not available here.")
        #endif
    }
}

#if canImport(HealthKit)
extension SleepStage {
    init?(healthValue: Int) {
        switch HKCategoryValueSleepAnalysis(rawValue: healthValue) {
        case .asleepCore: self = .core
        case .asleepDeep: self = .deep
        case .asleepREM: self = .rem
        case .asleepUnspecified, .asleep: self = .unspecified
        case .awake: self = .awake
        case .inBed: self = .inBed
        default: return nil
        }
    }
}
#endif
