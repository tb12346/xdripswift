import XCTest
@testable import xdrip

final class AttentionShadowRuntimeTests: XCTestCase {
    @MainActor
    func testBackgroundNotificationDoesNotWaitForMainQueue() {
        let center = NotificationCenter()
        let name = Notification.Name("synthetic-save")
        let delivered = expectation(description: "Deferred main-queue observation")
        let token = AttentionEngineShadowRecorder.observeAsynchronously(on: center, name: name) {
            XCTAssertTrue(Thread.isMainThread)
            delivered.fulfill()
        }
        defer { center.removeObserver(token) }
        let posted = DispatchSemaphore(value: 0)
        DispatchQueue.global().async {
            center.post(name: name, object: nil)
            posted.signal()
        }
        // Reproduces a main-queue caller waiting on a background store operation.
        // Delivery on OperationQueue.main would block that save until this times out.
        XCTAssertEqual(posted.wait(timeout: .now() + 1), .success)
        wait(for: [delivered], timeout: 2)
    }

    /// Regression for the trial crashes on 2026-12-23 and 2026-12-26: a change observer that reads the
    /// context store synchronously (as the Exercise banner and Nightscout sync do) deadlocked because
    /// `update` posted while holding its lock. Runs off the main thread so a deadlock times out, not hangs.
    func testContextChangeObserverCanReadStoreWithoutDeadlock() {
        let key = "attentionContextEvents.v2"
        let original = UserDefaults.standard.data(forKey: key)
        defer {
            if let original { UserDefaults.standard.set(original, forKey: key) }
            else { UserDefaults.standard.removeObject(forKey: key) }
        }
        UserDefaults.standard.removeObject(forKey: key)
        let store = AttentionContextStore.shared
        var readInsideObserver: [AttentionContextEvent]?
        let token = NotificationCenter.default.addObserver(forName: .attentionContextDidChange, object: nil, queue: nil) { _ in
            readInsideObserver = store.events()
        }
        defer { NotificationCenter.default.removeObserver(token) }
        // Wait with an expectation (the main run loop keeps turning for app observers that hop to it);
        // a same-thread relock on the background queue never finishes and the wait times out.
        let finished = expectation(description: "update returned with a reading observer")
        var saved = false
        DispatchQueue.global().async {
            saved = store.update { _ in }
            finished.fulfill()
        }
        wait(for: [finished], timeout: 5)
        XCTAssertTrue(saved)
        XCTAssertEqual(readInsideObserver?.count, 0)
    }

    #if ATTENTION_TRIAL
    #if ATTENTION_TRIAL_FREE
    func testFreeTrialDisablesNFCWithoutClaimingPhoneHardwareIsMissing() {
        XCTAssertFalse(LibreNFC.isReadingAvailable)
        XCTAssertTrue(TextsLibreNFC.deviceMustSupportNFC.contains("free-account trial"))
        XCTAssertTrue(TextsLibreNFC.deviceMustSupportNFC.contains("Zukka"))
        XCTAssertFalse(TextsLibreNFC.deviceMustSupportNFC.contains("This iPhone does not support"))
    }
    #endif

    func testTrialWelcomeDoesNotAskForSecondSensorPairing() {
        XCTAssertTrue(Texts_HomeView.transmitterInfo.contains("Do not pair a second sensor"))
        XCTAssertFalse(Texts_HomeView.transmitterInfo.contains("start your sensor"))
    }

    func testTrialIdentityAndSharedStorageAreIsolated() {
        let bundle = Bundle.main
        XCTAssertTrue(bundle.bundleIdentifier?.hasSuffix(".attentiontrial") == true)
        XCTAssertTrue(bundle.appGroupSuiteName.hasSuffix(".xdripswift.attentiontrial"))
        XCTAssertTrue(bundle.appGroupSuiteNameTrio.hasSuffix(".attentiontrial.isolated-therapy"))
        XCTAssertTrue(bundle.disableLoopShare)
    }

    func testTrialDoesNotRegisterZukkaURLScheme() throws {
        let types = try XCTUnwrap(Bundle.main.object(forInfoDictionaryKey: "CFBundleURLTypes") as? [[String: Any]])
        let schemes = types.flatMap { $0["CFBundleURLSchemes"] as? [String] ?? [] }
        XCTAssertEqual(schemes, ["xdrip-attention-trial"])
    }
    #endif

    func testSyntheticReplayRunsWithoutAnyStoresOrCGM() {
        let first = AttentionShadowRuntime.syntheticSummary()
        XCTAssertEqual(first.count, 18)
        XCTAssertEqual(first, AttentionShadowRuntime.syntheticSummary())
        XCTAssertFalse(first.contains { $0.contains("unavailable") })
    }

    func testCorruptJournalIsPreservedAndNotSilentlyReplaced() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        let bytes = Data("synthetic-invalid".utf8)
        try bytes.write(to: file)
        let runtime = AttentionShadowRuntime(file: file)
        XCTAssertTrue(runtime.status.contains("unavailable"))
        XCTAssertNil(runtime.latest)
        XCTAssertEqual(try Data(contentsOf: file), bytes)
    }

    func testSavedEventsReplayDeterministicallyAcrossLaunch() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        let entries = (0...5).map { t in
            "{\"reading\":{\"observedAt\":\(t * 300),\"receivedAt\":\(t * 300),\"glucose\":220}}"
        }.joined(separator: ",")
        let json = "{\"version\":1,\"policyID\":\"C-v1-unseen-evaluation\",\"events\":[\(entries)]}"
        try Data(json.utf8).write(to: file)
        let one = AttentionShadowRuntime(file: file)
        let two = AttentionShadowRuntime(file: file)
        XCTAssertEqual(one.history, two.history)
        XCTAssertEqual(one.latest, two.latest)
        XCTAssertEqual(one.history.filter { $0.decision.isPrompt }.count, 1)
    }

    func testWrongPolicyJournalNeverReplayedAsCurrentPolicy() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        try Data("{\"version\":1,\"policyID\":\"different\",\"events\":[]}".utf8).write(to: file)
        let runtime = AttentionShadowRuntime(file: file)
        XCTAssertTrue(runtime.status.contains("unavailable"))
    }

    @MainActor
    func testLockedCapturesStayInMemoryAndFlushWithoutBackdatingAfterUnlock() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        var available = true
        var inputsAvailable = true
        let runtime = AttentionShadowRuntime(file: file, protectedDataAvailable: { available }, snapshot: { now in
            .init(readings: [.init(now.timeIntervalSince1970, 220, receivedAt: now.timeIntervalSince1970)],
                  contexts: inputsAvailable ? [] : nil)
        })
        runtime.capture(now: Date(timeIntervalSince1970: 100))
        let original = try Data(contentsOf: file)
        available = false
        runtime.capture(now: Date(timeIntervalSince1970: 160))
        runtime.capture(now: Date(timeIntervalSince1970: 220))
        XCTAssertEqual(try Data(contentsOf: file), original)
        XCTAssertTrue(runtime.status.contains("waiting in memory"))
        XCTAssertEqual(runtime.latest?.at, 220)
        available = true
        inputsAvailable = false // Pending observations must flush even if the new snapshot cannot be evaluated.
        runtime.resumeAfterUnlock(now: Date(timeIntervalSince1970: 280))
        let saved = try JSONDecoder().decode(AttentionShadowRuntime.Payload.self, from: Data(contentsOf: file))
        XCTAssertEqual(saved.events.compactMap(\.reading).map(\.receivedAt), [100, 160, 220])
        XCTAssertEqual(saved.events.compactMap(\.tick), [100, 160, 220])
        XCTAssertTrue(runtime.status.contains("context store unavailable"))
        let restored = AttentionShadowRuntime(file: file, protectedDataAvailable: { true })
        XCTAssertEqual(restored.latest, runtime.latest)
        // Simulator files do not expose the iPhone's protection class. Verify
        // locked-device access separately; the real writer still uses .completeFileProtection.
    }

    @MainActor
    func testLiveDeliveryUsesC2UntreatedRepeatTiming() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        var delivered: [Double] = []
        let runtime = AttentionShadowRuntime(file: file, protectedDataAvailable: { true }, snapshot: { now in
            .init(readings: [.init(now.timeIntervalSince1970, 220, receivedAt: now.timeIntervalSince1970)], contexts: [])
        }, delivery: { if $0.decision.isPrompt { delivered.append($0.at) } })
        for minute in stride(from: 0.0, through: 70, by: 5) {
            runtime.capture(now: Date(timeIntervalSince1970: 10_000 + minute * 60))
        }
        // Untreated flat high: first prompt at 15 min, C-v2 repeat at 60 (C-v1 would wait until 105).
        XCTAssertEqual(delivered.map { ($0 - 10_000) / 60 }, [15, 60])
    }

    @MainActor
    func testLockBetweenAvailabilityCheckAndWriteRetriesAfterUnlock() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        var available = true
        var writes = 0
        let runtime = AttentionShadowRuntime(file: file, protectedDataAvailable: { available }, writeJournal: { data, url in
            writes += 1
            if writes == 2 {
                available = false
                throw CocoaError(.fileWriteNoPermission)
            }
            try data.write(to: url, options: [.atomic, .completeFileProtection])
        }, snapshot: { _ in .init(readings: [], contexts: []) })
        runtime.capture(now: Date(timeIntervalSince1970: 100))
        let original = try Data(contentsOf: file)
        runtime.capture(now: Date(timeIntervalSince1970: 160))
        XCTAssertEqual(try Data(contentsOf: file), original)
        XCTAssertTrue(runtime.status.contains("waiting in memory"))
        available = true
        runtime.resumeAfterUnlock(now: Date(timeIntervalSince1970: 220))
        let saved = try JSONDecoder().decode(AttentionShadowRuntime.Payload.self, from: Data(contentsOf: file))
        XCTAssertEqual(saved.events.compactMap(\.tick), [100, 160, 220])
        XCTAssertTrue(runtime.status.contains("locally retained"))
    }

    @MainActor
    func testLockedLaunchDefersRestoreAndDoesNotOverwriteExistingSession() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        let original = Data("{\"version\":1,\"policyID\":\"C-v1-unseen-evaluation\",\"events\":[{\"tick\":100}]}".utf8)
        try original.write(to: file)
        var available = false
        var snapshots = 0
        let runtime = AttentionShadowRuntime(file: file, protectedDataAvailable: { available }, snapshot: { _ in
            snapshots += 1
            return .init(readings: [], contexts: [])
        })
        runtime.capture(now: Date(timeIntervalSince1970: 160))
        XCTAssertEqual(snapshots, 0)
        XCTAssertNil(runtime.latest)
        XCTAssertEqual(try Data(contentsOf: file), original)
        available = true
        runtime.resumeAfterUnlock(now: Date(timeIntervalSince1970: 220))
        let saved = try JSONDecoder().decode(AttentionShadowRuntime.Payload.self, from: Data(contentsOf: file))
        XCTAssertEqual(saved.events.compactMap(\.tick), [100, 220])
        XCTAssertEqual(snapshots, 1)
    }

    @MainActor
    func testRealWriteFailureRemainsPausedAndPreservesSavedHistory() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        var writes = 0
        let runtime = AttentionShadowRuntime(file: file, protectedDataAvailable: { true }, writeJournal: { data, url in
            writes += 1
            if writes > 1 { throw CocoaError(.fileWriteOutOfSpace) }
            try data.write(to: url, options: [.atomic, .completeFileProtection])
        }, snapshot: { _ in .init(readings: [], contexts: []) })
        runtime.capture(now: Date(timeIntervalSince1970: 100))
        let original = try Data(contentsOf: file)
        runtime.capture(now: Date(timeIntervalSince1970: 160))
        runtime.resumeAfterUnlock(now: Date(timeIntervalSince1970: 220))
        runtime.capture(now: Date(timeIntervalSince1970: 280))
        XCTAssertEqual(writes, 2)
        XCTAssertEqual(try Data(contentsOf: file), original)
        XCTAssertTrue(runtime.status.contains("recording paused"))
    }

    func testInvalidLaterEventDoesNotPartiallyRestoreHistory() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        let original = Data("{\"version\":1,\"policyID\":\"C-v1-unseen-evaluation\",\"events\":[{\"tick\":100},{\"tick\":50}]}".utf8)
        try original.write(to: file)
        let runtime = AttentionShadowRuntime(file: file, protectedDataAvailable: { true })
        runtime.resumeAfterUnlock()
        XCTAssertNil(runtime.latest)
        XCTAssertTrue(runtime.history.isEmpty)
        XCTAssertEqual(try Data(contentsOf: file), original)
        XCTAssertTrue(runtime.status.contains("unavailable"))
    }

    func testUpstreamIOBUnavailableDoesNotBecomeZero() {
        let now = Date()
        let state = TherapyMetricState(amount: nil, source: .nightscout, referenceDate: now,
                                       expiresAt: now.addingTimeInterval(600), reason: .missingExternalData)
        XCTAssertNil(state.value(at: now))
        let stale = TherapyMetricState(amount: 2, source: .nightscout, referenceDate: now.addingTimeInterval(-3600),
                                       expiresAt: now.addingTimeInterval(-1), reason: nil)
        XCTAssertNil(stale.value(at: now))
    }

    @MainActor
    func testLivePromptIsForwardedEvenWhenFollowingTickIsQuietAndRestoreNeverDelivers() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        var decisions: [AttentionDeliveryObservation] = []
        let runtime = AttentionShadowRuntime(file: file, protectedDataAvailable: { true }, snapshot: { now in
            .init(readings: [.init(now.timeIntervalSince1970, 220)], contexts: [])
        }, delivery: { decisions.append($0) })
        for t in stride(from: 0, through: 1500, by: 300) { runtime.capture(now: Date(timeIntervalSince1970: Double(t))) }
        XCTAssertEqual(decisions.filter { $0.decision.isPrompt }.count, 1)
        XCTAssertTrue(decisions.filter { $0.decision.isPrompt }.allSatisfy { $0.reliable && $0.glucoseObservedAt == $0.at })
        var restoredDecisions: [AttentionDeliveryObservation] = []
        _ = AttentionShadowRuntime(file: file, protectedDataAvailable: { true }, delivery: { restoredDecisions.append($0) })
        XCTAssertTrue(restoredDecisions.isEmpty)
    }

    @MainActor
    func testMissingContextInvalidatesDeliveryInsteadOfTreatingItAsNoAction() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        var decisions: [AttentionDeliveryObservation] = []
        let runtime = AttentionShadowRuntime(file: file, protectedDataAvailable: { true }, snapshot: { now in
            .init(readings: [.init(now.timeIntervalSince1970, 220)], contexts: nil)
        }, delivery: { decisions.append($0) })
        runtime.capture(now: Date(timeIntervalSince1970: 1000))
        XCTAssertEqual(decisions.count, 1)
        XCTAssertFalse(decisions[0].reliable)
        XCTAssertFalse(decisions[0].decision.isPrompt)
    }

    func testUpstreamProviderDoesNotReplaceMissingConfiguredExternalIOB() {
        // Check the metric validity contract independently of any personal data/source settings.
        let now = Date()
        let result = TherapyMetricsSnapshot.external(nil, at: now)
        XCTAssertNil(result.iob.value(at: now))
        XCTAssertNotEqual(result.iob.source, .local)
    }
}
