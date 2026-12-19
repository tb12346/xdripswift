import XCTest
@testable import AttentionReplayCore

final class ReplayTests: XCTestCase {
    let a = Policy.candidates[0]
    func scenario(_ name: String) -> Dataset { Scenarios.all.first { $0.name == name }!.data }
    func run(_ name: String) throws -> ReplayResult { try Replay.run(scenario(name), policy: a) }

    func testAllFixturesDeterministic() throws {
        for scenario in Scenarios.all {
            for p in Policy.candidates {
                XCTAssertEqual(try Replay.run(scenario.data, policy: p).rows,
                               try Replay.run(scenario.data, policy: p).rows, scenario.name)
            }
        }
    }
    func testUnchangedHighHasBoundedFewerRepeatsThanBaseline() throws {
        let r = try run("unchanged-high")
        let base = try Replay.run(scenario("unchanged-high"), policy: a, baseline: true)
        XCTAssertEqual(r.prompts.count, 2)
        XCTAssertLessThan(r.prompts.count, base.prompts.count)
        XCTAssertEqual(Set(r.rows.compactMap(\.episode)).count, 1)
        XCTAssertTrue(r.prompts.last!.reason.contains("ceiling"))
    }
    func testMaterialWorseningOverridesAcknowledgementBeforeSnooze() throws {
        let r = try run("worsening-during-snooze")
        let escalations = r.rows.filter { $0.decision == .escalate }
        XCTAssertFalse(escalations.isEmpty)
        XCTAssertLessThan(escalations[0].at - r.prompts[0].at, a.baselineSnooze)
    }
    func testRecordedActionRecoveryClosesWithoutPrompts() throws {
        let r = try run("recorded-action-then-recovery")
        XCTAssertTrue(r.prompts.isEmpty)
        XCTAssertEqual(r.silentResolutions, 1)
    }
    func testMealAndSpikeStayQuiet() throws {
        XCTAssertTrue(try run("meal-rise-settles").prompts.isEmpty)
        XCTAssertTrue(try run("single-spike").prompts.isEmpty)
    }
    func testIsolatedSpikeDoesNotRealertEstablishedEpisode() throws {
        var readings = Scenarios.trace([(0, 200), (90, 200)])
        readings[8].glucose = 300
        let r = try Replay.run(Dataset(readings: readings), policy: a)
        XCTAssertEqual(r.prompts.count, 1)
        XCTAssertFalse(r.rows.contains { $0.decision == .escalate })
    }
    func testStrongRecoveryCancelsExplicitReminder() throws {
        var d = scenario("recorded-action-then-recovery")
        d.contexts.append(Context(id: "r", kind: .reminder, occurredAt: 20 * 60, reminderAt: 70 * 60))
        XCTAssertFalse(try Replay.run(d, policy: a).prompts.contains { $0.at >= 70 * 60 })
    }
    func testAtEventNoGlucoseCannotCreateAnEpisode() throws {
        var e = try Engine(policy: a)
        let row = e.process(.context(Context(id: "ate", kind: .ate, occurredAt: 0)))
        XCTAssertEqual(row.decision, .quiet)
        XCTAssertNil(row.episode)
    }
    func testExerciseNotBlanketMute() throws {
        XCTAssertTrue(try run("exercise-with-worsening").rows.contains { $0.decision == .escalate })
    }
    func testOngoingExerciseHasNoInventedEndButPatienceIsBounded() throws {
        var d = scenario("unchanged-high")
        d.contexts = [Context(id: "ex", kind: .exercise, occurredAt: 0)]
        let r = try Replay.run(d, policy: a)
        XCTAssertEqual(r.prompts.first?.at, a.maximumQuiet)
        XCTAssertTrue(r.prompts.first!.reason.contains("ceiling"))
    }
    func testBothCandidatesRespectQualitativeInvariants() throws {
        for p in Policy.candidates {
            for name in ["meal-rise-settles", "single-spike", "recorded-action-then-recovery", "low-rebound"] {
                XCTAssertTrue(try Replay.run(scenario(name), policy: p).prompts.isEmpty, "\(p.name): \(name)")
            }
            XCTAssertFalse(try Replay.run(scenario("falling-but-still-high"), policy: p).rows.contains { $0.decision == .resolve })
            XCTAssertNotEqual(try Replay.run(scenario("gap-during-recovery"), policy: p).rows.last!.state, .resolved)
        }
    }
    func testInputOrderDoesNotAlterArrivalOrderedReplay() throws {
        var d = scenario("backdated-exercise")
        let expected = try Replay.run(d, policy: a).rows
        d.readings.reverse()
        XCTAssertEqual(try Replay.run(d, policy: a).rows, expected)
    }
    func testStillHighFallingDoesNotResolve() throws {
        let r = try run("falling-but-still-high")
        XCTAssertTrue(r.rows.contains { $0.state == .resolving })
        XCTAssertFalse(r.rows.contains { $0.decision == .resolve })
    }
    func testGapDoesNotCarryRecoveryEvidence() throws {
        let r = try run("gap-during-recovery")
        XCTAssertEqual(r.gapCount, 1)
        XCTAssertNotEqual(r.rows.last!.state, .resolved)
        XCTAssertNotEqual(r.rows.last!.decision, .resolve)
    }
    func testMissingContextIsUnknown() throws {
        let r = try run("missing-context")
        XCTAssertTrue(r.prompts.allSatisfy { $0.reason.contains("unknown") })
    }
    func testLateContextCannotChangePrefix() throws {
        let late = try run("backdated-exercise")
        let absent = try run("unchanged-high")
        XCTAssertEqual(late.rows.filter { $0.at < 30 * 60 }, absent.rows.filter { $0.at < 30 * 60 })
    }
    func testPrefixInvarianceAgainstFutureReadings() throws {
        for s in Scenarios.all {
            let cutoff = 40.0 * 60
            let prefix = Dataset(readings: s.data.readings.filter { $0.receivedAt <= cutoff },
                                 contexts: s.data.contexts.filter { $0.recordedAt <= cutoff })
            let full = try Replay.run(s.data, policy: a).rows.filter { $0.at <= cutoff }
            XCTAssertEqual(full, try Replay.run(prefix, policy: a).rows, s.name)
        }
    }
    func testLowReboundStaysQuiet() throws { XCTAssertTrue(try run("low-rebound").prompts.isEmpty) }
    func testReminderSurvivesWeakImprovement() throws {
        let r = try run("reminder-weak-improvement")
        XCTAssertTrue(r.prompts.contains { $0.at == 40 * 60 && $0.reason.contains("reminder due") })
    }
    func testUndoReevaluatesNow() throws {
        XCTAssertEqual(try run("context-undo").prompts.first?.at, 25 * 60)
    }
    func testReversalUsesSameEpisodeIdentity() throws {
        let r = try run("immediate-reversal")
        XCTAssertTrue(r.rows.contains { $0.decision == .resolve })
        XCTAssertEqual(Set(r.rows.compactMap(\.episode)).count, 1)
        XCTAssertEqual(r.rows.last!.state, .active)
    }
    func testCadenceUsesTimeNotSampleCounts() throws {
        let five = Dataset(readings: Scenarios.trace([(0, 200), (180, 200)], every: 5))
        let one = Dataset(readings: Scenarios.trace([(0, 200), (180, 200)], every: 1))
        XCTAssertEqual(try Replay.run(five, policy: a).prompts.map(\.at),
                       try Replay.run(one, policy: a).prompts.map(\.at))
    }
    func testDuplicatesCountedAndConflictsRejected() throws {
        var d = scenario("unchanged-high")
        d.readings.append(d.readings[0])
        XCTAssertEqual(try Replay.run(d, policy: a).duplicateReadings, 1)
        d.readings.append(Reading(0, 201))
        XCTAssertThrowsError(try Replay.run(d, policy: a))
    }
    func testInvalidPolicyAndFutureContextRejected() throws {
        var bad = a; bad.maxGap = -.infinity
        XCTAssertThrowsError(try Engine(policy: bad))
        var d = scenario("unchanged-high")
        d.contexts = [Context(id: "bad", kind: .ate, occurredAt: 100, recordedAt: 0)]
        XCTAssertThrowsError(try Replay.run(d, policy: a))
    }
    func testStaleTimerCannotResolveOrPrompt() throws {
        var engine = try Engine(policy: a)
        for reading in scenario("gap-during-recovery").readings.dropLast() { _ = engine.process(.reading(reading)) }
        let row = engine.process(.tick(80 * 60))
        XCTAssertEqual(row.decision, .quiet)
        XCTAssertNotEqual(row.state, .resolved)
        XCTAssertTrue(row.reason.contains("stale"))
    }
    func testLateReceivedReadingDoesNotRewindCurrentEvidence() throws {
        var e = try Engine(policy: a)
        _ = e.process(.reading(Reading(0, 200)))
        _ = e.process(.reading(Reading(300, 200)))
        let row = e.process(.reading(Reading(100, 300, receivedAt: 400)))
        XCTAssertEqual(row.decision, .quiet)
        XCTAssertEqual(row.glucose, 200)
    }
}
