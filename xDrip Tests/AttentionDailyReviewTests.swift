import XCTest
import UserNotifications
import AttentionPolicyV2Core
@testable import xdrip

/// Roadmap M4: prompt outcomes are recorded, the daily review is honest about gaps,
/// the setup test offers Open only, and the install expiry is read correctly.
@MainActor
final class AttentionDailyReviewTests: XCTestCase {
    private typealias Transport = AttentionNotificationDeliveryTests.Transport
    private var suite: String!
    private var defaults: UserDefaults!
    private var transport: Transport!
    private var now = 100.0
    private var delivery: AttentionNotificationDelivery!
    private var log: AttentionPromptLog { AttentionPromptLog(defaults: defaults) }
    private var kinds: [AttentionPromptLogEntry.Kind] { log.entries.map(\.kind) }

    override func setUp() {
        super.setUp()
        suite = "AttentionDailyReviewTests." + UUID().uuidString
        defaults = UserDefaults(suiteName: suite)!
        transport = Transport()
        now = 100
        delivery = AttentionNotificationDelivery(defaults: defaults, transport: transport, clock: { [unowned self] in self.now },
                                                 available: true, runInBackground: { $0({}) })
        delivery.setEnabled(true)
        now = 101
    }
    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
        delivery = nil
        super.tearDown()
    }
    private func prompt(at: Double = 101, _ decision: Decision = .notify) -> AttentionDeliveryObservation {
        .init(at: at, decision: decision, state: .active, episode: 1, glucoseObservedAt: at, reliable: true)
    }
    private var lastID: String { transport.requests.last!.identifier }

    // MARK: prompt log

    func testSubmittedPromptRecordsDecisionWithoutHealthData() throws {
        delivery.consume(prompt(.escalate))
        XCTAssertEqual(log.entries, [.init(at: 101, kind: .submitted, detail: "escalate")])
        let stored = try XCTUnwrap(defaults.data(forKey: "attentionPromptLog.v1"))
        let text = String(decoding: stored, as: UTF8.self)
        XCTAssertFalse(text.contains("glucose"), "log must carry outcomes only")
    }

    func testOpenRemindAndDismissAreEachRecorded() {
        delivery.consume(prompt())
        delivery.handleResponse(identifier: lastID, action: UNNotificationDefaultActionIdentifier)
        now = 200; delivery.consume(prompt(at: 200))
        delivery.handleResponse(identifier: lastID, action: AttentionNotificationDelivery.remindActionID)
        let reminder = transport.requests.last!.identifier
        delivery.handleResponse(identifier: reminder, action: AttentionNotificationDelivery.openActionID)
        now = 300; delivery.consume(prompt(at: 300))
        delivery.handleResponse(identifier: lastID, action: UNNotificationDismissActionIdentifier)
        XCTAssertEqual(kinds, [.submitted, .opened, .submitted, .reminderScheduled, .reminderOpened, .submitted, .dismissed])
    }

    func testUnansweredPromptWithdrawnAfterEpisodeEndsIsRecordedAsCleared() {
        delivery.consume(prompt())
        now = 160
        delivery.consume(.init(at: 160, decision: .resolve, state: .resolved, episode: 1, glucoseObservedAt: 160, reliable: true))
        XCTAssertEqual(kinds, [.submitted, .cleared])
    }

    func testAnsweredPromptIsNotAlsoCountedAsCleared() {
        delivery.consume(prompt())
        delivery.handleResponse(identifier: lastID, action: AttentionNotificationDelivery.openActionID)
        now = 160
        delivery.consume(.init(at: 160, decision: .resolve, state: .resolved, episode: 1, glucoseObservedAt: 160, reliable: true))
        XCTAssertEqual(kinds, [.submitted, .opened])
    }

    func testRecoveryCancellingAReminderIsRecorded() {
        delivery.consume(prompt())
        delivery.handleResponse(identifier: lastID, action: AttentionNotificationDelivery.remindActionID)
        now = 160
        delivery.consume(.init(at: 160, decision: .resolve, state: .resolved, episode: 1, glucoseObservedAt: 160, reliable: true))
        XCTAssertEqual(kinds, [.submitted, .reminderScheduled, .reminderCancelled])
        XCTAssertEqual(log.entries.last?.detail, "recovery")
    }

    func testPermissionAndSchedulingFailuresAreRecorded() {
        transport.permitted = false
        delivery.consume(prompt())
        transport.permitted = true; transport.failAdd = true
        now = 200; delivery.consume(prompt(at: 200))
        XCTAssertEqual(log.entries.map(\.detail), ["permission", "ios"])
        XCTAssertEqual(kinds, [.failed, .failed])
    }

    // MARK: setup test

    func testSetupTestOffersOpenOnlyAndIsNotCountedAsAPrompt() throws {
        delivery.sendSetupTest()
        let request = try XCTUnwrap(transport.requests.last)
        XCTAssertEqual(request.content.categoryIdentifier, AttentionNotificationDelivery.setupCategoryID)
        let category = try XCTUnwrap(AttentionNotificationDelivery.categories.first { $0.identifier == AttentionNotificationDelivery.setupCategoryID })
        XCTAssertEqual(category.actions.map(\.identifier), [AttentionNotificationDelivery.openActionID])
        delivery.handleResponse(identifier: request.identifier, action: UNNotificationDefaultActionIdentifier)
        XCTAssertEqual(kinds, [.setupTest])
        XCTAssertTrue(delivery.openQuickLogger)
    }

    func testLivePromptCategoriesReportDismissals() {
        XCTAssertTrue(AttentionNotificationDelivery.category.options.contains(.customDismissAction))
        XCTAssertTrue(AttentionNotificationDelivery.reminderCategory.options.contains(.customDismissAction))
    }

    // MARK: daily review

    private var utc: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }
    /// 2026-12-20 00:00 UTC.
    private let dayStart = 1797724800.0

    func testCoverageCountsOnlyTimeWithInputsCloseTogetherAndReportsTheLongestGap() throws {
        // Ticks every 5 minutes from 00:00 to 06:00, then nothing until 09:00, then 5-minute ticks to noon.
        var events: [Event] = []
        for m in stride(from: 0.0, through: 360, by: 5) { events.append(.tick(dayStart + m * 60)) }
        for m in stride(from: 540.0, through: 720, by: 5) { events.append(.tick(dayStart + m * 60)) }
        let reviews = AttentionDailyReview.build(events: events, log: [], now: dayStart + 12 * 3600, calendar: utc)
        let today = try XCTUnwrap(reviews.first)
        XCTAssertEqual(reviews.count, 1)
        XCTAssertEqual(today.elapsedHours, 12, accuracy: 0.001)
        XCTAssertEqual(today.monitoredHours, 9, accuracy: 0.001)
        XCTAssertEqual(today.longestGapMinutes, 180, accuracy: 0.001)
        XCTAssertEqual(today.coverage, 0.75, accuracy: 0.001)
    }

    func testDaysWithNoInputsAreShownAsEmptyNotFine() throws {
        let events: [Event] = [.tick(dayStart), .tick(dayStart + 300)]
        let reviews = AttentionDailyReview.build(events: events, log: [], now: dayStart + 2 * 86400 + 3600, calendar: utc)
        XCTAssertEqual(reviews.count, 3)
        XCTAssertTrue(reviews[1].isEmpty)
        XCTAssertEqual(reviews[1].coverage, 0)
        XCTAssertFalse(reviews[2].isEmpty)
        // Today and yesterday are both empty, so they fold into one run; the observed day stands alone.
        let runs = AttentionDailyReview.runs(reviews)
        XCTAssertEqual(runs.count, 2)
        XCTAssertEqual(runs[0].first.day, reviews[0].day)
        XCTAssertEqual(runs[0].last.day, reviews[1].day)
        XCTAssertEqual(runs[1].first.day, reviews[2].day)
    }

    func testEnginePromptsComeFromReplayingTheJournalAndOutcomesFromTheLog() throws {
        // A steady 250 for 40 minutes: the frozen engine prompts once.
        var events: [Event] = []
        let start = dayStart + 3 * 3600 // 03:00, overnight
        for m in stride(from: 0.0, through: 40, by: 5) {
            events.append(.reading(Reading(start + m * 60, 250, receivedAt: start + m * 60)))
        }
        var direct = try Engine(policy: Policy.cV2)
        let expected = events.map { direct.process($0) }.filter { $0.decision.isPrompt }.count
        XCTAssertGreaterThan(expected, 0)
        let log: [AttentionPromptLogEntry] = [
            .init(at: start + 1200, kind: .submitted, detail: "notify"),
            .init(at: start + 1260, kind: .dismissed),
            .init(at: start + 2000, kind: .submitted, detail: "notify"),
            .init(at: start + 2400, kind: .setupTest),
        ]
        let day = try XCTUnwrap(AttentionDailyReview.build(events: events, log: log, now: start + 3600, calendar: utc).first)
        XCTAssertEqual(day.enginePrompts, expected)
        XCTAssertEqual(day.engineOvernightPrompts, expected)
        XCTAssertEqual(day.episodesStarted, 1)
        XCTAssertEqual(day.readingsReceived, events.count)
        XCTAssertEqual(day.sent, 2)
        XCTAssertEqual(day.sentOvernight, 2)
        XCTAssertEqual(day.dismissed, 1)
        XCTAssertEqual(day.noResponse, 1)
        XCTAssertEqual(day.setupTests, 1)
    }

    func testReviewCountsC2PromptsAndFrozenC1ComparisonSeparately() throws {
        // A flat untreated 220 for 2 hours: C-v2 repeats every 45 min, frozen C-v1 every 90.
        var events: [Event] = []
        let start = dayStart + 12 * 3600
        for m in stride(from: 0.0, through: 120, by: 5) {
            events.append(.reading(Reading(start + m * 60, 220, receivedAt: start + m * 60)))
        }
        let day = try XCTUnwrap(AttentionDailyReview.build(events: events, log: [], now: start + 7300, calendar: utc).first)
        XCTAssertEqual(day.enginePrompts, 3, "C-v2: 15, 60 and 105 minutes")
        XCTAssertEqual(day.frozenPrompts, 2, "C-v1: 15 and 105 minutes")
        XCTAssertEqual(day.frozenOvernightPrompts, 0)
    }

    func testPromptPolicyIsC2AndJournalIdentityIsUnchanged() {
        XCTAssertEqual(AttentionShadowRuntime.promptPolicy.name, "C-v2-insulin-hold-projection")
        // Existing on-device history must keep loading after the switch.
        XCTAssertEqual(AttentionShadowRuntime.policyID, "C-v1-unseen-evaluation")
        XCTAssertEqual(AttentionFrozenShadow.policyName, "C-bounded-reassessment")
    }

    // MARK: renewal

    func testExpiryIsReadFromTheProfilesEmbeddedPropertyList() throws {
        let plist = try PropertyListSerialization.data(fromPropertyList: ["ExpirationDate": Date(timeIntervalSince1970: 1798494226), "Name": "x"],
                                                       format: .xml, options: 0)
        let wrapped = Data([0x30, 0x82, 0x01, 0x02]) + plist + Data([0x00, 0xA0, 0xFF])
        XCTAssertEqual(AttentionTrialRenewal.expiry(fromProfile: wrapped), Date(timeIntervalSince1970: 1798494226))
        XCTAssertNil(AttentionTrialRenewal.expiry(fromProfile: Data("not a profile".utf8)))
    }

    func testRenewalMessageSaysDataIsKept() {
        let expiry = Date(timeIntervalSince1970: 1798494226)
        XCTAssertTrue(AttentionTrialRenewal.message(expiry: expiry, now: expiry.addingTimeInterval(-3600)).hasPrefix("This install expires"))
        XCTAssertTrue(AttentionTrialRenewal.message(expiry: expiry, now: expiry.addingTimeInterval(60)).hasPrefix("This install expired"))
        XCTAssertTrue(AttentionTrialRenewal.message(expiry: expiry, now: expiry).contains("your trial data is kept"))
    }
}
