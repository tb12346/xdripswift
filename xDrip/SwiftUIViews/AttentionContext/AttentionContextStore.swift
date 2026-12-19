//
//  AttentionContextStore.swift
//  xdrip
//
//  UserDefaults persistence adapter for local Attention context.
//

import Foundation

final class AttentionContextStore: AttentionContextRepository {
    static let shared = AttentionContextStore()

    private struct Payload: Codable {
        let schemaVersion: Int
        let events: [AttentionContextEvent]
    }

    private let storageKey: String
    private let legacyStorageKey: String
    private let userDefaults: UserDefaults
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()
    private let lock = NSLock()

    private static let schemaVersion = 2

    init(
        userDefaults: UserDefaults = .standard,
        storageKey: String = "attentionContextEvents.v2",
        legacyStorageKey: String = "attentionContextEvents.v1"
    ) {
        self.userDefaults = userDefaults
        self.storageKey = storageKey
        self.legacyStorageKey = legacyStorageKey
        encoder.dateEncodingStrategy = .iso8601
        decoder.dateDecodingStrategy = .iso8601
    }

    func loadEvents() -> AttentionContextRepositoryRead {
        lock.lock()
        defer { lock.unlock() }

        if let data = userDefaults.data(forKey: storageKey) {
            guard let payload = try? decoder.decode(Payload.self, from: data) else {
                return .init(events: [], storageState: .unavailable(.unreadableData))
            }
            guard payload.schemaVersion == Self.schemaVersion else {
                return .init(events: [], storageState: .unavailable(.unsupportedSchema(payload.schemaVersion)))
            }
            return .init(events: payload.events, storageState: .available)
        }

        return migrateLegacyEventsIfNeeded()
    }

    func saveEvents(_ events: [AttentionContextEvent]) -> AttentionContextStorageState {
        lock.lock()
        defer { lock.unlock() }
        return persist(events)
    }

    private func migrateLegacyEventsIfNeeded() -> AttentionContextRepositoryRead {
        guard let data = userDefaults.data(forKey: legacyStorageKey) else {
            return .init(events: [], storageState: .available)
        }
        guard let legacyEvents = try? decoder.decode([AttentionContextEvent].self, from: data) else {
            return .init(events: [], storageState: .unavailable(.unreadableData))
        }

        let migratedEvents = legacyEvents.map { event -> AttentionContextEvent in
            var migratedEvent = event
            migratedEvent.updatedAt = event.updatedAt ?? event.recordedAt
            return migratedEvent
        }
        guard persist(migratedEvents) == .available else {
            return .init(events: [], storageState: .unavailable(.migrationFailed))
        }
        userDefaults.removeObject(forKey: legacyStorageKey)
        return .init(events: migratedEvents, storageState: .available)
    }

    private func persist(_ events: [AttentionContextEvent]) -> AttentionContextStorageState {
        let payload = Payload(schemaVersion: Self.schemaVersion, events: events)
        guard let data = try? encoder.encode(payload) else { return .unavailable(.saveFailed) }
        userDefaults.set(data, forKey: storageKey)
        return .available
    }
}
