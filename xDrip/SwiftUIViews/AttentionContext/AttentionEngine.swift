//
//  AttentionEngine.swift
//  xdrip
//
//  Shadow-mode episode reducer. It deliberately has no clinical thresholds,
//  notification scheduling, dose recommendation, or automatic action.
//

import Foundation

/// The durable lifecycle of a rising/high glucose situation. Context such as
/// food, recorded insulin and exercise is deliberately not represented as a
/// lifecycle state.
enum AttentionEpisodeState: String, CaseIterable {
    case active = "Active"
    case resolving = "Resolving"
    case resolved = "Resolved"
}

/// The shadow engine's outcome at one evaluation point. These are decisions,
/// not delivery instructions: this milestone never schedules a notification.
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

/// A compact, local-only input record for a future evidence policy. It keeps
/// facts observed by the app separate from inferences about what the user may
/// have done. In particular, an absent context entry is not represented here
/// as a negative fact.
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

/// The policy boundary between local facts and an episode evaluation. A policy
/// must be explicitly supplied and replay-validated before it can create
/// evidence for the reducer.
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

/// The only live policy included in this milestone. It is intentionally inert:
/// observations can be inspected locally, but no glucose boundary, timing
/// rule, IOB assumption or notification decision is silently introduced.
struct AttentionEngineNoPolicy: AttentionEpisodeEvidencePolicy {
    func assess(_ observation: AttentionEngineObservation) -> AttentionEvidenceAssessment {
        .policyNotConfigured
    }
}

/// Standardized CGM reporting bands exposed for orientation in the DEBUG
/// policy lab. They are deliberately not an Attention policy, notification
/// trigger, treatment recommendation, or live configuration.
enum AttentionEngineReportingReference {
    static let levelOneHyperglycemiaMgDl = 180.0
    static let levelTwoHyperglycemiaMgDl = 250.0
}

/// A deliberately small deterministic state reducer. The policy layer must
/// supply evidence terms after replay has selected and validated them; this
/// reducer does not claim any glucose boundary, timing window or IOB model.
struct AttentionEpisodeReducer {
    private(set) var state: AttentionEpisodeState?

    mutating func evaluate(_ evaluation: AttentionEpisodeEvaluation) -> AttentionEpisodeResult? {
        guard state != nil || evaluation.candidateExists else { return nil }
        // A resolved episode remains historical until a future policy explicitly
        // presents new candidate evidence (including any replay-tuned linkage
        // window). Ordinary subsequent evaluations must not silently reopen it.
        guard state != .resolved || evaluation.candidateExists else { return nil }

        if evaluation.resolutionIsPersistent {
            state = .resolved
            return result(for: evaluation, state: .resolved, decision: .resolve,
                          suffix: "Persistent recovery closes this episode quietly.")
        }

        if evaluation.recoveryIsPersistent {
            state = .resolving
            return result(for: evaluation, state: .resolving, decision: .quiet,
                          suffix: "Recovery is convincing enough to reduce interruption urgency, but not to close the episode.")
        }

        state = .active
        if evaluation.materialDeterioration && evaluation.priorAttention {
            return result(for: evaluation, state: .active, decision: .escalate,
                          suffix: "Material deterioration overrides prior contextual patience.")
        }
        if evaluation.attentionWouldHelp {
            return result(for: evaluation, state: .active, decision: .notify,
                          suffix: "The situation is unresolved and attention would be useful now.")
        }
        return result(for: evaluation, state: .active, decision: .quiet,
                      suffix: "Keep observing; this is not an interruption instruction.")
    }

    private func result(for evaluation: AttentionEpisodeEvaluation, state: AttentionEpisodeState, decision: AttentionEpisodeDecision, suffix: String) -> AttentionEpisodeResult {
        AttentionEpisodeResult(
            occurredAt: evaluation.occurredAt,
            label: evaluation.label,
            state: state,
            decision: decision,
            rationale: "\(evaluation.rationale) \(suffix)"
        )
    }
}

/// A local-only glucose trace for exercising the episode reducer without a
/// connected CGM or imported health history. The evidence labels are explicit
/// authoring inputs, not clinical thresholds inferred from the numbers.
struct AttentionEngineSyntheticTrace: Identifiable {
    struct Sample: Identifiable {
        enum Context: String, CaseIterable, Identifiable {
            case none = "No added context"
            case ate = "Ate recorded"
            case insulin = "Insulin recorded"
            case exercise = "Exercise active"
            case conflicting = "Conflicting context records"

            var id: String { rawValue }
        }

        struct Evidence {
            var candidateExists = false
            var recoveryIsPersistent = false
            var resolutionIsPersistent = false
            var attentionWouldHelp = false
            var materialDeterioration = false
            var priorAttention = false
        }

        let id = UUID()
        var minuteOffset: Int
        var glucoseMgDl: Double
        var context: Context
        var evidence: Evidence
    }

    let id: String
    var title: String
    var summary: String
    var samples: [Sample]

    func scenario() -> AttentionEngineScenario {
        AttentionEngineScenario(
            id: "synthetic-\(id)",
            title: title,
            summary: summary,
            evaluations: samples.map { sample in
                let contextDescription = sample.context == .none
                    ? "No added context was recorded."
                    : "Local synthetic context: \(sample.context.rawValue)."
                return AttentionEpisodeEvaluation(
                    occurredAt: Date(timeIntervalSinceReferenceDate: Double(sample.minuteOffset * 60)),
                    label: "T+\(sample.minuteOffset)m · \(sample.glucoseMgDl.formatted()) mg/dL",
                    candidateExists: sample.evidence.candidateExists,
                    recoveryIsPersistent: sample.evidence.recoveryIsPersistent,
                    resolutionIsPersistent: sample.evidence.resolutionIsPersistent,
                    attentionWouldHelp: sample.evidence.attentionWouldHelp,
                    materialDeterioration: sample.evidence.materialDeterioration,
                    priorAttention: sample.evidence.priorAttention,
                    rationale: "Synthetic input only. \(contextDescription) Evidence labels were set manually for replay; no clinical policy was inferred from this glucose value."
                )
            }
        )
    }
}

enum AttentionEngineSyntheticTraces {
    static let all: [AttentionEngineSyntheticTrace] = [
        AttentionEngineSyntheticTrace(
            id: "rising-with-meal",
            title: "Rising trace with Ate context",
            summary: "A synthetic developing rise. The final evidence tag is intentionally authored as a possible attention point, not calculated from a threshold.",
            samples: [
                sample(0, 105),
                sample(5, 125, context: .ate, candidate: true),
                sample(10, 150, candidate: true),
                sample(15, 180, candidate: true, attention: true)
            ]
        ),
        AttentionEngineSyntheticTrace(
            id: "insulin-patience",
            title: "Recorded insulin buys patience",
            summary: "A synthetic unresolved rise where recorded insulin is visible context, not proof that treatment is sufficient.",
            samples: [
                sample(0, 130, candidate: true),
                sample(5, 150, context: .insulin, candidate: true),
                sample(10, 165, candidate: true),
                sample(15, 190, candidate: true, attention: true)
            ]
        ),
        AttentionEngineSyntheticTrace(
            id: "recovery",
            title: "Persistent recovery",
            summary: "A synthetic rise followed by authored recovery and resolution evidence.",
            samples: [
                sample(0, 170, candidate: true, attention: true),
                sample(5, 155, candidate: true, recovery: true),
                sample(10, 135, candidate: true, resolution: true)
            ]
        ),
        AttentionEngineSyntheticTrace(
            id: "exercise-worsening",
            title: "Exercise and material worsening",
            summary: "Exercise is visible as context. A later escalation comes from an explicit material-worsening tag, never from exercise alone.",
            samples: [
                sample(0, 145, context: .exercise, candidate: true),
                sample(5, 165, context: .exercise, candidate: true, attention: true),
                sample(10, 205, context: .exercise, candidate: true, attention: true, deterioration: true, priorAttention: true)
            ]
        ),
        AttentionEngineSyntheticTrace(
            id: "missing-context",
            title: "Missing context stays unknown",
            summary: "A synthetic candidate with no added local context. Missing entries must not be read as proof that nothing happened or that the situation resolved.",
            samples: [
                sample(0, 120, candidate: true),
                sample(5, 140, candidate: true),
                sample(10, 160, candidate: true)
            ]
        ),
        AttentionEngineSyntheticTrace(
            id: "conflicting-context",
            title: "Conflicting context stays unknown",
            summary: "An invented internally inconsistent context record. It must not create confidence, resolution or an interruption decision on its own.",
            samples: [
                sample(0, 120, context: .conflicting, candidate: true),
                sample(5, 140, context: .conflicting, candidate: true),
                sample(10, 160, context: .conflicting, candidate: true)
            ]
        )
    ]

    private static func sample(
        _ minuteOffset: Int,
        _ glucoseMgDl: Double,
        context: AttentionEngineSyntheticTrace.Sample.Context = .none,
        candidate: Bool = false,
        recovery: Bool = false,
        resolution: Bool = false,
        attention: Bool = false,
        deterioration: Bool = false,
        priorAttention: Bool = false
    ) -> AttentionEngineSyntheticTrace.Sample {
        AttentionEngineSyntheticTrace.Sample(
            minuteOffset: minuteOffset,
            glucoseMgDl: glucoseMgDl,
            context: context,
            evidence: .init(
                candidateExists: candidate,
                recoveryIsPersistent: recovery,
                resolutionIsPersistent: resolution,
                attentionWouldHelp: attention,
                materialDeterioration: deterioration,
                priorAttention: priorAttention
            )
        )
    }
}
