import Foundation

public struct ReplayResult {
    public var rows: [Evaluation]
    public var duplicateReadings: Int
    public var observedMinutes: Double
    public var gapCount: Int
    public var prompts: [Evaluation] { rows.filter { $0.decision.isPrompt } }
    public var repeats: Int {
        let groups = Dictionary(grouping: prompts, by: \.episode)
        return groups.values.reduce(0) { $0 + max(0, $1.count - 1) }
    }
    public var silentResolutions: Int {
        let prompted = Set(prompts.compactMap(\.episode))
        return Set(rows.filter { $0.decision == .resolve }.compactMap(\.episode)).subtracting(prompted).count
    }
}

public enum Replay {
    public static func run(_ data: Dataset, policy: Policy, baseline: Bool = false) throws -> ReplayResult {
        guard data.schemaVersion == 1, !data.readings.isEmpty else { throw ReplayError.invalidDataset }
        var engine = try Engine(policy: policy)
        var seen: [Double: Reading] = [:]
        var duplicates = 0
        for r in data.readings {
            guard r.observedAt.isFinite, r.receivedAt.isFinite, r.receivedAt >= r.observedAt,
                  r.glucose.isFinite, r.glucose > 0 else { throw ReplayError.invalidDataset }
            if let prior = seen[r.observedAt] {
                guard prior.glucose == r.glucose else { throw ReplayError.conflictingReading }
                duplicates += 1
                if r.receivedAt < prior.receivedAt { seen[r.observedAt] = r }
            } else { seen[r.observedAt] = r }
        }
        var revisions: [String: Context] = [:]
        for c in data.contexts {
            guard !c.id.isEmpty, c.occurredAt.isFinite, c.recordedAt.isFinite,
                  c.recordedAt >= c.occurredAt,
                  c.endedAt.map({ $0.isFinite && $0 >= c.occurredAt && $0 <= c.recordedAt }) ?? true,
                  c.reminderAt.map({ $0.isFinite && $0 >= c.recordedAt }) ?? true,
                  c.kind != .reminder || c.reminderAt != nil else { throw ReplayError.invalidDataset }
            let key = "\(c.id):\(c.recordedAt)"
            if let prior = revisions[key], prior != c { throw ReplayError.conflictingContext }
            revisions[key] = c
        }
        // Stable tie order: context first, then reading, then timer. No future context leakage.
        let readings = seen.values.sorted { $0.observedAt < $1.observedAt }
        var events = readings.map(Event.reading) + revisions.values.map(Event.context)
        let end = readings.map(\.receivedAt).max()!
        for c in revisions.values where c.reminderAt != nil && c.reminderAt! <= end {
            events.append(.tick(c.reminderAt!))
        }
        func priority(_ e: Event) -> Int {
            switch e { case .context: return 0; case .reading: return 1; case .tick: return 2 }
        }
        func tieKey(_ e: Event) -> String {
            if case .context(let c) = e { return c.id }
            if case .reading(let r) = e { return String(r.observedAt) }
            return ""
        }
        events = events.filter { $0.at <= end }.sorted {
            if $0.at != $1.at { return $0.at < $1.at }
            if priority($0) != priority($1) { return priority($0) < priority($1) }
            return tieKey($0) < tieKey($1)
        }
        var rows: [Evaluation] = []
        var lastBaselinePrompt: Double?
        for e in events {
            let candidate = engine.process(e)
            if baseline {
                // This is a deliberately simple comparator, NOT an emulation of Zukka.
                guard case .reading(let r) = e else { continue }
                let fresh = r.receivedAt - r.observedAt <= policy.maxGap
                let due = lastBaselinePrompt.map { r.receivedAt - $0 >= policy.baselineSnooze } ?? true
                let prompt = fresh && r.glucose >= policy.high && due
                if prompt { lastBaselinePrompt = r.receivedAt }
                rows.append(Evaluation(at: r.receivedAt, episode: candidate.episode, state: candidate.state,
                                       decision: prompt ? .notify : .quiet,
                                       reason: prompt ? "Fixed threshold crossed and fixed snooze expired" : "Below fixed threshold, stale, or inside fixed snooze",
                                       glucose: r.glucose, slopePerMinute: nil, context: []))
            } else { rows.append(candidate) }
        }
        let intervals = zip(readings, readings.dropFirst()).map { $1.observedAt - $0.observedAt }
        return ReplayResult(rows: rows, duplicateReadings: duplicates,
                            observedMinutes: intervals.filter { $0 <= policy.maxGap }.reduce(0, +) / 60,
                            gapCount: intervals.filter { $0 > policy.maxGap }.count)
    }
}
