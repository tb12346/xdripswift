import XCTest
import UserNotifications
@testable import xdrip

@MainActor
final class AttentionNotificationDeliveryTests: XCTestCase {
    final class Transport: AttentionNotificationTransport {
        var permitted = true
        var deferPermission = false
        var deferRequest = false
        var deferAdd = false
        var failAdd = false
        var pendingPermission: ((Bool) -> Void)?
        var pendingRequest: ((Bool) -> Void)?
        var pendingAdd: ((Error?) -> Void)?
        var requests: [UNNotificationRequest] = []
        var removed: [String] = []
        func requestPermission(_ completion: @escaping (Bool) -> Void) {
            if deferRequest { pendingRequest = completion } else { completion(permitted) }
        }
        func checkPermission(_ completion: @escaping (Bool) -> Void) {
            if deferPermission { pendingPermission = completion } else { completion(permitted) }
        }
        func add(_ request: UNNotificationRequest, completion: @escaping (Error?) -> Void) {
            requests.append(request)
            if deferAdd { pendingAdd = completion } else { completion(failAdd ? CocoaError(.fileWriteUnknown) : nil) }
        }
        func remove(_ identifiers: [String]) { removed += identifiers }
    }
    private var suite: String!
    private var defaults: UserDefaults!
    private var transport: Transport!
    private var now = 100.0
    private var delivery: AttentionNotificationDelivery!
    override func setUp() {
        super.setUp()
        suite = "AttentionDeliveryTests." + UUID().uuidString
        defaults = UserDefaults(suiteName: suite)!
        transport = Transport()
        now = 100
        delivery = AttentionNotificationDelivery(defaults: defaults, transport: transport, clock: { [unowned self] in self.now }, available: true, runInBackground: { $0({}) })
    }
    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
        delivery = nil
        super.tearDown()
    }
    private func prompt(at: Double = 101) -> AttentionDeliveryObservation {
        .init(at: at, decision: .notify, state: .active, episode: 1, glucoseObservedAt: at, reliable: true)
    }
    private func enable() { delivery.setEnabled(true); now = 101 }

    func testDefaultOffAndOptInDoesNotReplayOldDecision() {
        delivery.consume(prompt(at: 99))
        XCTAssertTrue(transport.requests.isEmpty)
        delivery.setEnabled(true)
        XCTAssertTrue(transport.requests.isEmpty)
        delivery.consume(prompt(at: 99))
        XCTAssertTrue(transport.requests.isEmpty)
        now = 101
        delivery.consume(prompt())
        XCTAssertEqual(transport.requests.count, 1)
    }
    func testNewObservationDuringPermissionDialogDoesNotCancelUserOptIn() {
        transport.deferRequest = true
        delivery.setEnabled(true)
        now = 101; delivery.consume(prompt())
        transport.pendingRequest?(true)
        XCTAssertTrue(delivery.enabled)
        XCTAssertTrue(transport.requests.isEmpty)
        now = 102; delivery.consume(prompt(at: 102))
        XCTAssertEqual(transport.requests.count, 1)
    }
    func testOptOutDuringPermissionDialogCannotReenableLater() {
        transport.deferRequest = true
        delivery.setEnabled(true)
        delivery.setEnabled(false)
        transport.pendingRequest?(true)
        XCTAssertFalse(delivery.enabled)
    }
    func testDuplicateAndRestartDoNotResendDecision() {
        enable()
        delivery.consume(prompt())
        delivery.consume(prompt())
        XCTAssertEqual(transport.requests.count, 1)
        let restarted = AttentionNotificationDelivery(defaults: defaults, transport: transport, clock: { 101 }, available: true)
        restarted.consume(prompt())
        XCTAssertEqual(transport.requests.count, 1)
    }
    func testStaleFutureUnreliableAndResolvedEvidenceCannotNotify() {
        enable()
        var stale = prompt(); stale.glucoseObservedAt = -10_000
        var future = prompt(); future.glucoseObservedAt = 102
        var unreliable = prompt(); unreliable.reliable = false
        var resolved = prompt(); resolved.state = .resolved
        var resolving = prompt(); resolving.state = .resolving
        var noEpisode = prompt(); noEpisode.episode = nil
        for row in [stale, future, unreliable, resolved, resolving, noEpisode, prompt(at: 102)] { delivery.consume(row) }
        XCTAssertTrue(transport.requests.isEmpty)
    }
    func testOptOutCancelsOnlyOwnedRequestsIncludingLateAddCompletion() {
        enable(); transport.deferAdd = true
        delivery.consume(prompt())
        let id = transport.requests[0].identifier
        delivery.setEnabled(false)
        transport.pendingAdd?(nil)
        XCTAssertTrue(transport.removed.contains(id))
        XCTAssertTrue(transport.removed.allSatisfy { $0.hasPrefix(AttentionNotificationDelivery.prefix) })
        XCTAssertFalse(delivery.enabled)
        XCTAssertEqual(delivery.status, "Attention notifications off")
    }
    func testRecoveryWhilePermissionCheckPendingPreventsObsoleteRequest() {
        enable(); transport.deferPermission = true
        delivery.consume(prompt())
        var recovery = prompt(); recovery.decision = .resolve; recovery.state = .resolved
        delivery.consume(recovery)
        transport.pendingPermission?(true)
        XCTAssertTrue(transport.requests.isEmpty)
    }
    func testQuietRecoveryRemovesPreviousPrompt() {
        enable(); delivery.consume(prompt())
        let id = transport.requests[0].identifier
        var recovery = prompt(); recovery.decision = .quiet; recovery.state = .resolving
        delivery.consume(recovery)
        XCTAssertTrue(transport.removed.contains(id))
    }
    func testDeniedPermissionAndSchedulingFailureAreNotReportedAsDelivery() {
        transport.permitted = false
        delivery.setEnabled(true)
        XCTAssertFalse(delivery.enabled)
        XCTAssertTrue(delivery.status.contains("Permission unavailable"))
        transport.permitted = true; enable(); transport.failAdd = true
        delivery.consume(prompt())
        XCTAssertTrue(delivery.status.contains("Scheduling failed"))
    }
    func testOpenRoutesWithoutWritingTreatmentAndIgnoresOtherCategories() {
        XCTAssertFalse(delivery.handleResponse(identifier: "core.low", action: AttentionNotificationDelivery.openActionID))
        XCTAssertFalse(delivery.openQuickLogger)
        XCTAssertTrue(transport.removed.isEmpty)
        XCTAssertTrue(delivery.handleResponse(identifier: AttentionNotificationDelivery.prefix + "test", action: AttentionNotificationDelivery.openActionID))
        XCTAssertTrue(delivery.openQuickLogger)
        XCTAssertTrue(delivery.status.contains("no treatment recorded"))
    }
    func testNotificationPayloadContainsNoHealthValuesAndActionRequiresUnlock() {
        enable(); delivery.consume(prompt())
        let request = transport.requests[0]
        XCTAssertTrue(request.content.userInfo.isEmpty)
        XCTAssertNil(request.trigger)
        XCTAssertEqual(request.content.categoryIdentifier, AttentionNotificationDelivery.categoryID)
        let action = AttentionNotificationDelivery.category.actions[0]
        XCTAssertTrue(action.options.contains(.foreground))
        XCTAssertTrue(action.options.contains(.authenticationRequired))
        XCTAssertEqual(action.title, "Open")
    }
    func testNonTrialBuildCannotEnableDelivery() {
        let normal = AttentionNotificationDelivery(defaults: defaults, transport: transport, clock: { 100 }, available: false)
        normal.setEnabled(true)
        normal.consume(prompt())
        XCTAssertFalse(normal.enabled)
        XCTAssertTrue(transport.requests.isEmpty)
    }
    func testExplicitSetupNotificationDoesNotEnableLivePromptsOrImplyGlucoseEvent() {
        delivery.sendSetupTest()
        XCTAssertFalse(delivery.enabled)
        XCTAssertEqual(transport.requests.count, 1)
        let request = transport.requests[0]
        XCTAssertEqual(request.content.title, "Attention setup test")
        XCTAssertTrue(request.content.body.contains("no glucose situation"))
        XCTAssertTrue(delivery.shouldPresent(identifier: request.identifier))
        XCTAssertTrue(request.content.userInfo.isEmpty)
        delivery.setEnabled(false)
        XCTAssertFalse(delivery.shouldPresent(identifier: request.identifier))
    }

    // MARK: - M2 reminders

    private func recovered(at: Double) -> AttentionDeliveryObservation {
        .init(at: at, decision: .resolve, state: .resolved, episode: 1, glucoseObservedAt: at, reliable: true)
    }
    /// Delivers one live prompt and returns its identifier.
    private func deliverPrompt() -> String {
        enable(); delivery.consume(prompt())
        return transport.requests.last!.identifier
    }
    private func tapRemind(_ id: String) {
        delivery.handleResponse(identifier: id, action: AttentionNotificationDelivery.remindActionID)
    }
    private var reminderRequests: [UNNotificationRequest] {
        transport.requests.filter { $0.identifier.hasPrefix(AttentionNotificationDelivery.reminderPrefix) }
    }

    func testRemindSchedulesOneShotTenMinuteBackstopAndClearsPrompt() throws {
        let promptID = deliverPrompt()
        tapRemind(promptID)
        let reminder = try XCTUnwrap(reminderRequests.first)
        let trigger = try XCTUnwrap(reminder.trigger as? UNTimeIntervalNotificationTrigger)
        XCTAssertEqual(trigger.timeInterval, 600)
        XCTAssertFalse(trigger.repeats)
        XCTAssertEqual(reminder.content.categoryIdentifier, AttentionNotificationDelivery.reminderCategoryID)
        XCTAssertTrue(transport.removed.contains(promptID))
        XCTAssertTrue(delivery.reminderPending)
        // Generic wording: no glucose, dose or claim of a fresh assessment.
        XCTAssertTrue(reminder.content.body.contains("not a fresh assessment"))
        XCTAssertFalse(reminder.content.body.contains("mg"))
        XCTAssertFalse(delivery.openQuickLogger, "Remind must not open logging or record anything")
    }

    func testPromptAndReminderCategoriesOfferTheRightActions() {
        let prompt = AttentionNotificationDelivery.category
        let remind = prompt.actions.first { $0.identifier == AttentionNotificationDelivery.remindActionID }
        XCTAssertNotNil(remind)
        XCTAssertTrue(remind!.options.isEmpty, "Remind runs in the background and needs no unlock")
        let reminder = AttentionNotificationDelivery.reminderCategory
        XCTAssertEqual(reminder.actions.map(\.identifier), [AttentionNotificationDelivery.openActionID])
    }

    func testStalePromptCannotCreateReminder() {
        let first = deliverPrompt()
        now = 102
        delivery.consume(.init(at: 102, decision: .escalate, state: .active, episode: 1, glucoseObservedAt: 102, reliable: true))
        tapRemind(first) // superseded by the newer prompt
        XCTAssertTrue(reminderRequests.isEmpty)
        XCTAssertFalse(delivery.reminderPending)
    }

    func testSetupTestCannotCreateReminder() {
        enable()
        delivery.sendSetupTest()
        tapRemind(transport.requests.last!.identifier)
        XCTAssertTrue(reminderRequests.isEmpty)
        XCTAssertFalse(delivery.reminderPending)
    }

    func testReminderCannotBeChained() {
        tapRemind(deliverPrompt())
        let reminderID = reminderRequests.first!.identifier
        tapRemind(reminderID)
        XCTAssertEqual(reminderRequests.count, 1)
        XCTAssertFalse(delivery.reminderPending, "A tapped reminder is consumed, never renewed")
    }

    func testPendingReminderSurvivesRestartButExpiredOneIsCleared() {
        tapRemind(deliverPrompt())
        let id = reminderRequests.first!.identifier
        transport.removed.removeAll()
        let restarted = AttentionNotificationDelivery(defaults: defaults, transport: transport, clock: { [unowned self] in self.now }, available: true, runInBackground: { $0({}) })
        XCTAssertTrue(restarted.reminderPending)
        XCTAssertFalse(transport.removed.contains(id), "Restart must not cancel the OS-owned reminder")
        now += 600 + 301
        transport.removed.removeAll()
        let later = AttentionNotificationDelivery(defaults: defaults, transport: transport, clock: { [unowned self] in self.now }, available: true, runInBackground: { $0({}) })
        XCTAssertFalse(later.reminderPending)
        XCTAssertTrue(transport.removed.contains(id))
    }

    func testConvincingRecoveryCancelsReminder() {
        tapRemind(deliverPrompt())
        let id = reminderRequests.first!.identifier
        now = 130; delivery.consume(recovered(at: 130))
        XCTAssertFalse(delivery.reminderPending)
        XCTAssertTrue(transport.removed.contains(id))
        XCTAssertTrue(delivery.status.contains("reminder cancelled"))
    }

    func testTentativeImprovementStaleOrUnreliableDataDoNotCancelReminder() {
        tapRemind(deliverPrompt())
        let id = reminderRequests.first!.identifier
        now = 130
        delivery.consume(.init(at: 130, decision: .quiet, state: .resolving, episode: 1, glucoseObservedAt: 130, reliable: true))
        XCTAssertTrue(delivery.reminderPending, "Tentative improvement does not cancel an explicit reminder")
        delivery.consume(.init(at: 131, decision: .resolve, state: .resolved, episode: 1, glucoseObservedAt: 131, reliable: false))
        XCTAssertTrue(delivery.reminderPending, "Unreliable data is unknown, never recovery")
        now = 131 + 800 // beyond maxGap
        delivery.consume(recovered(at: 131))
        XCTAssertTrue(delivery.reminderPending, "Stale data cannot establish recovery")
        XCTAssertFalse(transport.removed.contains(id))
    }

    func testNewerPromptSupersedesPendingReminder() {
        tapRemind(deliverPrompt())
        let id = reminderRequests.first!.identifier
        now = 140
        delivery.consume(.init(at: 140, decision: .escalate, state: .active, episode: 1, glucoseObservedAt: 140, reliable: true))
        XCTAssertFalse(delivery.reminderPending)
        XCTAssertTrue(transport.removed.contains(id))
        XCTAssertEqual(transport.requests.last?.content.categoryIdentifier, AttentionNotificationDelivery.categoryID)
    }

    func testOptOutCancelsReminder() {
        tapRemind(deliverPrompt())
        let id = reminderRequests.first!.identifier
        delivery.setEnabled(false)
        XCTAssertFalse(delivery.reminderPending)
        XCTAssertTrue(transport.removed.contains(id))
    }

    func testReminderPresentsInForegroundOnlyWhileOwnedAndEnabled() {
        tapRemind(deliverPrompt())
        let id = reminderRequests.first!.identifier
        XCTAssertTrue(delivery.shouldPresent(identifier: id))
        XCTAssertFalse(delivery.shouldPresent(identifier: AttentionNotificationDelivery.reminderPrefix + "unknown"))
        delivery.setEnabled(false)
        XCTAssertFalse(delivery.shouldPresent(identifier: id))
    }

    func testOpeningReminderOpensLoggerRecordsNothingAndClearsIt() {
        tapRemind(deliverPrompt())
        let id = reminderRequests.first!.identifier
        XCTAssertTrue(delivery.handleResponse(identifier: id, action: AttentionNotificationDelivery.openActionID))
        XCTAssertTrue(delivery.openQuickLogger)
        XCTAssertFalse(delivery.reminderPending)
    }

    func testReminderSchedulingFailureIsReportedNotClaimedAsScheduled() {
        let id = deliverPrompt()
        transport.failAdd = true
        tapRemind(id)
        XCTAssertFalse(delivery.reminderPending)
        XCTAssertTrue(delivery.status.contains("could not be scheduled"))
    }
}
