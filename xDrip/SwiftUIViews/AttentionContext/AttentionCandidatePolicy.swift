//
//  AttentionCandidatePolicy.swift
//  xdrip
//
//  DEBUG-only candidate-policy laboratory. Parameters are deliberately blank
//  by default and only exercise authored synthetic or user-initiated local
//  replay. This file is not a live evidence policy.
//

import Foundation

struct AttentionEngineCandidatePolicy {
    struct Comparison {
        struct Row: Identifiable {
            let id: String
            let label: String
            let expected: AttentionEpisodeResult?
            let actual: AttentionEpisodeResult?
            var matches: Bool { expected?.state == actual?.state && expected?.decision == actual?.decision }
            var explanation: String {
                let expectedText = expected.map { "\($0.state.rawValue) · \($0.decision.rawValue)" } ?? "No episode"
                let actualText = actual.map { "\($0.state.rawValue) · \($0.decision.rawValue)" } ?? "No episode"
                return "Expected: \(expectedText). Policy: \(actualText)."
            }
        }
        let rows: [Row]
        var matchCount: Int { rows.filter(\.matches).count }
        var mismatchCount: Int { rows.count - matchCount }
    }

    struct CatalogueReview {
        struct TraceReview: Identifiable {
            let traceID: String
            let title: String
            let comparison: Comparison
            var id: String { traceID }
        }
        let traces: [TraceReview]
        var matchCount: Int { traces.reduce(0) { $0 + $1.comparison.matchCount } }
        var mismatchCount: Int { traces.reduce(0) { $0 + $1.comparison.mismatchCount } }
    }

    struct Parameters {
        var candidateGlucoseFloor: Double?
        var attentionGlucoseFloor: Double?
        var riseFromPriorSample: Double?
        var recoveryDropFromPriorSample: Double?
        var resolutionGlucoseCeiling: Double?
        var persistentSampleCount: Int?
        var escalationRiseFromPriorSample: Double?

        var missingFields: [String] {
            var fields: [String] = []
            if candidateGlucoseFloor == nil { fields.append("candidate glucose floor") }
            if attentionGlucoseFloor == nil { fields.append("attention glucose floor") }
            if riseFromPriorSample == nil { fields.append("rise from prior sample") }
            if recoveryDropFromPriorSample == nil { fields.append("recovery drop from prior sample") }
            if resolutionGlucoseCeiling == nil { fields.append("resolution glucose ceiling") }
            if (persistentSampleCount ?? 0) < 2 { fields.append("persistent sample count (at least 2)") }
            if escalationRiseFromPriorSample == nil { fields.append("escalation rise from prior sample") }
            return fields
        }
        var isComplete: Bool { missingFields.isEmpty && (persistentSampleCount ?? 0) >= 2 }
    }

    enum Preview {
        case incomplete(missingFields: [String])
        case results([AttentionEpisodeResult])
    }

    let parameters: Parameters

    func replay(_ trace: AttentionEngineSyntheticTrace) -> Preview {
        guard parameters.isComplete,
              let candidateFloor = parameters.candidateGlucoseFloor,
              let attentionFloor = parameters.attentionGlucoseFloor,
              let rise = parameters.riseFromPriorSample,
              let recoveryDrop = parameters.recoveryDropFromPriorSample,
              let resolutionCeiling = parameters.resolutionGlucoseCeiling,
              let persistentSampleCount = parameters.persistentSampleCount,
              let escalationRise = parameters.escalationRiseFromPriorSample else {
            return .incomplete(missingFields: parameters.missingFields)
        }

        let samples = trace.samples.sorted { $0.minuteOffset < $1.minuteOffset }
        var reducer = AttentionEpisodeReducer()
        var episodeOpen = false
        var priorAttention = false
        var consecutiveRecoverySamples = 0
        var previous: AttentionEngineSyntheticTrace.Sample?
        var results: [AttentionEpisodeResult] = []
        for sample in samples {
            let delta = previous.map { sample.glucoseMgDl - $0.glucoseMgDl }
            let candidateStarts = sample.glucoseMgDl >= candidateFloor && (delta ?? 0) >= rise
            episodeOpen = episodeOpen || candidateStarts
            if let delta, episodeOpen, delta <= -recoveryDrop { consecutiveRecoverySamples += 1 } else { consecutiveRecoverySamples = 0 }
            let recoveryIsPersistent = episodeOpen && consecutiveRecoverySamples >= persistentSampleCount
            let resolutionIsPersistent = recoveryIsPersistent && sample.glucoseMgDl <= resolutionCeiling
            let attentionWouldHelp = episodeOpen && !recoveryIsPersistent && sample.glucoseMgDl >= attentionFloor
            let materialDeterioration = episodeOpen && priorAttention && (delta ?? 0) >= escalationRise
            let contextText = sample.context == .none ? "No added synthetic context." : "Synthetic recorded context: \(sample.context.rawValue)."
            let evaluation = AttentionEpisodeEvaluation(
                occurredAt: Date(timeIntervalSinceReferenceDate: Double(sample.minuteOffset * 60)),
                label: "T+\(sample.minuteOffset)m · \(sample.glucoseMgDl.formatted()) mg/dL",
                candidateExists: episodeOpen,
                recoveryIsPersistent: recoveryIsPersistent,
                resolutionIsPersistent: resolutionIsPersistent,
                attentionWouldHelp: attentionWouldHelp,
                materialDeterioration: materialDeterioration,
                priorAttention: priorAttention,
                rationale: "Provisional synthetic-policy replay only. \(contextText) Context does not prove that food, insulin or exercise explains the trajectory."
            )
            if let result = reducer.evaluate(evaluation) {
                results.append(result)
                priorAttention = priorAttention || result.decision == .notify || result.decision == .escalate
                if result.state == .resolved { episodeOpen = false }
            }
            previous = sample
        }
        return .results(results)
    }

    func compare(_ trace: AttentionEngineSyntheticTrace) -> Comparison? {
        guard case .results(let actual) = replay(trace) else { return nil }
        let expected = trace.scenario().replay()
        let expectedByLabel = Dictionary(uniqueKeysWithValues: expected.map { ($0.label, $0) })
        let actualByLabel = Dictionary(uniqueKeysWithValues: actual.map { ($0.label, $0) })
        let labels = (expected.map(\.label) + actual.map(\.label)).reduce(into: [String]()) { labels, label in
            if !labels.contains(label) { labels.append(label) }
        }
        return Comparison(rows: labels.map { label in
            .init(id: label, label: label, expected: expectedByLabel[label], actual: actualByLabel[label])
        })
    }

    func reviewCatalogue(_ traces: [AttentionEngineSyntheticTrace]) -> CatalogueReview? {
        let reviews = traces.compactMap { trace -> CatalogueReview.TraceReview? in
            guard let comparison = compare(trace) else { return nil }
            return .init(traceID: trace.id, title: trace.title, comparison: comparison)
        }
        guard reviews.count == traces.count else { return nil }
        return .init(traces: reviews)
    }
}

/// Temporary DEBUG bookkeeping for synthetic catalogue mismatches. It stores
/// no health data and cannot select or activate a policy.
enum AttentionCandidateMismatchDisposition: String, CaseIterable, Identifiable {
    case unreviewed = "Not yet classified"
    case opensTooEarly = "Candidate opens too early"
    case interruptsTooEarly = "Candidate interrupts too early"
    case waitsTooLong = "Candidate waits too long"
    case recoveryMismatch = "Recovery or resolution mismatch"
    case contextBoundaryMismatch = "Context boundary needs research"
    case authoredExpectationNeedsReview = "Authored expectation needs review"
    var id: String { rawValue }
}

struct AttentionCandidateMismatchLedger {
    private var policySignature = ""
    private var dispositions: [String: AttentionCandidateMismatchDisposition] = [:]

    mutating func record(_ disposition: AttentionCandidateMismatchDisposition, for traceID: String, policySignature: String) {
        if self.policySignature != policySignature {
            self.policySignature = policySignature
            dispositions.removeAll()
        }
        dispositions[traceID] = disposition
    }

    func disposition(for traceID: String, policySignature: String) -> AttentionCandidateMismatchDisposition {
        guard self.policySignature == policySignature else { return .unreviewed }
        return dispositions[traceID] ?? .unreviewed
    }

    func unreviewedTraceIDs(in traceIDs: [String], policySignature: String) -> [String] {
        traceIDs.filter { disposition(for: $0, policySignature: policySignature) == .unreviewed }
    }
}
