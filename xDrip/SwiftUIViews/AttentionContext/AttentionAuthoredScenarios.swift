//
//  AttentionAuthoredScenarios.swift
//  xdrip
//
//  Non-clinical, deterministic behaviour examples for the DEBUG replay lab.
//  They are authored product expectations, not thresholds or medical advice.
//

import Foundation

struct AttentionEngineScenario: Identifiable {
    let id: String
    let title: String
    let summary: String
    let evaluations: [AttentionEpisodeEvaluation]

    func replay() -> [AttentionEpisodeResult] {
        var reducer = AttentionEpisodeReducer()
        return evaluations.compactMap { reducer.evaluate($0) }
    }
}

enum AttentionEngineScenarios {
    static let all: [AttentionEngineScenario] = [
        scenario("watched-rise", "Watched developing rise", "A candidate can exist and remain quiet until stronger evidence says attention helps.", [
            ("Persistent developing rise", true, false, false, false, false, false, "Several consistent readings create one episode; a single reading would not."),
            ("Still developing", true, false, false, false, false, false, "No policy conclusion yet; continue gathering evidence.")
        ]),
        scenario("recorded-insulin", "Recorded action buys patience", "Recorded insulin is context, not proof of a sufficient dose or resolution.", [
            ("Unresolved situation", true, false, false, false, false, false, "The episode opens silently."),
            ("Recorded insulin context", true, false, false, false, false, false, "The record can justify patience while response remains plausible."),
            ("Persistent unresolved high", true, false, false, true, false, false, "Contextual patience is no longer enough; attention could be useful.")
        ]),
        scenario("recovery", "Recovery resolves silently", "A favourable sample starts Resolving; persistent recovery is required before Resolve.", [
            ("Candidate episode", true, false, false, false, false, false, "Watch one continuous situation."),
            ("Convincing improvement begins", true, true, false, false, false, false, "Improvement makes the engine quieter before closure."),
            ("Persistent recovery", true, false, true, false, false, false, "Position and trajectory have stayed favourable long enough to close.")
        ]),
        scenario("exercise-worsening", "Exercise does not grant immunity", "Exercise raises the future policy bar, but material fresh deterioration can still escalate an episode.", [
            ("Exercise-context rise", true, false, false, false, false, false, "Exercise is recorded context; the episode remains active and quiet."),
            ("Earlier attention", true, false, false, true, false, false, "An unresolved situation would have warranted attention."),
            ("Material deterioration", true, false, false, true, true, true, "Fresh worsening relative to what the user already knew can re-open attention.")
        ]),
        scenario("missing-context", "Missing context remains unknown", "No local food, insulin or Exercise record is not evidence that none occurred, and cannot resolve or interrupt an episode by itself.", [
            ("Sparse local observation", true, false, false, false, false, false, "The candidate remains quiet while local context is incomplete."),
            ("No additional record", true, false, false, false, false, false, "Absence of a local record remains unknown, not a negative event or a resolution.")
        ]),
        scenario("conflicting-context", "Conflicting context remains unknown", "Internally inconsistent local context does not create confidence, resolution or an interruption decision by itself.", [
            ("Conflicting local records", true, false, false, false, false, false, "The candidate remains quiet while the context cannot be interpreted confidently."),
            ("Conflict persists", true, false, false, false, false, false, "Conflicting records do not become evidence that treatment succeeded or failed.")
        ])
    ]

    private static func scenario(
        _ id: String,
        _ title: String,
        _ summary: String,
        _ rows: [(String, Bool, Bool, Bool, Bool, Bool, Bool, String)]
    ) -> AttentionEngineScenario {
        let start = Date(timeIntervalSinceReferenceDate: 0)
        return AttentionEngineScenario(
            id: id,
            title: title,
            summary: summary,
            evaluations: rows.enumerated().map { index, row in
                .init(
                    occurredAt: start.addingTimeInterval(Double(index) * 300),
                    label: row.0,
                    candidateExists: row.1,
                    recoveryIsPersistent: row.2,
                    resolutionIsPersistent: row.3,
                    attentionWouldHelp: row.4,
                    materialDeterioration: row.5,
                    priorAttention: row.6,
                    rationale: row.7
                )
            }
        )
    }
}
