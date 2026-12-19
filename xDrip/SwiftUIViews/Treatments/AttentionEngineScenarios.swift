//
//  AttentionEngineScenarios.swift
//  xdrip
//
//  Non-clinical authored transition examples. These contain no thresholds.
//

import Foundation

struct AttentionEngineScenario: Identifiable {
    let id: String
    let title: String
    let evaluations: [AttentionEpisodeEvaluation]

    func replay() -> [AttentionEpisodeResult] {
        var reducer = AttentionEpisodeReducer()
        return evaluations.compactMap { reducer.evaluate($0) }
    }
}

enum AttentionEngineScenarios {
    static let all: [AttentionEngineScenario] = [
        make("watched-rise", "Watched developing rise", [
            (true, false, false, false, false, false, "A candidate can exist quietly while stronger evidence is gathered."),
            (true, false, false, false, false, false, "No policy conclusion yet; continue observing.")
        ]),
        make("insulin-patience", "Recorded insulin buys patience", [
            (true, false, false, false, false, false, "The episode opens silently."),
            (true, false, false, false, false, false, "Recorded insulin is context, not proof that treatment is sufficient."),
            (true, false, false, true, false, false, "Contextual patience is no longer enough; attention could be useful.")
        ]),
        make("recovery", "Recovery resolves silently", [
            (true, false, false, false, false, false, "Watch one continuous situation."),
            (true, true, false, false, false, false, "Improvement makes the engine quieter before closure."),
            (true, false, true, false, false, false, "Persistent recovery closes the episode.")
        ]),
        make("exercise-worsening", "Exercise does not grant immunity", [
            (true, false, false, false, false, false, "Exercise raises a future policy bar but does not close the episode."),
            (true, false, false, true, false, false, "An unresolved situation could warrant attention."),
            (true, false, false, true, true, true, "Fresh material worsening overrides contextual patience.")
        ])
    ]

    private static func make(_ id: String, _ title: String, _ rows: [(Bool, Bool, Bool, Bool, Bool, Bool, String)]) -> AttentionEngineScenario {
        let start = Date(timeIntervalSinceReferenceDate: 0)
        return .init(id: id, title: title, evaluations: rows.enumerated().map { index, row in
            .init(occurredAt: start.addingTimeInterval(Double(index) * 300), label: "Step \(index + 1)", candidateExists: row.0, recoveryIsPersistent: row.1, resolutionIsPersistent: row.2, attentionWouldHelp: row.3, materialDeterioration: row.4, priorAttention: row.5, rationale: row.6)
        })
    }
}
