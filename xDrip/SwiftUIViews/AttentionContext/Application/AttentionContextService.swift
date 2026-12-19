//
//  AttentionContextService.swift
//  xdrip
//
//  Application operations for local Attention context.
//

import Foundation

extension Notification.Name {
    /// Posted after a local Attention context operation completes. This is
    /// UI-only context; it is not an alert, dosing, or treatment notification.
    static let attentionContextDidChange = Notification.Name("attentionContextDidChange")
}

/// Owns the feature's context operations. Screens depend on this application
/// seam rather than directly on a UserDefaults-backed implementation.
final class AttentionContextService {
    static let shared = AttentionContextService(repository: AttentionContextStore.shared)

    private let repository: AttentionContextRepository
    private let lock = NSLock()
    private(set) var storageState: AttentionContextStorageState = .available

    init(repository: AttentionContextRepository) {
        self.repository = repository
    }

    @discardableResult
    func recordAte(now: Date = .now) -> AttentionContextEvent? {
        let event = AttentionContextEvent(
            id: UUID(),
            kind: .ate,
            occurredAt: now,
            recordedAt: now,
            updatedAt: now,
            mealSize: nil,
            note: nil,
            undoneAt: nil,
            exerciseType: nil,
            endedAt: nil
        )
        return mutate { events in
            events.append(event)
            return event
        }
    }

    @discardableResult
    func updateAte(id: UUID, occurredAt: Date, mealSize: AttentionContextEvent.MealSize?, note: String?, now: Date = .now) -> Bool {
        mutate { events in
            guard let index = events.firstIndex(where: { $0.id == id && $0.kind == .ate }) else { return false }
            events[index].occurredAt = occurredAt
            events[index].mealSize = mealSize
            let trimmedNote = note?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            events[index].note = trimmedNote.nilIfEmpty
            events[index].updatedAt = now
            return true
        } ?? false
    }

    @discardableResult
    func undo(id: UUID, now: Date = .now) -> Bool {
        mutate { events in
            guard let index = events.firstIndex(where: { $0.id == id }) else { return false }
            events[index].undoneAt = now
            events[index].updatedAt = now
            return true
        } ?? false
    }

    @discardableResult
    func recordExercise(start: Date, end: Date? = nil, type: AttentionContextEvent.ExerciseType?, now: Date = .now) -> AttentionContextEvent? {
        let event = AttentionContextEvent(
            id: UUID(),
            kind: .exercise,
            occurredAt: start,
            recordedAt: now,
            updatedAt: now,
            mealSize: nil,
            note: nil,
            undoneAt: nil,
            exerciseType: type,
            endedAt: end
        )
        return mutate { events in
            events.append(event)
            return event
        }
    }

    @discardableResult
    func endExercise(id: UUID, at end: Date = .now, type: AttentionContextEvent.ExerciseType?) -> Bool {
        mutate { events in
            guard let index = events.firstIndex(where: { $0.id == id && $0.kind == .exercise }) else { return false }
            events[index].endedAt = max(end, events[index].occurredAt)
            events[index].exerciseType = type
            events[index].updatedAt = end
            return true
        } ?? false
    }

    @discardableResult
    func updateExercise(id: UUID, start: Date, end: Date?, type: AttentionContextEvent.ExerciseType?, now: Date = .now) -> Bool {
        mutate { events in
            guard let index = events.firstIndex(where: { $0.id == id && $0.kind == .exercise }) else { return false }
            events[index].occurredAt = start
            events[index].endedAt = end.map { max($0, start) }
            events[index].exerciseType = type
            events[index].updatedAt = now
            return true
        } ?? false
    }

    func activeExercise() -> AttentionContextEvent? {
        readEvents()?
            .filter { $0.kind == .exercise && $0.undoneAt == nil && $0.endedAt == nil }
            .max(by: { $0.occurredAt < $1.occurredAt })
    }

    /// Visible local context for the Treatments timeline. These events are not
    /// medical treatment entries and must not be uploaded as carbohydrate data.
    func activeEvents(since date: Date) -> [AttentionContextEvent] {
        readEvents()?.filter { $0.undoneAt == nil && $0.occurredAt >= date } ?? []
    }

    private func readEvents() -> [AttentionContextEvent]? {
        lock.lock()
        defer { lock.unlock() }
        let read = repository.loadEvents()
        storageState = read.storageState
        guard read.storageState == .available else { return nil }
        return read.events
    }

    private func mutate<T>(_ mutation: (inout [AttentionContextEvent]) -> T) -> T? {
        lock.lock()
        let read = repository.loadEvents()
        storageState = read.storageState
        guard read.storageState == .available else {
            lock.unlock()
            return nil
        }

        var events = read.events
        let result = mutation(&events)
        let saveState = repository.saveEvents(events)
        storageState = saveState
        lock.unlock()

        guard saveState == .available else { return nil }
        NotificationCenter.default.post(name: .attentionContextDidChange, object: nil)
        return result
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
