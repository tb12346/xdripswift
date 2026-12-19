import Foundation

public struct Scenario {
    public var name: String
    public var expectation: String
    public var data: Dataset
    public init(name: String, expectation: String, data: Dataset) {
        self.name = name; self.expectation = expectation; self.data = data
    }
}

/// Invented traces express product frustrations, not clinical ground truth or personal data.
public enum Scenarios {
    public static func trace(_ points: [(Double, Double)], every minutes: Double = 5) -> [Reading] {
        guard let last = points.last else { return [] }
        return stride(from: points[0].0, through: last.0, by: minutes).map { t in
            let i = points.indices.dropLast().last(where: { points[$0].0 <= t }) ?? 0
            let a = points[i], b = points[min(i + 1, points.count - 1)]
            let proportion = b.0 == a.0 ? 0 : (t - a.0) / (b.0 - a.0)
            return Reading(t * 60, a.1 + proportion * (b.1 - a.1))
        }
    }
    public static let all: [Scenario] = {
        let high = trace([(0, 200), (180, 200)])
        let rising = trace([(0, 140), (30, 200), (60, 260), (90, 260)])
        let recovery = trace([(0, 230), (15, 230), (60, 150), (100, 150)])
        return [
            Scenario(name: "emerging-fall-at-ceiling", expectation: "C/D reassess an emerging fall once before an automatic ceiling prompt; convincing recovery stays quiet.", data: Dataset(readings: trace([(0, 220), (95, 220), (160, 129)]))),
            Scenario(name: "fresh-insulin-at-ceiling", expectation: "A newly recorded action can buy one observation-confirmation budget, not a fresh unlimited snooze.", data: Dataset(readings: trace([(0, 220), (180, 220)]), contexts: [Context(id: "ins", kind: .recordedInsulin, occurredAt: 100 * 60)])),
            Scenario(name: "dip-then-flat-high", expectation: "Tentative falling evidence cannot repeatedly postpone an unresolved flat high.", data: Dataset(readings: trace([(0, 220), (95, 220), (105, 210), (180, 210)]))),
            Scenario(name: "repeated-context-with-worsening", expectation: "C/D retain the worsening reference despite repeated context entries; action is not evidence of physiological success.", data: Dataset(readings: trace([(0, 220), (20, 220), (40, 290), (90, 290)]), contexts: [25, 30, 35, 40].map { Context(id: "ins-\($0)", kind: .recordedInsulin, occurredAt: Double($0 * 60)) })),
            Scenario(name: "unchanged-high", expectation: "One situation, fewer repeated nags; bounded re-attention, never indefinite silence.", data: Dataset(readings: high)),
            Scenario(name: "worsening-during-snooze", expectation: "Fresh material worsening can prompt before a fixed one-hour snooze ends.", data: Dataset(readings: rising, contexts: [Context(id: "ack", kind: .acknowledged, occurredAt: 30 * 60)])),
            Scenario(name: "recorded-action-then-recovery", expectation: "Recorded action buys time; sustained recovery closes quietly, without claiming the action caused it.", data: Dataset(readings: recovery, contexts: [Context(id: "ins", kind: .recordedInsulin, occurredAt: 0)])),
            Scenario(name: "meal-rise-settles", expectation: "Ate buys patience; a self-settling meal rise can avoid an interruption.", data: Dataset(readings: trace([(0, 130), (30, 195), (60, 150), (100, 150)]), contexts: [Context(id: "meal", kind: .ate, occurredAt: 0)])),
            Scenario(name: "exercise-with-worsening", expectation: "Exercise raises patience, but does not hide material worsening.", data: Dataset(readings: rising, contexts: [Context(id: "ex", kind: .exercise, occurredAt: 0)])),
            Scenario(name: "single-spike", expectation: "A single invented high sample must not prompt or establish recovery.", data: Dataset(readings: trace([(0, 130), (20, 130), (25, 220), (30, 130), (70, 130)]))),
            Scenario(name: "falling-but-still-high", expectation: "Sustained falling glucose can quiet attention without prematurely resolving a still-high episode.", data: Dataset(readings: trace([(0, 300), (10, 300), (100, 200)]))),
            Scenario(name: "missing-context", expectation: "No context means unknown actions, not proof nothing happened; persistent high remains evaluable.", data: Dataset(readings: high)),
            Scenario(name: "gap-during-recovery", expectation: "A gap breaks persistence; do not resolve across unobserved time.", data: Dataset(readings: trace([(0, 220), (30, 155)]).filter { $0.observedAt <= 25 * 60 } + [Reading(100 * 60, 155)])),
            Scenario(name: "backdated-exercise", expectation: "Exercise entered later must not alter earlier decisions; it can affect the current episode.", data: Dataset(readings: high, contexts: [Context(id: "late", kind: .exercise, occurredAt: 0, recordedAt: 30 * 60)])),
            Scenario(name: "low-rebound", expectation: "An observed low followed by a rebound is not treated as an ordinary early-rise prompt.", data: Dataset(readings: trace([(0, 65), (25, 165), (45, 150), (80, 150)]))),
            Scenario(name: "reminder-weak-improvement", expectation: "A slight dip must not silently cancel an explicitly requested reminder.", data: Dataset(readings: trace([(0, 210), (20, 210), (40, 205), (60, 205)]), contexts: [Context(id: "remind", kind: .reminder, occurredAt: 20 * 60, reminderAt: 40 * 60)])),
            Scenario(name: "context-undo", expectation: "Undo removes patience from now onward; it does not rewrite previous decisions.", data: Dataset(readings: high, contexts: [Context(id: "ex", kind: .exercise, occurredAt: 0), Context(id: "ex", kind: .exercise, occurredAt: 0, recordedAt: 25 * 60, retracted: true)])),
            Scenario(name: "immediate-reversal", expectation: "A near-term reversal links back to the recently resolved situation, not a fresh identity per reading.", data: Dataset(readings: trace([(0, 210), (20, 210), (40, 150), (75, 150), (90, 210), (120, 210)])))
        ]
    }()
}
