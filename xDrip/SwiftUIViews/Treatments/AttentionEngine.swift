//
//  AttentionEngine.swift
//  xdrip
//
//  Deterministic, local-only shadow episode domain. This file contains no
//  thresholds, notification delivery, dose logic, or automatic action.
//

import Foundation

enum AttentionEpisodeState: String, CaseIterable {
    case active = "Active"
    case resolving = "Resolving"
    case resolved = "Resolved"
}

enum AttentionEpisodeDecision: String, CaseIterable {
    case quiet = "Quiet"
    case notify = "Notify"
    case escalate = "Escalate"
    case resolve = "Resolve"
}

struct AttentionEpisodeEvaluation {
    let occurredAt: Date
    let label: String
    let candidateExists: Bool
    let recoveryIsPersistent: Bool
    let resolutionIsPersistent: Bool
    let attentionWouldHelp: Bool
    let materialDeterioration: Bool
    let priorAttention: Bool
    let rationale: String
}

struct AttentionEpisodeResult: Identifiable {
    let id = UUID()
    let occurredAt: Date
    let label: String
    let state: AttentionEpisodeState
    let decision: AttentionEpisodeDecision
    let rationale: String
}

/// A facts-only observation. Omitted context is unknown, not a negative fact.
struct AttentionEngineObservation {
    struct GlucoseSample: Identifiable {
        let id = UUID()
        let occurredAt: Date
        let glucoseMgDl: Double
    }

    enum RecordedContext: String, Hashable {
        case ate
        case fastInsulin
        case activeExercise
    }

    let capturedAt: Date
    let glucoseSamples: [GlucoseSample]
    let recordedContext: Set<RecordedContext>
}

enum AttentionEvidenceAssessment {
    case policyNotConfigured
    case evaluation(AttentionEpisodeEvaluation)

    var explanation: String {
        switch self {
        case .policyNotConfigured:
            return "No provisional policy is configured, so this observation creates no episode evidence."
        case .evaluation(let evaluation):
            return evaluation.rationale
        }
    }
}

protocol AttentionEpisodeEvidencePolicy {
    func assess(_ observation: AttentionEngineObservation) -> AttentionEvidenceAssessment
}

/// The only runtime policy in this slice is intentionally inert. Candidate
/// values can be authored and replayed later, but none run against V7 data.
struct AttentionEngineNoPolicy: AttentionEpisodeEvidencePolicy {
    func assess(_ observation: AttentionEngineObservation) -> AttentionEvidenceAssessment {
        .policyNotConfigured
    }
}

/// State transition only. Evidence comes from an explicitly replay-validated
/// policy, never from this reducer.
struct AttentionEpisodeReducer {
    private(set) var state: AttentionEpisodeState?

    mutating func evaluate(_ evaluation: AttentionEpisodeEvaluation) -> AttentionEpisodeResult? {
        guard state != nil || evaluation.candidateExists else { return nil }
        guard state != .resolved || evaluation.candidateExists else { return nil }

        if evaluation.resolutionIsPersistent {
            state = .resolved
            return result(evaluation, .resolved, .resolve, "Persistent recovery closes this episode quietly.")
        }
        if evaluation.recoveryIsPersistent {
            state = .resolving
            return result(evaluation, .resolving, .quiet, "Recovery is convincing enough to reduce interruption urgency, but not to close the episode.")
        }

        state = .active
        if evaluation.materialDeterioration && evaluation.priorAttention {
            return result(evaluation, .active, .escalate, "Material deterioration overrides prior contextual patience.")
        }
        if evaluation.attentionWouldHelp {
            return result(evaluation, .active, .notify, "The situation is unresolved and attention would be useful now.")
        }
        return result(evaluation, .active, .quiet, "Keep observing; this is not an interruption instruction.")
    }

    private func result(_ evaluation: AttentionEpisodeEvaluation, _ state: AttentionEpisodeState, _ decision: AttentionEpisodeDecision, _ suffix: String) -> AttentionEpisodeResult {
        .init(occurredAt: evaluation.occurredAt, label: evaluation.label, state: state, decision: decision, rationale: "\(evaluation.rationale) \(suffix)")
    }
}
