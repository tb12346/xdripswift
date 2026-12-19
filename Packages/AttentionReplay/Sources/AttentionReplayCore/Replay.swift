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

    public static func report(_ scenarios: [Scenario], title: String) throws -> String {
        var out = "# \(title)\n\nShadow-only hypothesis comparison. No selected policy, dosing, real notifications, or clinical validation.\n\n"
        out += "A lower prompt count is not automatically better. The baseline is a fixed threshold plus one-hour snooze, **not measured Zukka behaviour**. Counts are hypothetical interruptions, not observed user benefit.\n\n"
        out += "## Candidate configurations\n\nAll glucose values are mg/dL; durations are seconds. These are provisional engineering test values, not prescribed thresholds. No fitting or winning-policy selection has been performed.\n\n"
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        for p in Policy.candidates + Policy.reassessmentCandidates {
            out += "```json\n\(String(decoding: try encoder.encode(p), as: UTF8.self))\n```\n\n"
        }
        out += "## Comparison\n\n| Scenario | Fixed baseline prompts | A prompts / repeats | B prompts / repeats | Observed minutes / gaps |\n|---|---:|---:|---:|---:|\n"
        for s in scenarios {
            let a = try run(s.data, policy: Policy.candidates[0])
            let b = try run(s.data, policy: Policy.candidates[1])
            let fixed = try run(s.data, policy: Policy.candidates[0], baseline: true)
            out += "| \(s.name) | \(fixed.prompts.count) | \(a.prompts.count) / \(a.repeats) | \(b.prompts.count) / \(b.repeats) | \(Int(a.observedMinutes)) / \(a.gapCount) |\n"
        }
        out += "\n## Timing trade-offs\n\nFirst hypothetical prompt, in minutes from first observation. Later is not necessarily worse, earlier is not necessarily useful. A dash means no prompt, **not** a proven safe outcome. Silent closure counts use each candidate's own episode model.\n\n| Scenario | Baseline first | A first | B first | Silent closures A / B |\n|---|---:|---:|---:|---:|\n"
        for s in scenarios {
            let origin = s.data.readings.map(\.observedAt).min()!
            let a = try run(s.data, policy: Policy.candidates[0])
            let b = try run(s.data, policy: Policy.candidates[1])
            let fixed = try run(s.data, policy: Policy.candidates[0], baseline: true)
            func first(_ r: ReplayResult) -> String { r.prompts.first.map { String(Int(($0.at - origin) / 60)) } ?? "—" }
            out += "| \(s.name) | \(first(fixed)) | \(first(a)) | \(first(b)) | \(a.silentResolutions) / \(b.silentResolutions) |\n"
        }
        out += "\n## Bounded reassessment revisions\n\nC/D retain A/B numeric settings but add a non-renewable confirmation budget and prevent context entries from moving the worsening reference. These are hypotheses, not selected policy.\n\n| Scenario | C prompts / repeats | D prompts / repeats | C first minute | D first minute |\n|---|---:|---:|---:|---:|\n"
        for s in scenarios {
            let c = try run(s.data, policy: Policy.reassessmentCandidates[0])
            let d = try run(s.data, policy: Policy.reassessmentCandidates[1])
            let start = s.data.readings.map(\.observedAt).min()!
            func first(_ r: ReplayResult) -> String { r.prompts.first.map { String(Int(($0.at - start) / 60)) } ?? "—" }
            out += "| \(s.name) | \(c.prompts.count) / \(c.repeats) | \(d.prompts.count) / \(d.repeats) | \(first(c)) | \(first(d)) |\n"
        }
        out += "\n## Explainable timelines\n\nMinutes are relative to each trace's first observation. All prompts, state changes and reason changes are shown; unchanged evaluations are collapsed. Missing context is always unknown.\n\n"
        for s in scenarios {
            out += "### \(s.name)\n\nExpected product behaviour: \(s.expectation)\n\n"
            let start = s.data.readings.map(\.observedAt).min()!
            for p in Policy.candidates + Policy.reassessmentCandidates {
                let result = try run(s.data, policy: p)
                out += "#### \(p.name)\n\n| Minute | Glucose | Episode / state | Would decide | Why |\n|---:|---:|---|---|---|\n"
                var previous: Evaluation?
                for row in result.rows {
                    defer { previous = row }
                    if let previous, !row.decision.isPrompt, row.decision == previous.decision,
                       row.state == previous.state, row.reason == previous.reason { continue }
                    let value = row.glucose.map { String(format: "%.0f", $0) } ?? "unknown"
                    out += "| \(Int((row.at - start) / 60)) | \(value) | \(row.episode.map(String.init) ?? "none") / \(row.state?.rawValue ?? "none") | \(row.decision.rawValue) | \(row.reason) |\n"
                }
                out += "\n"
            }
        }
        out += "## Limits and next evidence\n\nSynthetic expectations test mechanics, not safety or clinical usefulness. Historical replay cannot know what an unrecorded action was, whether a prompt was welcome, or how behaviour would change after a different prompt.\n\nBefore fitting: freeze a chronological development/validation/holdout split; use development only for changes, validation for comparison, and leave holdout unopened until candidate choice. Report exposure and gaps, not a misleading daily rate extrapolated from short traces. No independent reference-episode missed/late metrics or historical holdout analysis has been implemented yet.\n"
        return out
    }
}
