import XCTest
@testable import AttentionReplayCore

final class ReassessmentTests: XCTestCase {
    let policy = Policy.reassessmentCandidates[0]
    func run(_ points: [(Double, Double)], contexts: [Context] = []) throws -> ReplayResult {
        try Replay.run(Dataset(readings: Scenarios.trace(points), contexts: contexts), policy: policy)
    }

    func testEmergingFallAtCeilingGetsConfirmationNotAutomaticNag() throws {
        let r = try run([(0, 220), (95, 220), (120, 185)])
        XCTAssertEqual(r.prompts.map(\.at), [15 * 60])
        XCTAssertTrue(r.rows.contains { $0.reason.contains("Bounded reassessment") })
        XCTAssertTrue(r.rows.contains { $0.state == .resolving })
    }

    func testEmergingFallBeforeFirstPromptCanCloseSilently() throws {
        let r = try run([(0, 230), (5, 230), (50, 150), (90, 150)])
        XCTAssertTrue(r.prompts.isEmpty)
        XCTAssertEqual(r.silentResolutions, 1)
    }

    func testFreshActionAtCeilingDoesNotResetUnboundedWait() throws {
        let c = Context(id: "ins", kind: .recordedInsulin, occurredAt: 100 * 60)
        let r = try run([(0, 220), (160, 220)], contexts: [c])
        XCTAssertEqual(r.prompts.map(\.at), [15 * 60, 115 * 60])
    }

    func testRepeatedActionsCannotExtendReassessment() throws {
        let cs = [100, 105, 110, 115].map { Context(id: "ins-\($0)", kind: .recordedInsulin, occurredAt: Double($0 * 60)) }
        let r = try run([(0, 220), (160, 220)], contexts: cs)
        XCTAssertEqual(r.prompts.map(\.at), [15 * 60, 115 * 60])
    }

    func testNoisyDipThatStopsDoesNotBuyRepeatedExtensions() throws {
        let r = try run([(0, 220), (95, 220), (105, 210), (160, 210)])
        XCTAssertEqual(r.prompts.map(\.at), [15 * 60, 115 * 60])
    }

    func testFlatHighAndExplicitReminderRemainUnchanged() throws {
        XCTAssertEqual(try run([(0, 220), (160, 220)]).prompts.map(\.at), [15 * 60, 105 * 60])
        let cs = [Context(id: "r", kind: .reminder, occurredAt: 90 * 60, reminderAt: 105 * 60)]
        XCTAssertTrue(try run([(0, 220), (95, 220), (120, 185)], contexts: cs).prompts.contains { $0.at == 105 * 60 })
    }

    func testWorseningOverridesRecentRepeatedActions() throws {
        let cs = [25, 30, 35, 40].map { Context(id: "ins-\($0)", kind: .recordedInsulin, occurredAt: Double($0 * 60)) }
        let r = try run([(0, 220), (20, 220), (40, 290), (60, 290)], contexts: cs)
        XCTAssertTrue(r.rows.contains { $0.decision == .escalate && $0.at <= 45 * 60 })
    }

    func testExpiredBackdatedActionCannotResetWorseningEvidence() throws {
        let cs = [Context(id: "late", kind: .recordedInsulin, occurredAt: -3600, recordedAt: 40 * 60)]
        let r = try run([(0, 220), (20, 220), (40, 290), (60, 290)], contexts: cs)
        XCTAssertTrue(r.rows.contains { $0.decision == .escalate && $0.at <= 45 * 60 })
    }

    func testGapConsumesReassessmentAndCannotEstablishRecovery() throws {
        var e = try Engine(policy: policy)
        for r in Scenarios.trace([(0, 220), (95, 220), (105, 210)]) { _ = e.process(.reading(r)) }
        let stale = e.process(.tick(120 * 60))
        XCTAssertEqual(stale.decision, .quiet)
        XCTAssertNotEqual(stale.state, .resolved)
        let resumed = e.process(.reading(Reading(130 * 60, 210)))
        XCTAssertNotEqual(resumed.state, .resolving)
        for r in Scenarios.trace([(135, 210), (150, 210)]) { _ = e.process(.reading(r)) }
        XCTAssertTrue(e.process(.reading(Reading(155 * 60, 210))).reason.contains("Same unresolved"))
    }

    func testBothRevisionsAreCausalAndDeterministic() throws {
        for p in Policy.reassessmentCandidates {
            for s in Scenarios.all {
                let full = try Replay.run(s.data, policy: p).rows
                XCTAssertEqual(full, try Replay.run(s.data, policy: p).rows)
                let cutoff = 40.0 * 60
                let prefix = Dataset(readings: s.data.readings.filter { $0.receivedAt <= cutoff },
                                     contexts: s.data.contexts.filter { $0.recordedAt <= cutoff })
                XCTAssertEqual(full.filter { $0.at <= cutoff }, try Replay.run(prefix, policy: p).rows)
            }
        }
    }

    func testNumericSettingsAreNotRetuned() {
        for (old, revised) in zip(Policy.candidates, Policy.reassessmentCandidates) {
            var expected = old
            expected.name = revised.name; expected.automaticReassessment = true
            XCTAssertEqual(expected, revised)
        }
    }

    func testMaterialWorseningInterruptsAlreadyRunningReassessment() throws {
        let cs = [Context(id: "ins", kind: .recordedInsulin, occurredAt: 100 * 60)]
        let r = try run([(0, 220), (105, 220), (110, 280), (125, 280)], contexts: cs)
        XCTAssertTrue(r.rows.contains { $0.reason.contains("Bounded reassessment") })
        XCTAssertTrue(r.rows.contains { $0.at == 115 * 60 && $0.decision == .escalate })
    }
}
