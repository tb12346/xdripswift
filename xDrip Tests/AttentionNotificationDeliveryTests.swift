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
        delivery = AttentionNotificationDelivery(defaults: defaults, transport: transport, clock: { [unowned self] in self.now }, available: true)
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
}
