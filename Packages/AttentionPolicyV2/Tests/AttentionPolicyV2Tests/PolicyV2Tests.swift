import XCTest
@testable import AttentionPolicyV2Core

/// Synthetic traces only (relative seconds, mg/dL). No personal data.
final class PolicyV2Tests: XCTestCase {
    let policy = Policy.cV2
    let m = 60.0

    /// One reading every 5 minutes from `from` to `to` minutes, glucose given by `g(minute)`.
    func trace(_ from: Int, _ to: Int, _ g: (Double) -> Double) -> [Reading] {
        stride(from: from, through: to, by: 5).map { Reading(Double($0) * m, g(Double($0))) }
    }
    func insulin(_ minute: Double, id: String = "i1") -> Context {
        Context(id: id, kind: .recordedInsulin, occurredAt: minute * m)
    }
    func prompts(_ readings: [Reading], _ contexts: [Context] = []) throws -> [Evaluation] {
        try Replay.run(Dataset(readings: readings, contexts: contexts), policy: policy).prompts
    }
    func minutes(_ rows: [Evaluation]) -> [Int] { rows.map { Int($0.at / m) } }

    func testPolicyIsNamedAndValid() {
        XCTAssertEqual(policy.name, "C-v2-insulin-hold-projection")
        XCTAssertTrue(policy.isValid)
        XCTAssertEqual(policy.insulinHold, 45 * 60)
        XCTAssertEqual(policy.insulinCheckAfter, 120 * 60)
        XCTAssertEqual(policy.noInsulinRepeat, 45 * 60)
    }

    // MARK: Untreated highs (no insulin recorded)

    func testFirstAlertWithoutInsulinIsUnchanged() throws {
        XCTAssertEqual(minutes(try prompts(trace(0, 60) { _ in 200 })).first, 15)
    }

    func testUntreatedHighRepeatsEveryFortyFiveMinutes() throws {
        XCTAssertEqual(minutes(try prompts(trace(0, 200) { _ in 220 })), [15, 60, 105, 150, 195])
    }

    func testUntreatedHighHoveringAroundBoundaryStillRepeats() throws {
        // Alternates 9.9 / 10.6 mmol/L: never 15 unbroken minutes above 10 after the first alert.
        let readings = trace(0, 20) { _ in 200 } + trace(25, 200) { Int($0) % 10 == 0 ? 178 : 191 }
        let p = try prompts(readings)
        XCTAssertGreaterThanOrEqual(p.count, 3, "hovering highs must keep repeating: \(minutes(p))")
    }

    func testOldInsulinCountsAsUntreated() throws {
        // Insulin 5 hours earlier does not slow repeats for a new high.
        let readings = trace(0, 30) { _ in 120 } + trace(300, 420) { _ in 220 }
        XCTAssertEqual(minutes(try prompts(readings, [insulin(0)])), [315, 360, 405])
    }

    // MARK: After recorded insulin

    func testWorseningIsHeldForFortyFiveMinutesAfterInsulin() throws {
        let p = try prompts(trace(0, 120) { 200 + max(0, $0 - 15) * 2 }, [insulin(20)])
        let after = p.filter { $0.at > 15 * m }
        XCTAssertFalse(after.contains { $0.at < 65 * m }, "nothing during the hold: \(minutes(after))")
        XCTAssertEqual(minutes(after).first, 65, "still rising when the hold ends")
        XCTAssertTrue(after.first!.reason.hasPrefix("Material worsening"))
    }

    func testFlatHighAfterInsulinPromptsAtTwoHourCheck() throws {
        let p = try prompts(trace(0, 200) { _ in 230 }, [insulin(20)])
        XCTAssertEqual(minutes(p).prefix(2), [15, 140], "no repeat until the 2 h check")
        XCTAssertTrue(p[1].reason.hasPrefix("Check after recorded insulin"))
    }

    func testComingDownAfterInsulinStaysQuietAndResolves() throws {
        let readings = trace(0, 200) { $0 < 60 ? 230 : max(120, 230 - ($0 - 60) * 1.2) }
        let result = try Replay.run(Dataset(readings: readings, contexts: [insulin(20)]), policy: policy)
        XCTAssertEqual(minutes(result.prompts), [15])
        XCTAssertTrue(result.rows.contains { $0.decision == .resolve })
    }

    func testSlowDriftDownStillHighAtCheckPrompts() throws {
        // Falling only ~0.6 mmol/L per hour: not "clearly falling", still above 10 at 2 h.
        let p = try prompts(trace(0, 200) { 260 - $0 * 0.18 }, [insulin(20)])
        XCTAssertTrue(p.contains { Int($0.at / m) == 140 }, "\(minutes(p))")
    }

    func testRepeatsResumeAfterCheck() throws {
        let p = try prompts(trace(0, 300) { _ in 230 }, [insulin(20)])
        // After the check: 90 min repeat (230); once insulin is over 4 h old it is untreated again (45 min).
        XCTAssertEqual(minutes(p), [15, 140, 230, 275])
    }

    func testExplicitReminderStillFiresDuringHold() throws {
        let reminder = Context(id: "r1", kind: .reminder, occurredAt: 16 * m, recordedAt: 16 * m, reminderAt: 26 * m)
        let p = try prompts(trace(0, 60) { _ in 230 }, [insulin(18), reminder])
        XCTAssertTrue(p.contains { Int($0.at / m) == 26 && $0.reason.hasPrefix("Explicit reminder") }, "\(minutes(p))")
    }
}
