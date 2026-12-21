import CoreData
import XCTest
@testable import xdrip

/// Create/edit/undo/retry/de-duplication against an in-memory Nightscout (roadmap M3).
///
/// `FakeNightscout` stores what is posted and answers in Nightscout's JSON shape, so the
/// real upload dictionary and the real response parser are exercised. `SyncClient` follows
/// the order the sync manager uses: record what is sent, then adopt the acknowledgement.
final class TreatmentSyncReliabilityTests: XCTestCase {
    private var coreDataManager: CoreDataManager!
    private var defaults: UserDefaults!
    private var suiteName: String!
    private var ledger: TreatmentUploadLedger!
    private var server: FakeNightscout!
    private var client: SyncClient!

    override func setUp() {
        super.setUp()
        coreDataManager = CoreDataManager(inMemoryModelName: ConstantsCoreData.modelName)
        suiteName = "TreatmentSyncReliabilityTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        ledger = TreatmentUploadLedger(defaults: defaults)
        server = FakeNightscout()
        client = SyncClient(ledger: ledger, server: server)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        coreDataManager = nil
        super.tearDown()
    }

    // MARK: - Create

    func testSavedTreatmentGetsAPermanentIDSoItCanBeTracked() throws {
        let entry = makeBolus(2)
        XCTAssertFalse(entry.objectID.isTemporaryID)
        XCTAssertNotNil(TreatmentUploadLedger.key(for: entry))
    }

    func testAcknowledgedCreateAdoptsServerIDAndClearsLedger() {
        let entry = makeBolus(2)
        client.post([entry])

        XCTAssertEqual(server.records.count, 1)
        XCTAssertEqual(serverID(of: entry), server.records[0]["_id"] as? String)
        XCTAssertTrue(entry.uploaded)
        XCTAssertFalse(ledger.isUnconfirmed(entry))
    }

    func testTwoIdenticalTreatmentsDoNotClaimTheSameServerRecord() {
        let date = wholeSecond(minutesAgo: 5)
        let first = makeBolus(2, at: date)
        let second = makeBolus(2, at: date)
        client.post([first, second])

        XCTAssertEqual(server.records.count, 2)
        XCTAssertNotEqual(first.id, second.id)
        XCTAssertTrue(first.uploaded && second.uploaded)
    }

    // MARK: - Edit while the upload is in flight

    func testEditDuringUploadKeepsServerIDAndQueuesAnUpdateInsteadOfADuplicate() throws {
        let entry = makeBolus(2)
        client.post([entry]) { self.edit(entry, value: 3) }

        // Upstream matched the edited record and found nothing, so it posted it again.
        let response = try XCTUnwrap(server.responses().first)
        XCTAssertFalse(response.matchesTreatmentEntry(entry))

        XCTAssertEqual(server.records.count, 1)
        XCTAssertNotEqual(entry.id, TreatmentEntry.EmptyId)
        XCTAssertFalse(entry.uploaded, "the edit still has to be sent")
        XCTAssertTrue(client.needsUpdate(entry))
        XCTAssertFalse(client.needsCreate(entry))

        client.put(entry)
        XCTAssertTrue(entry.uploaded)
        XCTAssertEqual(server.records.count, 1)
        XCTAssertEqual(server.records[0]["insulin"] as? Double, 3)
    }

    func testEditDuringUpdateKeepsTheLaterEditPending() {
        let entry = makeBolus(2)
        client.post([entry])
        edit(entry, value: 3)

        client.put(entry) { self.edit(entry, value: 4) }

        XCTAssertFalse(entry.uploaded, "the second edit must still be sent")
        client.put(entry)
        XCTAssertTrue(entry.uploaded)
        XCTAssertEqual(server.records[0]["insulin"] as? Double, 4)
    }

    // MARK: - Undo while the upload is in flight

    func testUndoDuringUploadKeepsServerIDSoTheDeletionIsSent() {
        let entry = makeBolus(2)
        client.post([entry]) { self.undo(entry) }

        XCTAssertNotEqual(entry.id, TreatmentEntry.EmptyId)
        XCTAssertFalse(entry.uploaded, "upstream marked this uploaded, so the DELETE was never sent")
        XCTAssertTrue(client.needsDelete(entry))

        client.delete(entry)
        XCTAssertTrue(server.records.isEmpty)
    }

    func testUndoBeforeReachingNightscoutOwesNothing() {
        let entry = makeBolus(2)
        undo(entry)
        XCTAssertEqual(TreatmentSyncReconciler.pendingCount([entry], ledger: ledger), 0)
    }

    // MARK: - Lost responses and retries

    func testLostResponseHoldsTheRecordBackFromABlindRetry() {
        let entry = makeBolus(2)
        client.post([entry], responseLost: true)

        XCTAssertEqual(server.records.count, 1)
        XCTAssertTrue(ledger.isUnconfirmed(entry))
        XCTAssertFalse(client.needsCreate(entry), "an unknown outcome is not posted again")
        XCTAssertEqual(TreatmentSyncReconciler.pendingCount([entry], ledger: ledger), 1)
    }

    func testLookupAfterLostResponseAdoptsTheExistingRecordWithoutASecondPost() {
        let entry = makeBolus(2)
        client.post([entry], responseLost: true)

        XCTAssertEqual(client.lookup(entry), .adopted)
        XCTAssertEqual(server.records.count, 1)
        XCTAssertEqual(serverID(of: entry), server.records[0]["_id"] as? String)
        XCTAssertTrue(entry.uploaded)
        XCTAssertFalse(ledger.isUnconfirmed(entry))
    }

    func testEditAfterLostResponseIsMatchedBySentContentThenUpdated() {
        let entry = makeBolus(2)
        client.post([entry], responseLost: true)
        edit(entry, value: 5)

        XCTAssertEqual(client.lookup(entry), .adopted)
        XCTAssertFalse(entry.uploaded)
        client.put(entry)
        XCTAssertEqual(server.records.count, 1)
        XCTAssertEqual(server.records[0]["insulin"] as? Double, 5)
    }

    func testUndoAfterLostResponseFindsTheRecordAndDeletesIt() {
        let entry = makeBolus(2)
        client.post([entry], responseLost: true)
        undo(entry)

        XCTAssertEqual(client.lookup(entry), .adopted)
        XCTAssertTrue(client.needsDelete(entry))
        client.delete(entry)
        XCTAssertTrue(server.records.isEmpty)
    }

    func testLookupConfirmingAbsenceAllowsOneRetry() {
        let entry = makeBolus(2)
        client.post([entry], requestLost: true)
        XCTAssertTrue(server.records.isEmpty)

        XCTAssertEqual(client.lookup(entry), .absent)
        XCTAssertFalse(ledger.isUnconfirmed(entry))
        XCTAssertTrue(client.needsCreate(entry))

        client.post([entry])
        XCTAssertEqual(server.records.count, 1)
        XCTAssertTrue(entry.uploaded)
    }

    func testUndoneTreatmentThatNeverArrivedNeedsNoDeletion() {
        let entry = makeBolus(2)
        client.post([entry], requestLost: true)
        undo(entry)

        XCTAssertEqual(client.lookup(entry), .absent)
        XCTAssertTrue(entry.uploaded)
        XCTAssertEqual(TreatmentSyncReconciler.pendingCount([entry], ledger: ledger), 0)
    }

    func testUnconfirmedUploadSurvivesARestart() {
        let entry = makeBolus(2)
        client.post([entry], responseLost: true)

        let afterRestart = TreatmentUploadLedger(defaults: defaults)
        XCTAssertTrue(afterRestart.isUnconfirmed(entry))
        XCTAssertEqual(afterRestart.sentFingerprint(for: entry), TreatmentSyncFingerprint(entry))
    }

    func testUnsavedTreatmentIsNotPersistedInTheLedger() {
        let entry = TreatmentEntry(date: wholeSecond(minutesAgo: 1), value: 1, treatmentType: .Insulin, nightscoutEventType: nil, enteredBy: "Test", nsManagedObjectContext: coreDataManager.mainManagedObjectContext)
        XCTAssertTrue(entry.objectID.isTemporaryID)
        ledger.recordSending(entry)
        XCTAssertEqual(ledger.count, 0)
    }

    // MARK: - Status line

    func testStatusWhenNightscoutIsOff() {
        XCTAssertEqual(TreatmentSyncStatus.resolve(nightscoutEnabled: false, pending: 3, health: health()), .nightscoutOff)
    }

    func testStatusSentAndNothingWaiting() {
        XCTAssertEqual(TreatmentSyncStatus.resolve(nightscoutEnabled: true, pending: 0, health: health()), .nothingWaiting)
        XCTAssertEqual(TreatmentSyncStatus.resolve(nightscoutEnabled: true, pending: 0, health: health(success: 10)), .sent)
    }

    func testStatusWaitingRetryingAndWriteDenied() {
        XCTAssertEqual(TreatmentSyncStatus.resolve(nightscoutEnabled: true, pending: 2, health: health(success: 10)), .waiting(2))
        XCTAssertEqual(TreatmentSyncStatus.resolve(nightscoutEnabled: true, pending: 1, health: health(success: 10, failure: 20)), .retrying(1))
        XCTAssertEqual(TreatmentSyncStatus.resolve(nightscoutEnabled: true, pending: 1, health: health(failure: 20, denied: true)), .writeDenied(1))
        // A later success means the earlier refusal is no longer current.
        XCTAssertEqual(TreatmentSyncStatus.resolve(nightscoutEnabled: true, pending: 1, health: health(success: 30, failure: 20, denied: true)), .waiting(1))
    }

    func testHealthRecordsReadOnlyTokenAsWriteDenied() {
        TreatmentSyncHealth.record(statusCode: 401, at: Date(timeIntervalSince1970: 100), defaults: defaults)
        var health = TreatmentSyncHealth.load(defaults: defaults)
        XCTAssertTrue(health.lastFailureWasWriteDenied)
        XCTAssertNil(health.lastSuccess)

        TreatmentSyncHealth.record(statusCode: nil, at: Date(timeIntervalSince1970: 200), defaults: defaults)
        health = TreatmentSyncHealth.load(defaults: defaults)
        XCTAssertFalse(health.lastFailureWasWriteDenied, "a network failure is not a refusal")

        TreatmentSyncHealth.record(statusCode: 200, at: Date(timeIntervalSince1970: 300), defaults: defaults)
        XCTAssertEqual(TreatmentSyncHealth.load(defaults: defaults).lastSuccess, Date(timeIntervalSince1970: 300))
    }

    func testStatusMessagesNeverMentionDosesOrGlucose() {
        let states: [TreatmentSyncStatus] = [.nightscoutOff, .nothingWaiting, .sent, .waiting(2), .retrying(1), .writeDenied(1)]
        for state in states {
            let message = state.message.lowercased()
            XCTAssertTrue(message.contains("saved on this phone"), message)
            XCTAssertFalse(message.contains("mg/dl") || message.contains("mmol") || message.contains("take"), message)
        }
    }

    // MARK: - Quick logger regression

    @MainActor func testQuickLogLongInsulinNeedsANameToSave() {
        let writer = TreatmentEditorViewModel(coreDataManager: coreDataManager, treatmentToEdit: nil)
        writer.selectedType = .BasalInjection
        writer.selectedDate = wholeSecond(minutesAgo: 1)
        writer.enteredValue = "12"
        writer.enteredInsulinDescription = ""
        XCTAssertFalse(writer.canSaveTreatment, "upstream basal injections need the insulin name")
        writer.enteredInsulinDescription = "Tresiba"
        XCTAssertTrue(writer.canSaveTreatment)
    }

    // MARK: - Helpers

    /// Local IDs carry a per-type suffix, e.g. "<server id>-insulin".
    private func serverID(of entry: TreatmentEntry) -> String {
        String(entry.id.split(separator: "-")[0])
    }

    private func wholeSecond(minutesAgo: Double) -> Date {
        Date(timeIntervalSince1970: (Date().timeIntervalSince1970 - minutesAgo * 60).rounded(.down))
    }

    private func makeBolus(_ units: Double, at date: Date? = nil) -> TreatmentEntry {
        let entry = TreatmentEntry(date: date ?? wholeSecond(minutesAgo: 5), value: units, treatmentType: .Insulin, nightscoutEventType: nil, enteredBy: "Test", nsManagedObjectContext: coreDataManager.mainManagedObjectContext)
        XCTAssertTrue(coreDataManager.saveChanges())
        return entry
    }

    /// What the treatment editor does on an edit.
    private func edit(_ entry: TreatmentEntry, value: Double) {
        entry.value = value
        entry.uploaded = false
    }

    /// What the treatment editor does on a delete.
    private func undo(_ entry: TreatmentEntry) {
        entry.treatmentdeleted = true
        entry.uploaded = false
    }

    private func health(success: TimeInterval? = nil, failure: TimeInterval? = nil, denied: Bool = false) -> TreatmentSyncHealth {
        TreatmentSyncHealth(
            lastSuccess: success.map(Date.init(timeIntervalSince1970:)),
            lastFailure: failure.map(Date.init(timeIntervalSince1970:)),
            lastFailureWasWriteDenied: denied
        )
    }
}

/// The sync manager's treatment steps, in the same order, against `FakeNightscout`.
private struct SyncClient {
    let ledger: TreatmentUploadLedger
    let server: FakeNightscout

    /// - `inFlight` runs after the server applied the POST and before the response arrives.
    /// - `responseLost`: the server applied it but the app never got the reply.
    /// - `requestLost`: the request never reached the server.
    func post(_ entries: [TreatmentEntry], responseLost: Bool = false, requestLost: Bool = false, inFlight: () -> Void = {}) {
        let sent = Dictionary(entries.map { ($0.objectID, ledger.recordSending($0)) }, uniquingKeysWith: { first, _ in first })
        guard !requestLost else { return }
        let reply = server.post(entries.map { $0.dictionaryRepresentationForNightscoutUpload() })
        inFlight()
        guard !responseLost else { return }
        TreatmentSyncReconciler.adoptCreated(entries, responses: FakeNightscout.parse(reply), ledger: ledger, sent: sent)
    }

    func put(_ entry: TreatmentEntry, inFlight: () -> Void = {}) {
        let sent = TreatmentSyncFingerprint(entry)
        server.put(entry.dictionaryRepresentationForNightscoutUpload())
        inFlight()
        TreatmentSyncReconciler.acknowledgeUpdate(entry, sent: sent)
    }

    func delete(_ entry: TreatmentEntry) {
        server.delete(id: entry.id)
        entry.uploaded = true
    }

    func lookup(_ entry: TreatmentEntry) -> TreatmentSyncReconciler.LookupOutcome? {
        guard let sent = ledger.sentFingerprint(for: entry) else { return nil }
        return TreatmentSyncReconciler.resolveUnconfirmed(entry, lookup: FakeNightscout.parse(server.find(around: sent.date)), ledger: ledger)
    }

    // The sync manager's selection filters.
    func needsCreate(_ entry: TreatmentEntry) -> Bool {
        entry.id == TreatmentEntry.EmptyId && !entry.uploaded && !entry.treatmentdeleted && !ledger.isUnconfirmed(entry)
    }

    func needsUpdate(_ entry: TreatmentEntry) -> Bool {
        entry.id != TreatmentEntry.EmptyId && !entry.uploaded && !entry.treatmentdeleted
    }

    func needsDelete(_ entry: TreatmentEntry) -> Bool {
        entry.treatmentdeleted && !entry.uploaded && entry.id != TreatmentEntry.EmptyId
    }
}

/// A minimal in-memory Nightscout treatments collection.
private final class FakeNightscout {
    private(set) var records: [[String: Any]] = []
    private var nextID = 1

    /// Stores each treatment with a new `_id` and returns them, like `POST /api/v1/treatments`.
    func post(_ bodies: [[String: Any]]) -> Data {
        var created: [[String: Any]] = []
        for var body in bodies {
            body["_id"] = String(format: "%024x", nextID)
            nextID += 1
            body["created_at"] = body["eventTime"]
            records.append(body)
            created.append(body)
        }
        return try! JSONSerialization.data(withJSONObject: created)
    }

    func put(_ body: [String: Any]) {
        // Upstream puts the ID in the body as a Substring.
        guard let id = body["_id"].map({ "\($0)" }), let index = records.firstIndex(where: { $0["_id"] as? String == id }) else { return }
        var updated = body
        updated["_id"] = id
        updated["created_at"] = body["eventTime"]
        records[index] = updated
    }

    func delete(id: String) {
        let serverID = id.split(separator: "-").first.map(String.init) ?? id
        records.removeAll { $0["_id"] as? String == serverID }
    }

    /// Records within a second of `date`, like the sync manager's created_at range lookup.
    func find(around date: Date) -> Data {
        let matches = records.filter { record in
            guard let string = record["created_at"] as? String, let created = Date.fromISOString(string) else { return false }
            return abs(created.timeIntervalSince(date)) <= 1
        }
        return try! JSONSerialization.data(withJSONObject: matches)
    }

    func responses() -> [TreatmentNSResponse] {
        Self.parse(try! JSONSerialization.data(withJSONObject: records))
    }

    static func parse(_ data: Data) -> [TreatmentNSResponse] {
        (try? TreatmentNSResponse.arrayFromData(data)) ?? []
    }
}
