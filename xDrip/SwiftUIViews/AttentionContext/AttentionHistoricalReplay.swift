//
//  AttentionHistoricalReplay.swift
//  xdrip
//
//  Local DEBUG-only historical replay import. No file, sample, or result has
//  an upload, persistence, or live-engine path.
//

import Foundation

enum AttentionHistoricalReplayImportContract {
    static let version = "v1-draft"
    static let privateInputDirectory = "PrivateHealthData"
    static let requiredHeaders = ["timestamp", "glucose_mgdl", "recorded_context"]
    static let allowedRecordedContextValues = ["ate", "fast_insulin", "active_exercise"]

    struct HeaderPreview: Equatable {
        let missingRequiredHeaders: [String]
        let unsupportedHeaders: [String]
        let duplicateHeaders: [String]

        var isCompatible: Bool {
            missingRequiredHeaders.isEmpty && unsupportedHeaders.isEmpty && duplicateHeaders.isEmpty
        }
    }

    static func preview(headers: [String]) -> HeaderPreview {
        let normalized = headers.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        return .init(
            missingRequiredHeaders: requiredHeaders.filter { !normalized.contains($0) },
            unsupportedHeaders: normalized.filter { !requiredHeaders.contains($0) },
            duplicateHeaders: requiredHeaders.filter { header in normalized.filter { $0 == header }.count > 1 }
        )
    }
}

/// Raw text and file URLs exist only for the parsing call. Samples remain in
/// the open DEBUG session solely for a manually initiated replay; they are not
/// displayed, persisted, uploaded, or connected to the live engine.
enum AttentionHistoricalReplayInMemoryPreview {
    struct ContextRepresentation: Identifiable, Equatable {
        let rawValue: String
        let rowCount: Int
        var id: String { rawValue }
    }

    struct Summary: Equatable {
        let rowCount: Int
        let rowsWithRecordedContext: Int
        let rowsWithUnknownContext: Int
        let contextRepresentation: [ContextRepresentation]
        /// File-order and interval-shape checks only. They are not timing
        /// rules and are never used as episode or treatment evidence.
        let inputWasChronological: Bool
        let distinctPositiveSamplingIntervals: Int
    }

    struct CandidateDecisionCount: Identifiable, Equatable {
        let decision: AttentionEpisodeDecision
        let count: Int
        var id: AttentionEpisodeDecision { decision }
    }

    struct CandidateReplaySummary: Equatable {
        let sourceRowCount: Int
        let episodeResultCount: Int
        let decisionCounts: [CandidateDecisionCount]
        let finalState: AttentionEpisodeState?
        let policySignature: String
    }

    struct Session: Equatable {
        fileprivate struct ReplaySample: Equatable {
            let timestamp: Date
            let glucoseMgDl: Double
        }

        let summary: Summary
        fileprivate let samples: [ReplaySample]

        /// Chronological ordering is the only use of timestamps: the candidate
        /// has no elapsed-time policy and does not interpret sample spacing.
        func replay(using policy: AttentionEngineCandidatePolicy, policySignature: String) -> CandidateReplaySummary? {
            let trace = AttentionEngineSyntheticTrace(
                id: "historical-session",
                title: "In-memory historical replay",
                summary: "Local DEBUG session only.",
                samples: samples.sorted { $0.timestamp < $1.timestamp }.enumerated().map { index, sample in
                    .init(minuteOffset: index, glucoseMgDl: sample.glucoseMgDl, context: .none, evidence: .init())
                }
            )
            guard case .results(let results) = policy.replay(trace) else { return nil }
            let counts = Dictionary(grouping: results, by: \.decision)
            return .init(
                sourceRowCount: summary.rowCount,
                episodeResultCount: results.count,
                decisionCounts: AttentionEpisodeDecision.allCases.map { .init(decision: $0, count: counts[$0]?.count ?? 0) },
                finalState: results.last?.state,
                policySignature: policySignature
            )
        }
    }

    enum Result: Equatable {
        case ready(Session)
        case invalidContract
        case unreadableFile
        case invalidRows
        case duplicateTimestamps
    }

    static func preview(csv: String) -> Result {
        let lines = csv.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)
        guard let headerLine = lines.first else { return .invalidContract }
        let headers = headerLine.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
        guard AttentionHistoricalReplayImportContract.preview(headers: headers).isCompatible else { return .invalidContract }

        let normalizedHeaders = headers.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        guard let timestampIndex = normalizedHeaders.firstIndex(of: "timestamp"),
              let glucoseIndex = normalizedHeaders.firstIndex(of: "glucose_mgdl"),
              let contextIndex = normalizedHeaders.firstIndex(of: "recorded_context") else { return .invalidContract }

        var contextCounts: [String: Int] = [:]
        var rowCount = 0
        var rowsWithRecordedContext = 0
        var rowsWithUnknownContext = 0
        var replaySamples: [Session.ReplaySample] = []
        let iso8601 = ISO8601DateFormatter()
        for line in lines.dropFirst() where !line.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let fields = line.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
            guard fields.count == AttentionHistoricalReplayImportContract.requiredHeaders.count,
                  let timestamp = iso8601.date(from: fields[timestampIndex].trimmingCharacters(in: .whitespacesAndNewlines)),
                  let glucose = Double(fields[glucoseIndex].trimmingCharacters(in: .whitespacesAndNewlines)),
                  glucose.isFinite, glucose > 0 else { return .invalidRows }
            let rawContext = fields[contextIndex].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let contexts = rawContext.isEmpty ? [] : rawContext.split(separator: "|").map(String.init)
            guard contexts.allSatisfy(AttentionHistoricalReplayImportContract.allowedRecordedContextValues.contains) else { return .invalidRows }
            rowCount += 1
            replaySamples.append(.init(timestamp: timestamp, glucoseMgDl: glucose))
            if contexts.isEmpty {
                rowsWithUnknownContext += 1
            } else {
                rowsWithRecordedContext += 1
                for context in Set(contexts) { contextCounts[context, default: 0] += 1 }
            }
        }
        guard rowCount > 0 else { return .invalidRows }
        let uniqueTimestampCount = Set(replaySamples.map(\.timestamp)).count
        guard uniqueTimestampCount == replaySamples.count else { return .duplicateTimestamps }
        let inputWasChronological = zip(replaySamples, replaySamples.dropFirst()).allSatisfy { $0.timestamp < $1.timestamp }
        let sortedSamples = replaySamples.sorted { $0.timestamp < $1.timestamp }
        let intervals = zip(sortedSamples, sortedSamples.dropFirst()).map { earlier, later in
            Int(later.timestamp.timeIntervalSince(earlier.timestamp))
        }
        return .ready(.init(
            summary: .init(
                rowCount: rowCount,
                rowsWithRecordedContext: rowsWithRecordedContext,
                rowsWithUnknownContext: rowsWithUnknownContext,
                contextRepresentation: contextCounts.map { .init(rawValue: $0.key, rowCount: $0.value) }.sorted { $0.rawValue < $1.rawValue },
                inputWasChronological: inputWasChronological,
                distinctPositiveSamplingIntervals: Set(intervals.filter { $0 > 0 }).count
            ),
            samples: replaySamples
        ))
    }
}
