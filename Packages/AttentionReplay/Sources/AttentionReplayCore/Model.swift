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
// None is imported by the app. Expose the complete configuration in every report.
public struct Policy: Codable, Equatable, Sendable {
    public var name = "candidate-A"
    public var automaticReassessment = false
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
    public init() {}
    public static var candidates: [Policy] {
        var a = Policy(); a.name = "A-shorter-wait"
        var b = a; b.name = "B-longer-wait"
        b.persistence = 25 * 60; b.contextPatience = 60 * 60; b.maximumQuiet = 120 * 60
        return [a, b]
    }
    public static var reassessmentCandidates: [Policy] {
        candidates.enumerated().map { index, original in
            var p = original
            p.name = index == 0 ? "C-bounded-reassessment" : "D-bounded-reassessment"
            p.automaticReassessment = true
            return p
        }
    }
    public var isValid: Bool {
        let positive = [high, risingFloor, risePerMinute, persistence, trendWindow,
                        minimumTrendSpan, maxGap, improvementDuration, resolutionBelow,
                        resolutionDuration, contextPatience, maximumQuiet, deteriorationDelta, deteriorationPersistence,
                        minimumRealert, reopenWindow, lowRecoveryReference, lowRecoveryPatience, baselineSnooze]
        return positive.allSatisfy { $0.isFinite && $0 > 0 }
            && improvementRate.isFinite && improvementRate < 0
            && risingFloor < high && resolutionBelow < high && lowRecoveryReference < risingFloor
            && minimumTrendSpan <= trendWindow && minimumRealert <= maximumQuiet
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
