//
//  AttentionContextEvent.swift
//  xdrip
//
//  Domain record for explicit, local attention context.
//

import Foundation

/// A user-entered fact or intent used as context by the Attention feature.
/// It deliberately remains distinct from xDrip treatment records.
struct AttentionContextEvent: Codable, Identifiable {
    enum Kind: String, Codable {
        case ate, exercise
    }

    enum MealSize: String, Codable, CaseIterable, Identifiable {
        case small, medium, large

        var id: String { rawValue }
        var title: String { rawValue.capitalized }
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
    /// The most recent explicit correction to this event. Older v1 records
    /// migrate with their recorded time as this value.
    var updatedAt: Date?
    var mealSize: MealSize?
    var note: String?
    var undoneAt: Date?
    var exerciseType: ExerciseType?
    var endedAt: Date?
}
