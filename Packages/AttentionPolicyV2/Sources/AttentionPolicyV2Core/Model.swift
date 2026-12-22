import Foundation

// Epoch seconds for history; relative seconds for synthetic fixtures. Never wall-clock reads.
public struct Reading: Codable, Equatable, Sendable {
    public var observedAt: Double
    public var receivedAt: Double
    public var glucose: Double
    public init(_ seconds: Double, _ glucose: Double, receivedAt: Double? = nil) {
        observedAt = seconds; self.glucose = glucose; self.receivedAt = receivedAt ?? seconds
    }
}

public enum ContextKind: String, Codable, Sendable {
    case ate, recordedInsulin, exercise, acknowledged, reminder
}

// Deliberately no dose, IOB estimate, carbohydrate quantity, note or device identifier.
// Revisions use the same ID and a later recordedAt; past replay is never rewritten.
public struct Context: Codable, Equatable, Sendable {
    public var id: String
    public var kind: ContextKind
    public var occurredAt: Double
    public var recordedAt: Double
    public var endedAt: Double?
    public var reminderAt: Double?
    public var retracted: Bool
    public init(id: String, kind: ContextKind, occurredAt: Double, recordedAt: Double? = nil,
                endedAt: Double? = nil, reminderAt: Double? = nil, retracted: Bool = false) {
        self.id = id; self.kind = kind; self.occurredAt = occurredAt
        self.recordedAt = recordedAt ?? occurredAt; self.endedAt = endedAt
        self.reminderAt = reminderAt; self.retracted = retracted
    }
}

public struct Dataset: Codable, Sendable {
    public var schemaVersion: Int = 1
    public var readings: [Reading]
    public var contexts: [Context]
    public init(readings: [Reading], contexts: [Context] = []) {
        self.readings = readings; self.contexts = contexts
    }
}

public enum EpisodeState: String, Codable, Sendable { case active, resolving, resolved }
public enum Decision: String, Codable, Sendable {
    case quiet, notify, escalate, resolve
    public var isPrompt: Bool { self == .notify || self == .escalate }
}

public struct Evaluation: Codable, Equatable, Sendable {
    public var at: Double
    public var episode: Int?
    public var state: EpisodeState?
    public var decision: Decision
    public var reason: String
    public var glucose: Double?
    public var slopePerMinute: Double?
    public var context: [ContextKind]
}

// All values below are named ENGINEERING HYPOTHESES, not selected clinical policy.
// Defaults are C-v1's "C-bounded-reassessment" values plus the C-v2 additions at the end.
// C-v2 never reads a dose, IOB or carb amount: only that insulin was recorded, and when.
public struct Policy: Codable, Equatable, Sendable {
    public var name = "C-v2-insulin-hold-projection"
    public var automaticReassessment = true
    public var high = 180.0
    public var risingFloor = 140.0
    public var risePerMinute = 1.0
    public var persistence = 15.0 * 60
    public var trendWindow = 15.0 * 60
    public var minimumTrendSpan = 10.0 * 60
    public var maxGap = 12.0 * 60
    public var improvementRate = -0.5
    public var improvementDuration = 10.0 * 60
    public var resolutionBelow = 170.0
    public var resolutionDuration = 20.0 * 60
    public var contextPatience = 45.0 * 60
    public var maximumQuiet = 90.0 * 60
    public var deteriorationDelta = 40.0
    public var deteriorationPersistence = 5.0 * 60
    public var minimumRealert = 10.0 * 60
    public var reopenWindow = 30.0 * 60
    public var lowRecoveryReference = 70.0
    public var lowRecoveryPatience = 30.0 * 60
    public var baselineSnooze = 60.0 * 60
    // C-v2: after recorded insulin, hold worsening and repeat prompts (explicit reminders still fire).
    public var insulinHold = 45.0 * 60
    // C-v2: "on track" means the longer-window trend reaches resolutionBelow within this horizon.
    public var projectionHorizon = 60.0 * 60
    public var projectionWindow = 30.0 * 60
    public var minimumProjectionSpan = 20.0 * 60
    // C-v2: quiet granted by a projection is non-renewable; if still high when it ends, prompt.
    public var projectionBudget = 60.0 * 60
    // C-v2: one check this long after recorded insulin: still above `high` and not clearly
    // falling -> prompt. Repeat prompts wait for it; worsening prompts resume after the hold.
    public var insulinCheckAfter = 120.0 * 60
    // C-v2: repeat interval while no insulin has been recorded for this high.
    public var noInsulinRepeat = 45.0 * 60
    // C-v2: if false, an untreated repeat needs only a current reading above `high`,
    // not an unbroken `persistence` run (highs hovering around the boundary still repeat).
    public var noInsulinRepeatNeedsSustained = false
    // C-v2: a high counts as untreated when no insulin was recorded within this window.
    public var untreatedAfter = 4.0 * 3600
    public init() {}
    public static var cV2: Policy { Policy() }
    public var isValid: Bool {
        let positive = [high, risingFloor, risePerMinute, persistence, trendWindow,
                        minimumTrendSpan, maxGap, improvementDuration, resolutionBelow,
                        resolutionDuration, contextPatience, maximumQuiet, deteriorationDelta, deteriorationPersistence,
                        minimumRealert, reopenWindow, lowRecoveryReference, lowRecoveryPatience, baselineSnooze,
                        insulinHold, projectionHorizon, projectionWindow, minimumProjectionSpan, projectionBudget,
                        noInsulinRepeat, untreatedAfter, insulinCheckAfter]
        return positive.allSatisfy { $0.isFinite && $0 > 0 }
            && improvementRate.isFinite && improvementRate < 0
            && risingFloor < high && resolutionBelow < high && lowRecoveryReference < risingFloor
            && minimumTrendSpan <= trendWindow && minimumRealert <= maximumQuiet
            && minimumProjectionSpan <= projectionWindow && trendWindow <= projectionWindow
            && minimumRealert <= noInsulinRepeat && insulinHold <= insulinCheckAfter
    }
}

public enum ReplayError: Error { case invalidDataset, conflictingReading, conflictingContext, invalidPolicy }

public enum Event: Sendable {
    case reading(Reading), context(Context), tick(Double)
    public var at: Double {
        switch self {
        case .reading(let r): return r.receivedAt
        case .context(let c): return c.recordedAt
        case .tick(let t): return t
        }
    }
}
