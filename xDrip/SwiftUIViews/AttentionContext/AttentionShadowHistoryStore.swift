//
//  AttentionShadowHistoryStore.swift
//  xdrip
//
//  Privacy-minimised local audit store for shadow-mode inspection. It never
//  receives raw glucose values, treatment amounts, notes, or reading times.
//

import Foundation

struct AttentionEngineShadowHistoryEntry: Codable, Identifiable, Equatable {
    enum PolicyStatus: String, Codable {
        case notConfigured = "Policy not configured"
    }

    let id: UUID
    let observedAt: Date
    let glucoseSampleCount: Int
    let recordedContext: [String]
    let policyStatus: PolicyStatus
    let rationale: String
}

enum AttentionEngineShadowHistoryStorageState: Equatable {
    case available
    case unavailable
}

struct AttentionEngineShadowHistoryRead {
    let entries: [AttentionEngineShadowHistoryEntry]
    let storageState: AttentionEngineShadowHistoryStorageState
}

/// Counts describe only what was captured locally. Missing context remains
/// unknown, rather than evidence that nothing happened outside the app.
struct AttentionEngineShadowReview: Equatable {
    struct ContextRepresentation: Identifiable, Equatable {
        let rawValue: String
        let captureCount: Int
        var id: String { rawValue }
    }

    let storageState: AttentionEngineShadowHistoryStorageState
    let captureCount: Int
    let capturesWithRecordedContext: Int
    let capturesWithoutRecordedContext: Int
    let contextRepresentation: [ContextRepresentation]

    /// Local history supports review only, never candidate-policy promotion.
    var policySelectionIsBlocked: Bool { true }

    static func make(from history: AttentionEngineShadowHistoryRead) -> Self {
        let contextCounts = history.entries.flatMap(\.recordedContext).reduce(into: [String: Int]()) { counts, context in
            counts[context, default: 0] += 1
        }
        return .init(
            storageState: history.storageState,
            captureCount: history.entries.count,
            capturesWithRecordedContext: history.entries.filter { !$0.recordedContext.isEmpty }.count,
            capturesWithoutRecordedContext: history.entries.filter(\.recordedContext.isEmpty).count,
            contextRepresentation: contextCounts.map { .init(rawValue: $0.key, captureCount: $0.value) }.sorted { $0.rawValue < $1.rawValue }
        )
    }
}

/// Dedicated local storage. This does not share V7 context payloads and has no
/// Nightscout path.
final class AttentionEngineShadowHistoryStore {
    static let shared = AttentionEngineShadowHistoryStore()

    private let userDefaults: UserDefaults
    private let storageKey: String
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    init(userDefaults: UserDefaults = .standard, storageKey: String = "attentionEngineShadowHistory.v1") {
        self.userDefaults = userDefaults
        self.storageKey = storageKey
        encoder.dateEncodingStrategy = .iso8601
        decoder.dateDecodingStrategy = .iso8601
    }

    func load() -> AttentionEngineShadowHistoryRead {
        guard let data = userDefaults.data(forKey: storageKey) else { return .init(entries: [], storageState: .available) }
        guard let entries = try? decoder.decode([AttentionEngineShadowHistoryEntry].self, from: data) else {
            return .init(entries: [], storageState: .unavailable)
        }
        return .init(entries: entries.sorted { $0.observedAt > $1.observedAt }, storageState: .available)
    }

    @discardableResult
    func capture(observation: AttentionEngineObservation, assessment: AttentionEvidenceAssessment) -> AttentionEngineShadowHistoryStorageState {
        let read = load()
        guard read.storageState == .available else { return .unavailable }
        let entry = AttentionEngineShadowHistoryEntry(
            id: UUID(),
            observedAt: observation.capturedAt,
            glucoseSampleCount: observation.glucoseSamples.count,
            recordedContext: observation.recordedContext.map(\.rawValue).sorted(),
            policyStatus: .notConfigured,
            rationale: assessment.explanation
        )
        let entries = Array(([entry] + read.entries).prefix(50))
        guard let data = try? encoder.encode(entries) else { return .unavailable }
        userDefaults.set(data, forKey: storageKey)
        return .available
    }

    @discardableResult
    func clear() -> AttentionEngineShadowHistoryStorageState {
        userDefaults.removeObject(forKey: storageKey)
        return .available
    }
}
