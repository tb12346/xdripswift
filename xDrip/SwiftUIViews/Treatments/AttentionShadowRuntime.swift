import Foundation
import CoreData
import Combine
import AttentionPolicyV2Core
import UIKit

/// Persists only the research session. Never writes treatments, glucose or alert state.
/// All methods are called on the main queue; provider Core Data reads use their owning queue.
final class AttentionShadowRuntime: ObservableObject {
    static let shared = AttentionShadowRuntime(delivery: { AttentionNotificationDelivery.shared.consume($0) })
    /// Journal identity. The event format is policy-independent and unchanged since C-v1,
    /// so the existing on-device history keeps loading after the switch to C-v2.
    static let policyID = "C-v1-unseen-evaluation"
    /// The rules that decide prompts. Frozen C-v1 is compared by replay (AttentionFrozenShadow).
    static let promptPolicy = Policy.cV2
    @Published private(set) var latest: Evaluation?
    @Published private(set) var history: [Evaluation] = []
    @Published private(set) var status = "Waiting for local observations"
    @Published private(set) var iobText = "IOB unavailable"
    private var engine: Engine?
    private var events: [StoredEvent] = []
    private var readings: [Double: Double] = [:]
    private var knownContexts: [String: Context] = [:]
    private let file: URL
    private let managesDirectory: Bool
    private let protectedDataAvailable: () -> Bool
    private let writeJournal: (Data, URL) throws -> Void
    private var journalLoaded = false
    private var persistedEventCount = 0
    private var storageFailed = false
    private var snapshot: ((Date) throws -> Facts)?
    private var lastCapture: Date?
    private let delivery: ((AttentionDeliveryObservation) -> Void)?

    struct Facts {
        var readings: [Reading]
        var contexts: [Context]?
    }

    struct StoredEvent: Codable {
        var reading: Reading?
        var context: Context?
        var tick: Double?
        var event: Event? {
            guard [reading != nil, context != nil, tick != nil].filter({ $0 }).count == 1 else { return nil }
            if let reading { return .reading(reading) }
            if let context { return .context(context) }
            return tick.map(Event.tick)
        }
    }
    struct Payload: Codable {
        var version = 1
        var policyID = AttentionShadowRuntime.policyID
        var events: [StoredEvent]
    }

    init(file: URL? = nil,
         protectedDataAvailable: @escaping () -> Bool = { UIApplication.shared.isProtectedDataAvailable },
         writeJournal: @escaping (Data, URL) throws -> Void = {
             try $0.write(to: $1, options: [.atomic, .completeFileProtection])
         },
         snapshot: ((Date) throws -> Facts)? = nil,
         delivery: ((AttentionDeliveryObservation) -> Void)? = nil) {
        self.file = file ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("AttentionShadow", isDirectory: true).appendingPathComponent("session-v1.json")
        managesDirectory = file == nil
        self.protectedDataAvailable = protectedDataAvailable
        self.writeJournal = writeJournal
        self.snapshot = snapshot
        self.delivery = delivery
        do {
            engine = try Engine(policy: Self.promptPolicy)
        } catch {
            storageFailed = true
            status = "Research engine unavailable; no fresh decision claimed."
        }
        _ = restoreJournalIfNeeded()
    }

    /// A background launch while locked must not mistake an unreadable history
    /// for an empty session, nor make a temporary lock into a permanent failure.
    @discardableResult
    private func restoreJournalIfNeeded() -> Bool {
        guard !storageFailed else { return false }
        guard !journalLoaded else { return true }
        guard protectedDataAvailable() else {
            status = "Phone locked; waiting to restore protected history. No fresh decision claimed."
            return false
        }
        do {
            if managesDirectory {
                var folder = file.deletingLastPathComponent()
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                var flags = URLResourceValues(); flags.isExcludedFromBackup = true
                try folder.setResourceValues(flags)
            }
            if FileManager.default.fileExists(atPath: file.path) {
                let bytes = try Data(contentsOf: file)
                guard bytes.count <= 8_000_000 else { throw ReplayError.invalidDataset }
                let stored = try JSONDecoder().decode(Payload.self, from: bytes)
                guard stored.version == 1, stored.policyID == Self.policyID, stored.events.count <= 10_000 else { throw ReplayError.invalidDataset }
                var prior = -Double.infinity
                for entry in stored.events {
                    guard let event = entry.event, event.at.isFinite, event.at >= prior else { throw ReplayError.invalidDataset }
                    prior = event.at
                }
                // Validate the entire payload before replaying any of it.
                for entry in stored.events { accept(entry) }
                status = "Restored local Attention session"
            }
            journalLoaded = true
            persistedEventCount = events.count
            return true
        } catch {
            if !protectedDataAvailable() {
                status = "Phone locked; waiting to restore protected history. No fresh decision claimed."
                return false
            }
            storageFailed = true
            status = "Research storage unavailable; existing file preserved. No fresh decision claimed."
            return false
        }
    }

    /// The retained journal in order, for the daily review. Replaying it through a fresh
    /// C-v2 engine reproduces every decision exactly; through frozen C-v1, the comparison.
    var journalEvents: [Event] { events.compactMap(\.event) }

    func configure(coreDataManager: CoreDataManager) {
        if snapshot == nil {
            let source = AttentionShadowFactsSource(coreDataManager: coreDataManager)
            snapshot = { try source.snapshot(now: $0) }
        }
    }

    /// Save pending observations even if the next input read is unavailable or
    /// the journal has reached its bound. Never backdate their availability.
    func resumeAfterUnlock(now: Date = .now) {
        guard restoreJournalIfNeeded(), protectedDataAvailable() else { return }
        guard persist() else { return }
        capture(now: now)
    }

    func capture(now: Date = .now) {
        guard restoreJournalIfNeeded(), let snapshot else { invalidateDelivery(now: now); return }
        if let previous = events.last?.event?.at, now.timeIntervalSince1970 < previous {
            status = "Clock moved backwards; waiting for time to catch up. No history rewritten."
            invalidateDelivery(now: now)
            return
        }
        // Coalesce duplicate manager notifications, not glucose data.
        if let lastCapture, now.timeIntervalSince(lastCapture) < 1 { return }
        lastCapture = now
        guard events.count < 9_950 else { status = "Research journal full; recording paused. Existing history preserved."; invalidateDelivery(now: now); return }
        do {
            let facts = try snapshot(now)
            var prompt: Evaluation?
            guard facts.contexts != nil else {
                status = "Local context store unavailable; no fresh contextual decision claimed."
                invalidateDelivery(now: now)
                return
            }
            let present = Set(facts.contexts!.map(\.id))
            for old in Array(knownContexts.values) where old.kind == .recordedInsulin && !old.retracted
                && old.occurredAt >= now.addingTimeInterval(-24 * 3600).timeIntervalSince1970 && !present.contains(old.id) {
                var removed = old; removed.retracted = true; removed.recordedAt = now.timeIntervalSince1970
                if let row = accept(StoredEvent(context: removed)), row.decision.isPrompt { prompt = row }
            }
            for c in facts.contexts! {
                let old = knownContexts[c.id]
                if old?.kind == c.kind && old?.occurredAt == c.occurredAt && old?.endedAt == c.endedAt && old?.retracted == c.retracted { continue }
                // Availability is when this research session learns the current version.
                // Do not rewrite earlier decisions using a backdated log/edit.
                var known = c; known.recordedAt = now.timeIntervalSince1970
                if let row = accept(StoredEvent(context: known)), row.decision.isPrompt { prompt = row }
            }
            for r in facts.readings {
                if let previous = readings[r.observedAt] {
                    if previous != r.glucose {
                        storageFailed = true
                        status = "A previously observed glucose value changed; research session paused for review. History preserved."
                        invalidateDelivery(now: now)
                        return
                    }
                    continue
                }
                if let row = accept(StoredEvent(reading: r)), row.decision.isPrompt,
                   r.observedAt == facts.readings.map(\.observedAt).max() { prompt = row }
            }
            // A tick rechecks freshness even when no new CGM reading arrived.
            if let row = accept(StoredEvent(tick: now.timeIntervalSince1970)), row.decision.isPrompt { prompt = row }
            updateIOB(now: now)
            persist()
            // Earlier backfill prompts must not escape as current notifications.
            // Use the final evidence and the prompt policy's own concern/freshness bounds.
            let policy = Self.promptPolicy
            let concern = (latest?.glucose ?? 0) >= policy.high ||
                ((latest?.glucose ?? 0) >= policy.risingFloor && (latest?.slopePerMinute ?? 0) >= policy.risePerMinute)
            let candidate = prompt?.glucose == latest?.glucose && concern ? prompt : nil
            delivery?(.init(at: now.timeIntervalSince1970, decision: candidate?.decision ?? .quiet,
                            state: latest?.state, episode: latest?.episode,
                            glucoseObservedAt: readings.keys.max(), reliable: !storageFailed && concern))
        } catch {
            if !storageFailed { status = "Local input read failed; no claim that missing records mean no action." }
            invalidateDelivery(now: now)
        }
    }

    private func invalidateDelivery(now: Date) {
        delivery?(.init(at: now.timeIntervalSince1970, decision: .quiet, state: nil,
                        episode: nil, glucoseObservedAt: nil, reliable: false))
    }

    @discardableResult
    private func accept(_ entry: StoredEvent) -> Evaluation? {
        guard let event = entry.event else { return nil }
        if let r = entry.reading { readings[r.observedAt] = r.glucose }
        if let c = entry.context { knownContexts[c.id] = c }
        events.append(entry)
        let row = engine?.process(event)
        if let row {
            if history.last?.reason != row.reason || history.last?.state != row.state || row.decision.isPrompt {
                history.append(row); history = Array(history.suffix(100))
            }
            latest = row
        }
        return row
    }

    @discardableResult
    private func persist() -> Bool {
        guard !storageFailed, journalLoaded else { return false }
        guard events.count > persistedEventCount else { return true }
        guard protectedDataAvailable() else {
            showPendingSave()
            return false
        }
        do {
            let bytes = try JSONEncoder().encode(Payload(events: events))
            try writeJournal(bytes, file)
            persistedEventCount = events.count
            status = "Attention journal · C-v2 prompts · \(events.count) locally retained events"
            return true
        } catch {
            // Lock can occur between the availability check and the atomic write.
            // Keep the bounded in-memory sequence and retry when data is available.
            if !protectedDataAvailable() {
                showPendingSave()
                return false
            }
            storageFailed = true
            status = "Research journal could not be saved; recording paused, existing file preserved."
            return false
        }
    }

    private func showPendingSave() {
        status = "Phone locked · \(events.count - persistedEventCount) observations waiting in memory to save after unlock. Unsaved observations are lost if the app closes."
    }

    private func updateIOB(now: Date) {
        if UserDefaults.standard.dataFlowPolicy.externalIOBSource == nil && !UserDefaults.standard.bool(forKey: "attentionIOBModelConfirmed.v1") {
            iobText = "Unknown — choose the same insulin model as your phone below. No default assumed."
            return
        }
        let metric = TherapyMetricsManager.shared.snapshot(at: now).iob
        if let value = metric.value(at: now) {
            iobText = "\(String(format: "%.2f", value)) U · \(metric.source.rawValue) · xDrip estimate at \(metric.referenceDate.formatted(date: .omitted, time: .shortened))"
        } else {
            iobText = "Unknown · \(metric.source.rawValue) · \(metric.reason?.rawValue ?? "expired")"
        }
    }

    /// Synthetic replay never enters the retained live research journal or treatment store.
    static func syntheticSummary() -> [String] { AttentionFrozenShadow.syntheticSummary() }
}

extension AttentionFrozenShadow.Input {
    /// Plain-value copy of a C-v2 event for the frozen C-v1 comparison.
    init(_ event: Event) {
        switch event {
        case .reading(let r): self = .reading(observedAt: r.observedAt, receivedAt: r.receivedAt, glucose: r.glucose)
        case .context(let c): self = .context(id: c.id, kind: c.kind.rawValue, occurredAt: c.occurredAt, recordedAt: c.recordedAt,
                                               endedAt: c.endedAt, reminderAt: c.reminderAt, retracted: c.retracted)
        case .tick(let t): self = .tick(t)
        }
    }
}

private final class AttentionShadowFactsSource {
    private let context: NSManagedObjectContext
    init(coreDataManager: CoreDataManager) {
        context = NSManagedObjectContext(concurrencyType: .privateQueueConcurrencyType)
        context.persistentStoreCoordinator = coreDataManager.privateManagedObjectContext.persistentStoreCoordinator
    }
    func snapshot(now: Date) throws -> AttentionShadowRuntime.Facts {
        // Reset this dedicated read-only context so edits/deletions are observed, not cached.
        var result: Result<AttentionShadowRuntime.Facts, Error>!
        context.performAndWait {
            do {
                context.reset()
                let bg = BgReading.fetchRequest()
                bg.predicate = NSPredicate(format: "timeStamp >= %@ AND timeStamp <= %@ AND calculatedValue > 0", now.addingTimeInterval(-2 * 3600) as NSDate, now as NSDate)
                bg.sortDescriptors = [NSSortDescriptor(key: "timeStamp", ascending: true)]
                let samples = try context.fetch(bg).map {
                    Reading($0.timeStamp.timeIntervalSince1970, $0.calculatedValue, receivedAt: now.timeIntervalSince1970)
                }
                let request = TreatmentEntry.fetchRequest()
                request.predicate = NSPredicate(format: "date >= %@ AND date <= %@", now.addingTimeInterval(-24 * 3600) as NSDate, now as NSDate)
                let treatments = try context.fetch(request)
                var inputs = treatments.filter { $0.treatmentType == .Insulin && $0.value.isFinite && $0.value > 0 }.map {
                    Context(id: "insulin:" + $0.objectID.uriRepresentation().absoluteString, kind: .recordedInsulin,
                            occurredAt: $0.date.timeIntervalSince1970, recordedAt: now.timeIntervalSince1970, retracted: $0.treatmentdeleted)
                }
                guard let local = AttentionContextStore.shared.events() else {
                    result = .success(.init(readings: samples, contexts: nil)); return
                }
                inputs += local.filter { $0.occurredAt <= now }.map {
                    Context(id: $0.id.uuidString, kind: $0.kind == .ate ? .ate : .exercise,
                            occurredAt: $0.occurredAt.timeIntervalSince1970, recordedAt: now.timeIntervalSince1970,
                            endedAt: $0.endedAt.flatMap { $0 <= now ? $0.timeIntervalSince1970 : nil }, retracted: $0.undoneAt != nil)
                }
                result = .success(.init(readings: samples, contexts: inputs.sorted { $0.id < $1.id }))
            } catch { result = .failure(error) }
        }
        return try result.get()
    }
}
