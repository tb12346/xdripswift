//
//  AttentionEngineObservationAdapter.swift
//  xdrip
//
//  Read-only infrastructure adapter from local xDrip/Core Data inputs to the
//  shadow engine observation model. It contains no policy or decision code.
//

import Foundation
import CoreData

/// Local inspection seam for the debug surface. This deliberately exposes
/// observations only; a replay-validated policy is required before an
/// observation can influence a shadow episode decision.
final class AttentionEngineObservationDataSource: ObservableObject {
    struct Snapshot {
        struct ContextTimelineItem: Identifiable {
            let id: UUID
            let title: String
            let occurredAt: Date
            let isActive: Bool
        }

        let latestGlucose: BgReadingSnapshot?
        let recentGlucoseCount: Int
        let recentFastInsulinCount: Int
        let activeExercise: Bool
        let recentAteCount: Int
        let recentContextTimeline: [ContextTimelineItem]
        let engineObservation: AttentionEngineObservation
    }

    private let bgReadingsAccessor: BgReadingsAccessor
    private let treatmentEntryAccessor: TreatmentEntryAccessor

    init(coreDataManager: CoreDataManager) {
        bgReadingsAccessor = BgReadingsAccessor(coreDataManager: coreDataManager)
        treatmentEntryAccessor = TreatmentEntryAccessor(coreDataManager: coreDataManager)
    }

    func snapshot(now: Date = .now) -> Snapshot {
        let readings = bgReadingsAccessor.getLatestBgReadingSnapshots(
            limit: 24,
            fromDate: now.addingTimeInterval(-2 * 60 * 60),
            forSensor: nil,
            ignoreRawData: true,
            ignoreCalculatedValue: false
        )
        let fastInsulinCount = treatmentEntryAccessor
            .getLatestTreatments(limit: nil, howOld: 6 * 60 * 60)
            .filter { $0.treatmentType == .Insulin && !$0.treatmentdeleted }
            .count
        let context = AttentionContextService.shared.activeEvents(since: now.addingTimeInterval(-6 * 60 * 60))
        var recordedContext = Set<AttentionEngineObservation.RecordedContext>()
        if fastInsulinCount > 0 { recordedContext.insert(.fastInsulin) }
        if context.contains(where: { $0.kind == .ate }) { recordedContext.insert(.ate) }
        if AttentionContextService.shared.activeExercise() != nil { recordedContext.insert(.activeExercise) }
        let timeline = context
            .sorted { $0.occurredAt > $1.occurredAt }
            .map { event in
                Snapshot.ContextTimelineItem(
                    id: event.id,
                    title: event.kind == .ate ? "Ate recorded" : "Exercise recorded",
                    occurredAt: event.occurredAt,
                    isActive: event.kind == .exercise && event.endedAt == nil
                )
            }
        return Snapshot(
            latestGlucose: readings.first,
            recentGlucoseCount: readings.count,
            recentFastInsulinCount: fastInsulinCount,
            activeExercise: recordedContext.contains(.activeExercise),
            recentAteCount: context.filter { $0.kind == .ate }.count,
            recentContextTimeline: timeline,
            engineObservation: AttentionEngineObservation(
                capturedAt: now,
                glucoseSamples: readings.map {
                    .init(occurredAt: $0.timeStamp, glucoseMgDl: $0.calculatedValue)
                },
                recordedContext: recordedContext
            )
        )
    }
}
