import Foundation
import AttentionReplayCore

/// Frozen C-v1, kept for comparison only. It never sends a notification.
/// This file is the only app file that imports the frozen engine, so its type names
/// never collide with C-v2's. Inputs are plain values; see AttentionShadowRuntime for the mapping.
struct AttentionFrozenShadow {
    static let policyName = Policy.reassessmentCandidates[0].name

    enum Input {
        case reading(observedAt: Double, receivedAt: Double, glucose: Double)
        case context(id: String, kind: String, occurredAt: Double, recordedAt: Double,
                     endedAt: Double?, reminderAt: Double?, retracted: Bool)
        case tick(Double)
    }

    private var engine = try? Engine(policy: Policy.reassessmentCandidates[0])

    /// Returns true when frozen C-v1 would have prompted for this input.
    mutating func wouldPrompt(_ input: Input) -> Bool {
        let event: Event
        switch input {
        case let .reading(observedAt, receivedAt, glucose):
            event = .reading(Reading(observedAt, glucose, receivedAt: receivedAt))
        case let .context(id, kind, occurredAt, recordedAt, endedAt, reminderAt, retracted):
            guard let kind = ContextKind(rawValue: kind) else { return false }
            event = .context(Context(id: id, kind: kind, occurredAt: occurredAt, recordedAt: recordedAt,
                                     endedAt: endedAt, reminderAt: reminderAt, retracted: retracted))
        case let .tick(at):
            event = .tick(at)
        }
        return engine?.process(event).decision.isPrompt ?? false
    }

    /// Synthetic replay of the frozen scenarios; never touches the live journal.
    static func syntheticSummary() -> [String] {
        Scenarios.all.map { scenario in
            do {
                let r = try Replay.run(scenario.data, policy: Policy.reassessmentCandidates[0])
                return "\(scenario.name): \(r.prompts.count) hypothetical prompts · \(r.silentResolutions) silent closures"
            } catch { return "\(scenario.name): replay unavailable" }
        }
    }
}
