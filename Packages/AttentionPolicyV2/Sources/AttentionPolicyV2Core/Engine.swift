import Foundation

/// C-v2. Pure, deterministic state machine derived from frozen C-v1. Owns no IO, clock, notification or treatment path.
/// Differences from C-v1, using only WHEN insulin was recorded (never dose, IOB or carbs):
/// - a 45 min hold on worsening/repeat prompts after recorded insulin;
/// - one check 2 h after recorded insulin: still high and not clearly falling -> prompt;
/// - untreated highs (no insulin in 4 h) repeat every 45 min while any reading is above the boundary;
/// - a bounded, non-renewable "on track" projection can defer a repeat while clearly falling.
public struct Engine {
    public let policy: Policy
    private var samples: [Reading] = []
    private var contexts: [String: Context] = [:]
    private var lastEvaluation = -Double.infinity
    private var nextID = 0
    private var episode: Int?
    private var state: EpisodeState?
    private var openedAt: Double?
    private var resolvedAt: Double?
    private var evidenceSince: Double?
    private var improvingSince: Double?
    private var belowSince: Double?
    private var worseningSince: Double?
    private var lastPromptAt: Double?
    private var lastPromptValue: Double?
    private var patienceAnchor: Double?
    private var lastLowAt: Double?
    private var completedReminders: Set<String> = []
    // One non-renewable observation budget per automatic prompt cycle, not insulin action time.
    private var reassessmentUntil: Double?
    // C-v2 state.
    private var history: [Reading] = []
    private var checkedInsulin: Set<Double> = []
    private var projectionUntil: Double?

    public init(policy: Policy) throws {
        guard policy.isValid else { throw ReplayError.invalidPolicy }
        self.policy = policy
    }

    private mutating func breakContinuity() {
        samples.removeAll(); history.removeAll(); evidenceSince = nil; improvingSince = nil; belowSince = nil; worseningSince = nil
        if state == .resolving { state = .active }
    }

    public mutating func process(_ event: Event) -> Evaluation {
        let now = event.at
        func output(_ decision: Decision, _ reason: String, slope: Double? = nil) -> Evaluation {
            Evaluation(at: now, episode: episode, state: state, decision: decision, reason: reason,
                       glucose: samples.last?.glucose, slopePerMinute: slope,
                       context: contexts.values.filter { !$0.retracted && $0.occurredAt <= now }
                        .map(\.kind).sorted { $0.rawValue < $1.rawValue })
        }
        guard now.isFinite, now >= lastEvaluation else {
            return output(.quiet, "Out-of-order event ignored; no current inference")
        }
        lastEvaluation = now
        switch event {
        case .reading(let r):
            guard r.glucose.isFinite, r.glucose > 0, r.observedAt.isFinite,
                  r.observedAt <= now else {
                breakContinuity()
                return output(.quiet, "Invalid reading; continuity unknown, not resolved")
            }
            if let previous = samples.last {
                if r.observedAt <= previous.observedAt {
                    // Normal batch replay rejects conflicts before running any policy.
                    if r.observedAt == previous.observedAt && r.glucose != previous.glucose { breakContinuity() }
                    return output(.quiet, "Duplicate or late reading; no fresh evidence")
                }
                if r.observedAt - previous.observedAt > policy.maxGap { breakContinuity() }
            }
            samples.append(r)
            samples.removeAll { $0.observedAt < r.observedAt - policy.trendWindow }
            history.append(r)
            history.removeAll { $0.observedAt < r.observedAt - policy.projectionWindow }
            if r.glucose < policy.lowRecoveryReference { lastLowAt = r.observedAt }
        case .context(let c):
            guard c.occurredAt.isFinite, c.occurredAt <= now else {
                return output(.quiet, "Future or invalid context ignored")
            }
            if let old = contexts[c.id], old.recordedAt > c.recordedAt {
                return output(.quiet, "Older context revision ignored")
            }
            contexts[c.id] = c
            if !c.retracted && !policy.automaticReassessment {
                patienceAnchor = samples.last?.glucose; worseningSince = nil
            }
        case .tick: break
        }
        guard let latest = samples.last, now - latest.observedAt <= policy.maxGap else {
            breakContinuity()
            return output(.quiet, "Glucose unavailable or stale; no trajectory or resolution claim")
        }
        let glucose = latest.glucose
        let slope = trend()
        let rising = glucose >= policy.risingFloor && (slope ?? 0) >= policy.risePerMinute
        let concern = glucose >= policy.high || rising
        if concern { evidenceSince = evidenceSince ?? latest.observedAt } else { evidenceSince = nil }

        if (state == nil || state == .resolved) && concern {
            let linked = resolvedAt.map { now - $0 <= policy.reopenWindow } ?? false
            if !linked {
                nextID += 1; episode = nextID; lastPromptAt = nil; lastPromptValue = nil
                reassessmentUntil = nil; projectionUntil = nil
            }
            openedAt = now; state = .active; resolvedAt = nil
            patienceAnchor = glucose; improvingSince = nil; belowSince = nil
        }
        guard state != nil, state != .resolved else {
            return output(.quiet, "No unresolved rising/high episode; unlogged actions remain unknown", slope: slope)
        }

        if let slope, slope <= policy.improvementRate {
            improvingSince = improvingSince ?? latest.observedAt
        } else { improvingSince = nil }
        let recovering = improvingSince.map { latest.observedAt - $0 >= policy.improvementDuration } ?? false
        if glucose < policy.resolutionBelow && slope != nil && !rising {
            belowSince = belowSince ?? latest.observedAt
        } else { belowSince = nil }
        if belowSince.map({ latest.observedAt - $0 >= policy.resolutionDuration }) == true {
            state = .resolved; resolvedAt = now; evidenceSince = nil; projectionUntil = nil
            for c in contexts.values where c.kind == .reminder { completedReminders.insert(reminderKey(c)) }
            return output(.resolve, "Sustained below-boundary evidence; close quietly, cancel reminders", slope: slope)
        }
        state = recovering ? .resolving : .active

        let sustained = evidenceSince.map { latest.observedAt - $0 >= policy.persistence } ?? false
        let sufficientlyObserved = samples.count >= 3 && slope != nil
        let sincePrompt = now - (lastPromptAt ?? openedAt ?? now)
        // Rising from in-range into the watch region is not itself "material worsening".
        // Confirm the change with multiple fresh samples; one spike cannot override patience.
        let worseningBoundary = max(policy.high, patienceAnchor ?? lastPromptValue ?? glucose) + policy.deteriorationDelta
        if glucose >= worseningBoundary {
            worseningSince = worseningSince ?? latest.observedAt
        } else { worseningSince = nil }
        let material = sufficientlyObserved
            && worseningSince.map({ latest.observedAt - $0 >= policy.deteriorationPersistence }) == true
            && sincePrompt >= policy.minimumRealert
            && !recovering
        let activeContexts = contexts.values.filter {
            !$0.retracted && $0.occurredAt <= now && $0.kind != .reminder
                && ($0.kind == .exercise
                    ? ($0.endedAt.map { now - $0 <= policy.contextPatience } ?? true)
                    : now - $0.occurredAt <= policy.contextPatience)
        }
        let lowRecovery = lastLowAt.map { now - $0 <= policy.lowRecoveryPatience } ?? false
        let pendingReminders = contexts.values.filter {
            !$0.retracted && $0.kind == .reminder && $0.reminderAt != nil
                && !completedReminders.contains(reminderKey($0))
        }

        func decisionReason(_ reason: String) -> String {
            reason + (activeContexts.isEmpty ? "; unlogged actions unknown" : "; recorded context is not proof of treatment effect")
        }
        func prompt(_ decision: Decision, _ reason: String) -> Evaluation {
            lastPromptAt = now; lastPromptValue = glucose; patienceAnchor = glucose; worseningSince = nil
            reassessmentUntil = nil; projectionUntil = nil
            for c in pendingReminders { completedReminders.insert(reminderKey(c)) }
            return output(decision, decisionReason(reason), slope: slope)
        }
        // C-v2: only the time of the latest recorded insulin is used; never its amount.
        let lastInsulin = contexts.values
            .filter { !$0.retracted && $0.kind == .recordedInsulin && $0.occurredAt <= now }
            .map(\.occurredAt).max()
        let inHold = lastInsulin.map { now - $0 < policy.insulinHold } ?? false
        // Untreated: no insulin recorded within `untreatedAfter` (time only, never amount).
        let untreated = lastInsulin.map { now - $0 > policy.untreatedAfter } ?? true
        let repeatLimit = untreated ? policy.noInsulinRepeat : policy.maximumQuiet
        let projectionSlope = projectionTrend()
        let onTrack = projectionSlope.map {
            $0 < 0 && glucose + $0 * policy.projectionHorizon / 60 < policy.resolutionBelow
        } ?? false

        if material && !inHold {
            return prompt(lastPromptAt != nil || !activeContexts.isEmpty ? .escalate : .notify,
                          "Material worsening overrides contextual patience")
        }
        if recovering {
            for c in pendingReminders { completedReminders.insert(reminderKey(c)) }
            return output(.quiet, "Sustained improvement; still unresolved while high, no repeat prompt", slope: slope)
        }
        if pendingReminders.contains(where: { now >= $0.reminderAt! }) {
            return prompt(.notify, "Explicit reminder due; recovery is not yet convincing")
        }
        if !pendingReminders.isEmpty {
            return output(.quiet, "Requested reminder not yet due; material worsening remains eligible", slope: slope)
        }
        if inHold {
            return output(.quiet, "Insulin recorded under the hold time ago; worsening and repeat prompts held, effect unknown", slope: slope)
        }
        if let until = projectionUntil, now >= until, glucose >= policy.high {
            return prompt(lastPromptAt != nil ? .escalate : .notify,
                          "Projected return below boundary did not happen; non-renewable projection window ended")
        }
        // One check per recorded insulin at `insulinCheckAfter`: still high and not clearly falling -> prompt.
        let inCheckWindow = lastInsulin.map { now - $0 < policy.insulinCheckAfter } ?? false
        if let insulinAt = lastInsulin, !checkedInsulin.contains(insulinAt), !inCheckWindow,
           now - insulinAt < policy.insulinCheckAfter + policy.projectionBudget, slope != nil {
            checkedInsulin.insert(insulinAt)
            let clearlyFalling = slope.map { $0 <= policy.improvementRate } ?? false
            if glucose >= policy.high && !clearlyFalling {
                return prompt(lastPromptAt != nil ? .escalate : .notify,
                              "Check after recorded insulin: still above boundary and not clearly falling")
            }
        }
        if inCheckWindow {
            return output(.quiet, "Recorded insulin; repeats wait for the post-insulin check, worsening remains eligible", slope: slope)
        }
        if untreated && !policy.noInsulinRepeatNeedsSustained && lastPromptAt != nil
            && sincePrompt >= repeatLimit && glucose >= policy.high && sufficientlyObserved {
            if onTrack {
                let until = projectionUntil ?? now + policy.projectionBudget
                projectionUntil = until
                if now < until {
                    return output(.quiet, "Untreated repeat due but trend projected below boundary within horizon; bounded, cannot renew", slope: slope)
                }
            }
            return prompt(.notify, "No insulin recorded; still above boundary; untreated repeat")
        }
        guard sustained else {
            return output(.quiet, "Watching for persistent evidence; no prompt from one reading", slope: slope)
        }
        let ceilingDue = sincePrompt >= repeatLimit
        let firstDue = lastPromptAt == nil && activeContexts.isEmpty && !lowRecovery
        if policy.automaticReassessment && (ceilingDue || firstDue) {
            let emergingFall = slope.map { $0 <= policy.improvementRate } == true
            let justRecorded = activeContexts.contains {
                $0.kind == .recordedInsulin && now - $0.occurredAt < policy.improvementDuration
            }
            if reassessmentUntil == nil && (emergingFall || justRecorded) {
                reassessmentUntil = now + policy.improvementDuration
            }
            if let deadline = reassessmentUntil, now < deadline {
                return output(.quiet, "Bounded reassessment; emerging fall or recent recorded insulin, effect unconfirmed; deadline cannot renew", slope: slope)
            }
        }
        if sincePrompt >= repeatLimit {
            if onTrack {
                let until = projectionUntil ?? now + policy.projectionBudget
                projectionUntil = until
                if now < until {
                    return output(.quiet, "Repeat due but trend projected below boundary within horizon; bounded, cannot renew", slope: slope)
                }
            }
            return prompt(.notify, "Unresolved-duration ceiling; bounded patience has expired")
        }
        if !activeContexts.isEmpty || lowRecovery {
            return output(.quiet, lowRecovery ? "Recent low-recovery trajectory; bounded contextual patience"
                          : "Recent recorded context; give it bounded time, effect remains unknown", slope: slope)
        }
        if lastPromptAt == nil {
            return prompt(.notify, "Persistent unresolved rise/high; first attention opportunity")
        }
        return output(.quiet, "Same unresolved episode; no meaningful new evidence for another interruption", slope: slope)
    }

    private func reminderKey(_ c: Context) -> String { "\(c.id):\(c.recordedAt)" }

    private func trend() -> Double? { slope(samples, minimumSpan: policy.minimumTrendSpan) }
    // C-v2: longer window for projection so one noisy reading cannot flip "on track".
    private func projectionTrend() -> Double? { slope(history, minimumSpan: policy.minimumProjectionSpan) }

    // Time-normalised least-squares slope; no device-specific trend-arrow assumptions.
    private func slope(_ samples: [Reading], minimumSpan: Double) -> Double? {
        guard samples.count >= 3, let first = samples.first, let last = samples.last,
              last.observedAt - first.observedAt >= minimumSpan else { return nil }
        let xs = samples.map { ($0.observedAt - first.observedAt) / 60 }
        let meanX = xs.reduce(0, +) / Double(xs.count)
        let meanY = samples.map(\.glucose).reduce(0, +) / Double(samples.count)
        let numerator = zip(xs, samples).reduce(0.0) { $0 + ($1.0 - meanX) * ($1.1.glucose - meanY) }
        let denominator = xs.reduce(0.0) { $0 + pow($1 - meanX, 2) }
        return denominator > 0 ? numerator / denominator : nil
    }
}
