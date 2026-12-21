import CoreData
import Foundation

// Treatment upload reliability (Attention roadmap M3).
//
// Upstream matched a Nightscout acknowledgement against the *current* local record. Two
// races followed from that:
// - an edit made while the upload was in flight stopped the response matching, so the
//   treatment stayed un-acknowledged and was posted again (a duplicate on Nightscout);
// - a deletion made while the upload was in flight was overwritten by `uploaded = true`,
//   so the DELETE was never sent and the record stayed on Nightscout.
// A POST whose response was lost was also re-posted blindly on the next sync.
//
// The types here compare acknowledgements with what was actually sent, and hold back an
// upload whose outcome is unknown until Nightscout has been asked whether it arrived.

/// The content of one treatment as it was sent to Nightscout.
struct TreatmentSyncFingerprint: Codable, Equatable {
    let dateMilliseconds: Int64
    let treatmentType: Int16
    let value: Double
    let valueSecondary: Double
    let notes: String?

    init(_ entry: TreatmentEntry) {
        dateMilliseconds = entry.date.toMillisecondsAsInt64()
        treatmentType = entry.treatmentType.rawValue
        value = entry.value
        valueSecondary = entry.valueSecondary
        notes = entry.notes
    }

    var date: Date { Date(timeIntervalSince1970: Double(dateMilliseconds) / 1000) }

    /// Same fields as upstream's `TreatmentNSResponse.matchesTreatmentEntry`.
    func matches(_ response: TreatmentNSResponse) -> Bool {
        response.createdAt.toMillisecondsAsInt64() == dateMilliseconds
            && response.eventType.rawValue == treatmentType
            && response.value == value
            && (response.valueSecondary ?? 0) == valueSecondary
            && response.notes == notes
    }
}

/// Uploads that were sent but never confirmed. Persisted so a restart cannot turn an
/// unknown outcome into a blind second POST.
final class TreatmentUploadLedger {
    static let defaultsKey = "treatmentUploadLedger.v1"

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// A temporary object ID changes on save, so it cannot identify the record later.
    static func key(for entry: TreatmentEntry) -> String? {
        guard !entry.objectID.isTemporaryID else { return nil }
        return entry.objectID.uriRepresentation().absoluteString
    }

    private var records: [String: TreatmentSyncFingerprint] {
        get {
            guard let data = defaults.data(forKey: Self.defaultsKey),
                  let decoded = try? JSONDecoder().decode([String: TreatmentSyncFingerprint].self, from: data) else {
                return [:]
            }
            return decoded
        }
        set {
            if newValue.isEmpty {
                defaults.removeObject(forKey: Self.defaultsKey)
            } else if let data = try? JSONEncoder().encode(newValue) {
                defaults.set(data, forKey: Self.defaultsKey)
            }
        }
    }

    /// Records the content about to be posted and returns it.
    @discardableResult
    func recordSending(_ entry: TreatmentEntry) -> TreatmentSyncFingerprint {
        let fingerprint = TreatmentSyncFingerprint(entry)
        if let key = Self.key(for: entry) {
            records[key] = fingerprint
        }
        return fingerprint
    }

    func sentFingerprint(for entry: TreatmentEntry) -> TreatmentSyncFingerprint? {
        Self.key(for: entry).flatMap { records[$0] }
    }

    func isUnconfirmed(_ entry: TreatmentEntry) -> Bool {
        sentFingerprint(for: entry) != nil
    }

    func clear(_ entry: TreatmentEntry) {
        guard let key = Self.key(for: entry) else { return }
        records[key] = nil
    }

    var count: Int { records.count }
}

enum TreatmentSyncReconciler {
    /// Adopts Nightscout IDs for treatments that were created there.
    ///
    /// Each local record is matched with the content that was sent (`sent`, then the
    /// ledger, then its current content). It is marked uploaded only if it is unchanged
    /// since then; an edited record keeps `uploaded == false` so it is sent as an update,
    /// and a deleted record keeps it so the deletion is sent with the adopted ID.
    @discardableResult
    static func adoptCreated(
        _ entries: [TreatmentEntry],
        responses: [TreatmentNSResponse],
        ledger: TreatmentUploadLedger,
        sent: [NSManagedObjectID: TreatmentSyncFingerprint] = [:]
    ) -> Int {
        // A server record already owned by a local treatment must not be claimed twice.
        // IDs are compared whole: the parser suffixes them ("-insulin", "-carbs") per type.
        var claimed = Set(entries.map(\.id).filter { $0 != TreatmentEntry.EmptyId })
        var adopted = 0

        for entry in entries where entry.id == TreatmentEntry.EmptyId && !entry.uploaded {
            let fingerprint = sent[entry.objectID] ?? ledger.sentFingerprint(for: entry) ?? TreatmentSyncFingerprint(entry)
            guard let response = responses.first(where: { !claimed.contains($0.id) && fingerprint.matches($0) }) else {
                continue
            }
            claimed.insert(response.id)
            entry.id = response.id
            entry.uploaded = !entry.treatmentdeleted && TreatmentSyncFingerprint(entry) == fingerprint
            ledger.clear(entry)
            adopted += 1
        }

        return adopted
    }

    /// A successful PUT only covers the content it carried.
    static func acknowledgeUpdate(_ entry: TreatmentEntry, sent: TreatmentSyncFingerprint) {
        if !entry.treatmentdeleted && TreatmentSyncFingerprint(entry) == sent {
            entry.uploaded = true
        }
    }

    enum LookupOutcome: Equatable {
        case adopted
        case absent
    }

    /// Applies a successful Nightscout lookup for one unconfirmed upload.
    ///
    /// Only call this with a response that really came back from the server. A failed
    /// lookup must leave the record unconfirmed, so it is neither posted again nor dropped.
    static func resolveUnconfirmed(_ entry: TreatmentEntry, lookup responses: [TreatmentNSResponse], ledger: TreatmentUploadLedger) -> LookupOutcome {
        if adoptCreated([entry], responses: responses, ledger: ledger) == 1 {
            return .adopted
        }
        // Nightscout confirmed it never received the record: it may be posted again.
        ledger.clear(entry)
        if entry.treatmentdeleted {
            // Deleted before it ever reached Nightscout, so there is nothing to delete.
            entry.uploaded = true
        }
        return .absent
    }

    /// Local treatments that still have to reach Nightscout.
    static func pendingCount(_ entries: [TreatmentEntry], ledger: TreatmentUploadLedger) -> Int {
        entries.filter { entry in
            guard !entry.uploaded else { return false }
            // Deleted before it was ever sent: nothing is owed to Nightscout.
            if entry.treatmentdeleted && entry.id == TreatmentEntry.EmptyId && !ledger.isUnconfirmed(entry) {
                return false
            }
            return true
        }.count
    }
}

/// Outcome of the most recent treatment write to Nightscout (POST or PUT).
struct TreatmentSyncHealth {
    private static let successKey = "treatmentSyncHealth.lastSuccess.v1"
    private static let failureKey = "treatmentSyncHealth.lastFailure.v1"
    private static let deniedKey = "treatmentSyncHealth.lastFailureDenied.v1"

    let lastSuccess: Date?
    let lastFailure: Date?
    let lastFailureWasWriteDenied: Bool

    static func load(defaults: UserDefaults = .standard) -> TreatmentSyncHealth {
        TreatmentSyncHealth(
            lastSuccess: defaults.object(forKey: successKey) as? Date,
            lastFailure: defaults.object(forKey: failureKey) as? Date,
            lastFailureWasWriteDenied: defaults.bool(forKey: deniedKey)
        )
    }

    /// `statusCode` is nil when the request failed before an HTTP response arrived.
    static func record(statusCode: Int?, at date: Date = Date(), defaults: UserDefaults = .standard) {
        if let statusCode, (200 ... 299).contains(statusCode) {
            defaults.set(date, forKey: successKey)
        } else {
            defaults.set(date, forKey: failureKey)
            defaults.set(statusCode == 401 || statusCode == 403, forKey: deniedKey)
        }
    }
}

/// One honest line about whether logged treatments have reached Nightscout.
enum TreatmentSyncStatus: Equatable {
    case nightscoutOff
    case nothingWaiting
    case sent
    case waiting(Int)
    case retrying(Int)
    case writeDenied(Int)

    static func resolve(nightscoutEnabled: Bool, pending: Int, health: TreatmentSyncHealth) -> TreatmentSyncStatus {
        guard nightscoutEnabled else { return .nightscoutOff }
        guard pending > 0 else { return health.lastSuccess == nil ? .nothingWaiting : .sent }

        let failedLast: Bool
        switch (health.lastFailure, health.lastSuccess) {
        case let (failure?, success?): failedLast = failure > success
        case (.some, nil): failedLast = true
        default: failedLast = false
        }

        guard failedLast else { return .waiting(pending) }
        return health.lastFailureWasWriteDenied ? .writeDenied(pending) : .retrying(pending)
    }

    static func current(coreDataManager: CoreDataManager, defaults: UserDefaults = .standard) -> TreatmentSyncStatus {
        let entries = TreatmentEntryAccessor(coreDataManager: coreDataManager).getLatestTreatments(limit: ConstantsNightscout.maxTreatmentsToUpload)
        let pending = TreatmentSyncReconciler.pendingCount(entries, ledger: TreatmentUploadLedger(defaults: defaults))
        return resolve(nightscoutEnabled: defaults.nightscoutEnabled && defaults.nightscoutUrl != nil, pending: pending, health: .load(defaults: defaults))
    }

    var message: String {
        switch self {
        case .nightscoutOff:
            return "Saved on this phone. Nightscout upload is off, so treatments are not sent."
        case .nothingWaiting:
            return "Saved on this phone. No treatments are waiting for Nightscout."
        case .sent:
            return "Saved on this phone and confirmed by Nightscout."
        case let .waiting(count):
            return "Saved on this phone. \(Self.treatments(count)) waiting to send to Nightscout."
        case let .retrying(count):
            return "Saved on this phone. The last Nightscout attempt failed and will be retried; \(Self.treatments(count)) waiting."
        case let .writeDenied(count):
            return "Saved on this phone, not on Nightscout: it refused the write. The token needs write access. \(Self.treatments(count)) waiting."
        }
    }

    var isProblem: Bool {
        switch self {
        case .retrying, .writeDenied: return true
        default: return false
        }
    }

    private static func treatments(_ count: Int) -> String {
        count == 1 ? "1 treatment" : "\(count) treatments"
    }
}
