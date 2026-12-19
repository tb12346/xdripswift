//
//  AttentionEpisodeReducerTests.swift
//  xdripTests
//
//  Synthetic replay-contract tests. They contain no personal health data and
//  deliberately do not encode clinical glucose thresholds or dose advice.
//

import XCTest
@testable import xdrip

final class AttentionEpisodeReducerTests: XCTestCase {
    func testStoreMigratesV1EventsIntoVersionedPayload() {
        let suiteName = "AttentionContextStoreTests.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            return XCTFail("Could not create isolated test defaults")
        }
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let legacyKey = "legacy"
        let currentKey = "current"
        let recordedAt = Date(timeIntervalSinceReferenceDate: 100)
        let legacyEvent = AttentionContextEvent(
            id: UUID(),
            kind: .ate,
            occurredAt: recordedAt,
            recordedAt: recordedAt,
            updatedAt: nil,
            mealSize: .medium,
            note: "Synthetic test event",
            undoneAt: nil,
            exerciseType: nil,
            endedAt: nil
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        defaults.set(try? encoder.encode([legacyEvent]), forKey: legacyKey)

        let store = AttentionContextStore(userDefaults: defaults, storageKey: currentKey, legacyStorageKey: legacyKey)
        let read = store.loadEvents()

        XCTAssertEqual(read.storageState, .available)
        XCTAssertEqual(read.events.count, 1)
        XCTAssertEqual(read.events.first?.id, legacyEvent.id)
        XCTAssertEqual(read.events.first?.updatedAt, recordedAt)
        XCTAssertNotNil(defaults.data(forKey: currentKey))
        XCTAssertNil(defaults.data(forKey: legacyKey))
    }

    func testStoreMakesCorruptVersionedDataUnavailable() {
        let suiteName = "AttentionContextStoreTests.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            return XCTFail("Could not create isolated test defaults")
        }
        defer { defaults.removePersistentDomain(forName: suiteName) }

        defaults.set(Data([0x00, 0x01]), forKey: "current")
        let store = AttentionContextStore(userDefaults: defaults, storageKey: "current", legacyStorageKey: "legacy")

        XCTAssertEqual(store.loadEvents().storageState, .unavailable(.unreadableData))
    }

    func testContextServiceDoesNotTreatUnavailableStorageAsEmptyContext() {
        let service = AttentionContextService(repository: UnavailableAttentionContextRepository())

        XCTAssertNil(service.recordAte(now: Date(timeIntervalSinceReferenceDate: 0)))
        XCTAssertEqual(service.storageState, .unavailable(.unreadableData))
        XCTAssertTrue(service.activeEvents(since: .distantPast).isEmpty)
        XCTAssertEqual(service.storageState, .unavailable(.unreadableData))
    }

    func testContextServiceCanUseAnInMemoryRepository() {
        let repository = InMemoryAttentionContextRepository()
        let service = AttentionContextService(repository: repository)
        let mealTime = Date(timeIntervalSinceReferenceDate: 60)

        guard let event = service.recordAte(now: mealTime) else {
            return XCTFail("An available repository should record context")
        }

        XCTAssertEqual(repository.events.count, 1)
        XCTAssertEqual(repository.events.first?.id, event.id)
        XCTAssertEqual(repository.events.first?.occurredAt, mealTime)

        service.undo(id: event.id, now: mealTime.addingTimeInterval(60))
        XCTAssertEqual(repository.events.first?.undoneAt, mealTime.addingTimeInterval(60))
    }

    func testWatchedDevelopingRiseRemainsQuietAndActive() {
        assertReplay(
            named: "watched-rise",
            states: [.active, .active],
            decisions: [.quiet, .quiet]
        )
    }

    func testRecordedInsulinIsContextNotResolution() {
        assertReplay(
            named: "recorded-insulin",
            states: [.active, .active, .active],
            decisions: [.quiet, .quiet, .notify]
        )
    }

    func testPersistentRecoveryMovesThroughResolvingThenCloses() {
        assertReplay(
            named: "recovery",
            states: [.active, .resolving, .resolved],
            decisions: [.quiet, .quiet, .resolve]
        )
    }

    func testMaterialDeteriorationAfterPriorAttentionEscalates() {
        assertReplay(
            named: "exercise-worsening",
            states: [.active, .active, .active],
            decisions: [.quiet, .notify, .escalate]
        )
    }

    func testMissingContextDoesNotCreateConfidenceOrADecision() {
        assertReplay(
            named: "missing-context",
            states: [.active, .active],
            decisions: [.quiet, .quiet]
        )
    }

    func testConflictingContextDoesNotCreateConfidenceOrADecision() {
        assertReplay(
            named: "conflicting-context",
            states: [.active, .active],
            decisions: [.quiet, .quiet]
        )
    }

    func testHistoricalReplayHeaderContractAllowsOnlyThePrivacyMinimisedSchema() {
        let compatible = AttentionHistoricalReplayImportContract.preview(
            headers: [" timestamp ", "GLUCOSE_MGDL", "recorded_context"]
        )
        XCTAssertTrue(compatible.isCompatible)
        XCTAssertEqual(compatible.missingRequiredHeaders, [])
        XCTAssertEqual(compatible.unsupportedHeaders, [])

        let incompatible = AttentionHistoricalReplayImportContract.preview(
            headers: ["timestamp", "glucose_mgdl", "recorded_context", "insulin_units", "note"]
        )
        XCTAssertFalse(incompatible.isCompatible)
        XCTAssertEqual(incompatible.missingRequiredHeaders, [])
        XCTAssertEqual(incompatible.unsupportedHeaders, ["insulin_units", "note"])
    }

    func testNightscoutConnectionRequiresRootHTTPSURLWithoutEmbeddedCredentials() {
        XCTAssertEqual(
            AttentionNightscoutConnectionStore.normalizedBaseURL(from: " https://tombevan.nightscoutpro.com/ "),
            URL(string: "https://tombevan.nightscoutpro.com")
        )
        XCTAssertNil(AttentionNightscoutConnectionStore.normalizedBaseURL(from: "http://tombevan.nightscoutpro.com"))
        XCTAssertNil(AttentionNightscoutConnectionStore.normalizedBaseURL(from: "https://token@tombevan.nightscoutpro.com"))
        XCTAssertNil(AttentionNightscoutConnectionStore.normalizedBaseURL(from: "https://tombevan.nightscoutpro.com/api/v1"))
        XCTAssertNil(AttentionNightscoutConnectionStore.normalizedBaseURL(from: "https://tombevan.nightscoutpro.com/?token=secret"))
    }

    func testNightscoutAuthenticationEndpointDoesNotContainAHealthDataRouteOrQuery() {
        let endpoint = AttentionNightscoutReadOnlyConnectionTest.authorizationURL(
            baseURL: URL(string: "https://example.nightscout.test")!,
            readableToken: "synthetic-readable-token"
        )

        XCTAssertEqual(endpoint?.host, "example.nightscout.test")
        XCTAssertEqual(endpoint?.query, nil)
        XCTAssertTrue(endpoint?.path.hasPrefix("/api/v2/authorization/request/") ?? false)
        XCTAssertFalse(endpoint?.path.contains("entries") ?? true)
        XCTAssertFalse(endpoint?.path.contains("treatments") ?? true)
    }

    func testHistoricalReplayPreviewRetainsAggregateSummaryUntilExplicitCandidateReplay() {
        let preview = AttentionHistoricalReplayInMemoryPreview.preview(csv: """
        timestamp,glucose_mgdl,recorded_context
        2026-01-01T12:00:00Z,101.25,ate|fast_insulin
        2026-01-01T12:05:00Z,140,
        2026-01-01T12:10:00Z,160,ate
        """)

        guard case .ready(let session) = preview else {
            return XCTFail("Expected a valid in-memory preview")
        }
        XCTAssertEqual(
            session.summary,
            .init(
                rowCount: 3,
                rowsWithRecordedContext: 2,
                rowsWithUnknownContext: 1,
                contextRepresentation: [
                    .init(rawValue: "ate", rowCount: 2),
                    .init(rawValue: "fast_insulin", rowCount: 1)
                ],
                inputWasChronological: true,
                distinctPositiveSamplingIntervals: 1
            )
        )
    }

    func testHistoricalReplayPreviewReportsOrderAndRejectsDuplicateTimestamps() {
        let reordered = AttentionHistoricalReplayInMemoryPreview.preview(csv: """
        timestamp,glucose_mgdl,recorded_context
        2026-01-01T12:10:00Z,150,
        2026-01-01T12:00:00Z,100,
        2026-01-01T12:05:00Z,125,
        """)
        guard case .ready(let session) = reordered else {
            return XCTFail("Expected a valid local preview")
        }
        XCTAssertFalse(session.summary.inputWasChronological)
        XCTAssertEqual(session.summary.distinctPositiveSamplingIntervals, 1)

        XCTAssertEqual(
            AttentionHistoricalReplayInMemoryPreview.preview(csv: "timestamp,glucose_mgdl,recorded_context\n2026-01-01T12:00:00Z,100,\n2026-01-01T12:00:00Z,105,"),
            .duplicateTimestamps
        )
    }

    func testHistoricalReplayPreviewRejectsExtraFieldsAndInvalidContext() {
        XCTAssertEqual(
            AttentionHistoricalReplayInMemoryPreview.preview(csv: "timestamp,glucose_mgdl,recorded_context,note\n2026-01-01T12:00:00Z,100,,private"),
            .invalidContract
        )
        XCTAssertEqual(
            AttentionHistoricalReplayInMemoryPreview.preview(csv: "timestamp,glucose_mgdl,recorded_context\n2026-01-01T12:00:00Z,100,unknown"),
            .invalidRows
        )
    }

    func testHistoricalReplayCandidateRunReturnsOnlyAggregateShadowCounts() {
        let preview = AttentionHistoricalReplayInMemoryPreview.preview(csv: """
        timestamp,glucose_mgdl,recorded_context
        2026-01-01T12:00:00Z,100,
        2026-01-01T12:05:00Z,120,ate
        2026-01-01T12:10:00Z,140,
        2026-01-01T12:15:00Z,160,
        2026-01-01T12:20:00Z,140,
        2026-01-01T12:25:00Z,120,
        """)
        guard case .ready(let session) = preview else {
            return XCTFail("Expected a valid in-memory preview")
        }
        let policy = AttentionEngineCandidatePolicy(parameters: .init(
            candidateGlucoseFloor: 110,
            attentionGlucoseFloor: 135,
            riseFromPriorSample: 10,
            recoveryDropFromPriorSample: 10,
            resolutionGlucoseCeiling: 120,
            persistentSampleCount: 2,
            escalationRiseFromPriorSample: 10
        ))

        let summary = session.replay(using: policy, policySignature: "synthetic-test")

        XCTAssertEqual(summary?.sourceRowCount, 6)
        XCTAssertEqual(summary?.episodeResultCount, 5)
        XCTAssertEqual(summary?.finalState, .resolved)
        XCTAssertEqual(
            summary?.decisionCounts,
            [
                .init(decision: .quiet, count: 1),
                .init(decision: .notify, count: 2),
                .init(decision: .escalate, count: 1),
                .init(decision: .resolve, count: 1)
            ]
        )
    }

    func testNoCandidateProducesNoEpisode() {
        let evaluation = AttentionEpisodeEvaluation(
            occurredAt: Date(timeIntervalSinceReferenceDate: 0),
            label: "No candidate",
            candidateExists: false,
            recoveryIsPersistent: false,
            resolutionIsPersistent: false,
            attentionWouldHelp: false,
            materialDeterioration: false,
            priorAttention: false,
            rationale: "Synthetic contract input."
        )

        var reducer = AttentionEpisodeReducer()
        XCTAssertNil(reducer.evaluate(evaluation))
    }

    func testBuiltInLivePolicyIsInertUntilAReplaySelectedPolicyExists() {
        let observation = AttentionEngineObservation(
            capturedAt: Date(timeIntervalSinceReferenceDate: 0),
            glucoseSamples: [
                .init(occurredAt: Date(timeIntervalSinceReferenceDate: 0), glucoseMgDl: 190)
            ],
            recordedContext: [.ate]
        )

        let assessment = AttentionEngineNoPolicy().assess(observation)
        if case .policyNotConfigured = assessment {
            // Expected: a raw value and a recorded context must not invent policy evidence.
        } else {
            XCTFail("An unconfigured policy must not create episode evidence")
        }
    }

    func testShadowHistoryStoresOnlyPrivacyMinimisedUnconfiguredSummary() {
        let suiteName = "AttentionEngineShadowHistoryTests.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            return XCTFail("Could not create isolated test defaults")
        }
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let storageKey = "history"
        let store = AttentionEngineShadowHistoryStore(userDefaults: defaults, storageKey: storageKey)
        let observedAt = Date(timeIntervalSinceReferenceDate: 120)
        let observation = AttentionEngineObservation(
            capturedAt: observedAt,
            glucoseSamples: [
                .init(occurredAt: observedAt, glucoseMgDl: 321.75)
            ],
            recordedContext: [.ate, .activeExercise]
        )

        XCTAssertEqual(
            store.capture(observation: observation, assessment: AttentionEngineNoPolicy().assess(observation)),
            .available
        )

        let read = store.load()
        XCTAssertEqual(read.storageState, .available)
        XCTAssertEqual(read.entries.count, 1)
        XCTAssertEqual(read.entries.first?.observedAt, observedAt)
        XCTAssertEqual(read.entries.first?.glucoseSampleCount, 1)
        XCTAssertEqual(read.entries.first?.recordedContext, ["activeExercise", "ate"])
        XCTAssertEqual(read.entries.first?.policyStatus, .notConfigured)
        XCTAssertEqual(read.entries.first?.rationale, AttentionEvidenceAssessment.policyNotConfigured.explanation)

        let serialized = String(data: try! XCTUnwrap(defaults.data(forKey: storageKey)), encoding: .utf8)
        XCTAssertFalse(serialized?.contains("321.75") == true)
    }

    func testShadowHistoryTreatsCorruptLocalDataAsUnavailable() {
        let suiteName = "AttentionEngineShadowHistoryTests.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            return XCTFail("Could not create isolated test defaults")
        }
        defer { defaults.removePersistentDomain(forName: suiteName) }

        defaults.set(Data([0x00, 0x01]), forKey: "history")
        let store = AttentionEngineShadowHistoryStore(userDefaults: defaults, storageKey: "history")

        XCTAssertEqual(store.load().storageState, .unavailable)
        XCTAssertEqual(
            store.capture(
                observation: .init(capturedAt: .now, glucoseSamples: [], recordedContext: []),
                assessment: .policyNotConfigured
            ),
            .unavailable
        )
    }

    func testShadowReviewReportsOnlyCapturedContextRepresentation() {
        let capturedAt = Date(timeIntervalSinceReferenceDate: 120)
        let history = AttentionEngineShadowHistoryRead(
            entries: [
                .init(id: UUID(), observedAt: capturedAt, glucoseSampleCount: 2, recordedContext: ["ate", "fastInsulin"], policyStatus: .notConfigured, rationale: "Synthetic."),
                .init(id: UUID(), observedAt: capturedAt.addingTimeInterval(60), glucoseSampleCount: 1, recordedContext: [], policyStatus: .notConfigured, rationale: "Synthetic."),
                .init(id: UUID(), observedAt: capturedAt.addingTimeInterval(120), glucoseSampleCount: 3, recordedContext: ["ate"], policyStatus: .notConfigured, rationale: "Synthetic.")
            ],
            storageState: .available
        )

        let review = AttentionEngineShadowReview.make(from: history)

        XCTAssertEqual(review.captureCount, 3)
        XCTAssertEqual(review.capturesWithRecordedContext, 2)
        XCTAssertEqual(review.capturesWithoutRecordedContext, 1)
        XCTAssertEqual(
            review.contextRepresentation,
            [
                .init(rawValue: "ate", captureCount: 2),
                .init(rawValue: "fastInsulin", captureCount: 1)
            ]
        )
        XCTAssertTrue(review.policySelectionIsBlocked)
    }

    func testCompleteCandidatePolicyReplaysOnlySyntheticTrace() {
        let trace = AttentionEngineSyntheticTrace(
            id: "policy-test",
            title: "Synthetic policy test",
            summary: "Invented unit-test values only.",
            samples: [
                syntheticSample(0, 100),
                syntheticSample(5, 120, candidate: true),
                syntheticSample(10, 140, candidate: true, attention: true),
                syntheticSample(15, 160, candidate: true, attention: true, deterioration: true, priorAttention: true),
                syntheticSample(20, 140, candidate: true, attention: true),
                syntheticSample(25, 120, candidate: true, resolution: true)
            ]
        )
        let policy = AttentionEngineCandidatePolicy(parameters: .init(
            candidateGlucoseFloor: 110,
            attentionGlucoseFloor: 135,
            riseFromPriorSample: 10,
            recoveryDropFromPriorSample: 10,
            resolutionGlucoseCeiling: 120,
            persistentSampleCount: 2,
            escalationRiseFromPriorSample: 10
        ))

        guard case .results(let results) = policy.replay(trace) else {
            return XCTFail("A complete synthetic policy should produce only a replay preview")
        }
        XCTAssertEqual(results.map(\.decision), [.quiet, .notify, .escalate, .notify, .resolve])
        XCTAssertEqual(results.last?.state, .resolved)
        XCTAssertEqual(policy.compare(trace)?.mismatchCount, 0)
    }

    func testCompleteCandidatePolicyReviewsEveryBundledSyntheticTrace() {
        let policy = AttentionEngineCandidatePolicy(parameters: .init(
            candidateGlucoseFloor: 110,
            attentionGlucoseFloor: 135,
            riseFromPriorSample: 10,
            recoveryDropFromPriorSample: 10,
            resolutionGlucoseCeiling: 120,
            persistentSampleCount: 2,
            escalationRiseFromPriorSample: 10
        ))

        let review = policy.reviewCatalogue(AttentionEngineSyntheticTraces.all)

        XCTAssertEqual(review?.traces.map(\.traceID), AttentionEngineSyntheticTraces.all.map(\.id))
        XCTAssertEqual(review?.traces.count, 6)
        XCTAssertNotNil(review?.mismatchCount)
    }

    func testMismatchLedgerResetsClassificationsForAChangedCandidate() {
        var ledger = AttentionCandidateMismatchLedger()
        ledger.record(.waitsTooLong, for: "recovery", policySignature: "candidate-a")

        XCTAssertEqual(ledger.disposition(for: "recovery", policySignature: "candidate-a"), .waitsTooLong)
        XCTAssertEqual(ledger.disposition(for: "recovery", policySignature: "candidate-b"), .unreviewed)

        ledger.record(.recoveryMismatch, for: "recovery", policySignature: "candidate-b")
        XCTAssertEqual(ledger.disposition(for: "recovery", policySignature: "candidate-a"), .unreviewed)
        XCTAssertEqual(ledger.disposition(for: "recovery", policySignature: "candidate-b"), .recoveryMismatch)
    }

    private func syntheticSample(
        _ minuteOffset: Int,
        _ glucoseMgDl: Double,
        candidate: Bool = false,
        resolution: Bool = false,
        attention: Bool = false,
        deterioration: Bool = false,
        priorAttention: Bool = false
    ) -> AttentionEngineSyntheticTrace.Sample {
        AttentionEngineSyntheticTrace.Sample(
            minuteOffset: minuteOffset,
            glucoseMgDl: glucoseMgDl,
            context: .none,
            evidence: .init(
                candidateExists: candidate,
                resolutionIsPersistent: resolution,
                attentionWouldHelp: attention,
                materialDeterioration: deterioration,
                priorAttention: priorAttention
            )
        )
    }

    private func assertReplay(
        named identifier: String,
        states: [AttentionEpisodeState],
        decisions: [AttentionEpisodeDecision],
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        guard let scenario = AttentionEngineScenarios.all.first(where: { $0.id == identifier }) else {
            XCTFail("Missing synthetic scenario: \(identifier)", file: file, line: line)
            return
        }

        let results = scenario.replay()
        XCTAssertEqual(results.map(\.state), states, file: file, line: line)
        XCTAssertEqual(results.map(\.decision), decisions, file: file, line: line)
    }
}

private final class InMemoryAttentionContextRepository: AttentionContextRepository {
    var events: [AttentionContextEvent] = []

    func loadEvents() -> AttentionContextRepositoryRead {
        .init(events: events, storageState: .available)
    }

    func saveEvents(_ events: [AttentionContextEvent]) -> AttentionContextStorageState {
        self.events = events
        return .available
    }
}

private final class UnavailableAttentionContextRepository: AttentionContextRepository {
    func loadEvents() -> AttentionContextRepositoryRead {
        .init(events: [], storageState: .unavailable(.unreadableData))
    }

    func saveEvents(_ events: [AttentionContextEvent]) -> AttentionContextStorageState {
        .unavailable(.saveFailed)
    }
}
