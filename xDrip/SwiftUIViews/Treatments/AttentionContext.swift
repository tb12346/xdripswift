//
//  AttentionContext.swift
//  xdrip
//
//  Local-only meal and exercise context for the attention-management flow.
//

import Foundation

/// A user-entered fact used as future attention context. It is deliberately
/// not a carbohydrate or exercise-duration treatment record.
struct AttentionContextEvent: Codable, Identifiable {
    enum Kind: String, Codable { case ate, exercise }

    enum MealSize: String, Codable, CaseIterable, Identifiable {
        case small, medium, large
        var id: String { rawValue }
        var shortTitle: String { String(rawValue.prefix(1)).uppercased() }
    }

    enum ExerciseType: String, Codable, CaseIterable, Identifiable {
        case cardio, strength, mixed
        var id: String { rawValue }
        var title: String { rawValue.capitalized }
    }

    let id: UUID
    let kind: Kind
    var occurredAt: Date
    let recordedAt: Date
    var updatedAt: Date
    var mealSize: MealSize?
    var exerciseType: ExerciseType?
    var endedAt: Date?
    var undoneAt: Date?

    /// These fields make Nightscout mirroring durable and idempotent. They are
    /// deliberately metadata only: the local event remains the source record.
    var nightscoutSyncedAt: Date?
    var nightscoutDeletedAt: Date?
}

/// A versioned, device-local store. A storage problem remains explicit rather
/// than being interpreted as proof that no food or exercise was recorded.
final class AttentionContextStore {
    static let shared = AttentionContextStore()

    private struct Payload: Codable {
        let schemaVersion: Int
        let events: [AttentionContextEvent]
    }

    private let key = "attentionContextEvents.v2"
    private let lock = NSLock()
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    private init() {
        encoder.dateEncodingStrategy = .iso8601
        decoder.dateDecodingStrategy = .iso8601
    }

    func events() -> [AttentionContextEvent]? {
        lock.lock()
        defer { lock.unlock() }
        guard let data = UserDefaults.standard.data(forKey: key) else { return [] }
        guard let payload = try? decoder.decode(Payload.self, from: data), payload.schemaVersion == 2 else {
            return nil
        }
        return payload.events
    }

    /// Observers of `.attentionContextDidChange` run synchronously and commonly call `events()`,
    /// so the notification is posted only after the (non-recursive) lock is released. Posting
    /// while holding it deadlocked the main thread and iOS killed the app (trial, 2026-12-23/26).
    @discardableResult
    func update(_ change: (inout [AttentionContextEvent]) -> Void) -> Bool {
        let saved: Bool = {
            lock.lock()
            defer { lock.unlock() }
            var storedEvents: [AttentionContextEvent]
            if let data = UserDefaults.standard.data(forKey: key) {
                guard let payload = try? decoder.decode(Payload.self, from: data), payload.schemaVersion == 2 else {
                    return false
                }
                storedEvents = payload.events
            } else {
                storedEvents = []
            }
            change(&storedEvents)
            guard let data = try? encoder.encode(Payload(schemaVersion: 2, events: storedEvents)) else { return false }
            UserDefaults.standard.set(data, forKey: key)
            return true
        }()
        if saved {
            NotificationCenter.default.post(name: .attentionContextDidChange, object: nil)
        }
        return saved
    }
}

extension Notification.Name {
    static let attentionContextDidChange = Notification.Name("attentionContextDidChange")
}

/// Application seam for local context creation and exercise lifecycle.
final class AttentionContextService {
    static let shared = AttentionContextService()
    private let store = AttentionContextStore.shared

    private init() {}

    @discardableResult
    func recordAte(at date: Date, size: AttentionContextEvent.MealSize?) -> Bool {
        let now = Date()
        let event = AttentionContextEvent(
            id: UUID(), kind: .ate, occurredAt: date, recordedAt: now,
            updatedAt: now, mealSize: size, exerciseType: nil, endedAt: nil, undoneAt: nil,
            nightscoutSyncedAt: nil, nightscoutDeletedAt: nil
        )
        return store.update { $0.append(event) }
    }

    @discardableResult
    func startExercise(at date: Date, type: AttentionContextEvent.ExerciseType?) -> Bool {
        let now = Date()
        let event = AttentionContextEvent(
            id: UUID(), kind: .exercise, occurredAt: date, recordedAt: now,
            updatedAt: now, mealSize: nil, exerciseType: type, endedAt: nil, undoneAt: nil,
            nightscoutSyncedAt: nil, nightscoutDeletedAt: nil
        )
        return store.update { $0.append(event) }
    }

    @discardableResult
    func finishExercise(at date: Date, type: AttentionContextEvent.ExerciseType?) -> Bool {
        guard let active = activeExercise() else {
            let now = Date()
            let event = AttentionContextEvent(
                id: UUID(), kind: .exercise, occurredAt: date, recordedAt: now,
                updatedAt: now, mealSize: nil, exerciseType: type, endedAt: date, undoneAt: nil,
                nightscoutSyncedAt: nil, nightscoutDeletedAt: nil
            )
            return store.update { $0.append(event) }
        }

        return store.update { events in
            guard let index = events.firstIndex(where: { $0.id == active.id }) else { return }
            events[index].endedAt = max(date, events[index].occurredAt)
            events[index].exerciseType = type
            events[index].updatedAt = Date()
        }
    }

    func activeExercise() -> AttentionContextEvent? {
        store.events()?
            .filter { $0.kind == .exercise && $0.undoneAt == nil && $0.endedAt == nil }
            .max(by: { $0.occurredAt < $1.occurredAt })
    }

    /// Updates a local food or exercise fact without translating it into a numeric treatment.
    @discardableResult
    func updateEvent(_ event: AttentionContextEvent) -> Bool {
        var updatedEvent = event
        updatedEvent.updatedAt = Date()

        return store.update { events in
            guard let index = events.firstIndex(where: { $0.id == updatedEvent.id }) else { return }
            events[index] = updatedEvent
        }
    }

    /// Marks a context fact as corrected. An already-mirrored record will be
    /// deleted remotely on the next configured Nightscout sync.
    @discardableResult
    func undoEvent(id: UUID) -> Bool {
        store.update { events in
            guard let index = events.firstIndex(where: { $0.id == id }) else { return }
            events[index].undoneAt = Date()
            events[index].updatedAt = Date()
        }
    }

    /// Returns one event requiring a Nightscout operation. Food is mirrored
    /// immediately; exercise is mirrored once its explicit end time is known,
    /// avoiding a false duration while it is still active.
    func nextEventNeedingNightscoutSync() -> AttentionContextEvent? {
        guard let events = store.events() else { return nil }

        return events
            .sorted { $0.updatedAt < $1.updatedAt }
            .first { event in
                if event.undoneAt != nil {
                    return event.nightscoutSyncedAt != nil && event.nightscoutDeletedAt == nil
                }

                guard event.nightscoutDeletedAt == nil else { return false }
                guard event.kind != .exercise || event.endedAt != nil else { return false }
                return event.nightscoutSyncedAt == nil || event.updatedAt > (event.nightscoutSyncedAt ?? .distantPast)
            }
    }

    /// Records remote success only if the local event has not changed while
    /// the request was in flight. A newer edit stays queued for another sync.
    @discardableResult
    func markNightscoutSynced(id: UUID, version: Date) -> Bool {
        store.update { events in
            guard let index = events.firstIndex(where: { $0.id == id }),
                  events[index].undoneAt == nil,
                  events[index].updatedAt <= version else { return }
            events[index].nightscoutSyncedAt = Date()
        }
    }

    @discardableResult
    func markNightscoutDeleted(id: UUID, version: Date) -> Bool {
        store.update { events in
            guard let index = events.firstIndex(where: { $0.id == id }),
                  let undoneAt = events[index].undoneAt,
                  undoneAt <= version else { return }
            events[index].nightscoutDeletedAt = Date()
        }
    }
}
