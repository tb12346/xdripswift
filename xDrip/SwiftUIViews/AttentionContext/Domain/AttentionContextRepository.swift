//
//  AttentionContextRepository.swift
//  xdrip
//
//  Storage boundary for Attention context.
//

import Foundation

/// The persistence boundary for local Attention context. The domain and UI do
/// not know which storage implementation sits behind this protocol.
enum AttentionContextStorageFailure: Equatable {
    case unreadableData
    case unsupportedSchema(Int)
    case migrationFailed
    case saveFailed
}

/// Storage health is explicit: unavailable context is never silently treated
/// as proof that no context was recorded.
enum AttentionContextStorageState: Equatable {
    case available
    case unavailable(AttentionContextStorageFailure)
}

struct AttentionContextRepositoryRead {
    let events: [AttentionContextEvent]
    let storageState: AttentionContextStorageState
}

protocol AttentionContextRepository {
    func loadEvents() -> AttentionContextRepositoryRead
    func saveEvents(_ events: [AttentionContextEvent]) -> AttentionContextStorageState
}
