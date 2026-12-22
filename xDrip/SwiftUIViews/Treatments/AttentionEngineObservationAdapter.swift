//
//  AttentionEngineObservationAdapter.swift
//  xdrip
//
//  Read-only bridge from V7 stores to the shadow engine facts model.
//

import Foundation
import CoreData
import UIKit

final class AttentionEngineObservationDataSource {
    private let bgReadingsAccessor: BgReadingsAccessor
    private let treatmentEntryAccessor: TreatmentEntryAccessor

    init(coreDataManager: CoreDataManager) {
        bgReadingsAccessor = BgReadingsAccessor(coreDataManager: coreDataManager)
        treatmentEntryAccessor = TreatmentEntryAccessor(coreDataManager: coreDataManager)
    }

    func observation(now: Date = .now) -> AttentionEngineObservation {
        let readings = bgReadingsAccessor.getLatestBgReadingSnapshots(
            limit: 24,
            fromDate: now.addingTimeInterval(-2 * 60 * 60),
            forSensor: nil,
            ignoreRawData: true,
            ignoreCalculatedValue: false
        )
        let hasRecordedFastInsulin = treatmentEntryAccessor
            .getLatestTreatments(limit: nil, howOld: 6 * 60 * 60)
            .contains { $0.treatmentType == .Insulin && !$0.treatmentdeleted }
        let contextEvents = AttentionContextStore.shared.events() ?? []
        let recentContext = contextEvents.filter {
            $0.undoneAt == nil && $0.occurredAt >= now.addingTimeInterval(-6 * 60 * 60)
        }
        var context = Set<AttentionEngineObservation.RecordedContext>()
        if hasRecordedFastInsulin { context.insert(.fastInsulin) }
        if recentContext.contains(where: { $0.kind == .ate }) { context.insert(.ate) }
        if recentContext.contains(where: { $0.kind == .exercise && $0.endedAt == nil }) { context.insert(.activeExercise) }

        return .init(
            capturedAt: now,
            glucoseSamples: readings.map { .init(occurredAt: $0.timeStamp, glucoseMgDl: $0.calculatedValue) },
            recordedContext: context
        )
    }
}

/// Local observer for shadow review only. It observes existing data changes;
/// it neither changes Core Data nor participates in alert delivery.
final class AttentionEngineShadowRecorder {
    static let shared = AttentionEngineShadowRecorder()
    private var observers: [NSObjectProtocol] = []
    private var source: AttentionEngineObservationDataSource?
    private var timer: Timer?

    /// NotificationCenter's queue: .main waits for delivery before returning to
    /// the posting thread. A Core Data save must never wait for our main-queue
    /// read (which may itself need that saving context). Always enqueue explicitly.
    static func observeAsynchronously(on center: NotificationCenter, name: Notification.Name,
                                     object: Any? = nil, delay: TimeInterval = 0,
                                     action: @escaping () -> Void) -> NSObjectProtocol {
        center.addObserver(forName: name, object: object, queue: nil) { _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: action)
        }
    }

    func start(coreDataManager: CoreDataManager) {
        #if DEBUG || ATTENTION_TRIAL
        guard observers.isEmpty else { return }
        source = AttentionEngineObservationDataSource(coreDataManager: coreDataManager)
        AttentionShadowRuntime.shared.configure(coreDataManager: coreDataManager)
        #if ATTENTION_TRIAL
        AttentionTrialRenewal.scheduleWarnings()
        #endif
        let center = NotificationCenter.default
        // Context store posts while holding its lock. Defer reads until that write returns.
        observers.append(Self.observeAsynchronously(on: center, name: .attentionContextDidChange) { [weak self] in
            self?.capture()
        })
        observers.append(Self.observeAsynchronously(on: center, name: TherapyMetricsManager.changed, delay: 1.1) { [weak self] in
            self?.capture()
        })
        observers.append(Self.observeAsynchronously(on: center, name: .NSManagedObjectContextDidSave) { [weak self] in
            self?.capture()
        })
        for name in [UIApplication.willEnterForegroundNotification, UIApplication.protectedDataDidBecomeAvailableNotification] {
            observers.append(Self.observeAsynchronously(on: center, name: name) {
                AttentionShadowRuntime.shared.resumeAfterUnlock()
            })
        }
        observers.append(center.addObserver(forName: .NSManagedObjectContextObjectsDidChange, object: coreDataManager.mainManagedObjectContext, queue: nil) { [weak self] note in
            let objects = (note.userInfo?[NSInsertedObjectsKey] as? Set<NSManagedObject> ?? [])
                .union(note.userInfo?[NSUpdatedObjectsKey] as? Set<NSManagedObject> ?? [])
            guard objects.contains(where: { $0.entity.name == "BgReading" || $0.entity.name == "TreatmentEntry" }) else { return }
            DispatchQueue.main.async { self?.capture() }
        })
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            guard UIApplication.shared.applicationState == .active else { return }
            self?.capture()
        }
        capture()
        #endif
    }

    private func capture() {
        AttentionShadowRuntime.shared.capture()
    }
}
