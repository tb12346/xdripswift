import Foundation
import Combine
import UserNotifications
import AttentionReplayCore

/// App-side delivery facts. Contains no dose, raw context or health text for notifications.
struct AttentionDeliveryObservation {
    var at: Double
    var decision: Decision
    var state: EpisodeState?
    var episode: Int?
    var glucoseObservedAt: Double?
    var reliable: Bool

    func isCurrent(at now: Double) -> Bool {
        guard reliable, at.isFinite, now.isFinite, at <= now,
              now - at <= Policy.reassessmentCandidates[0].maxGap,
              let observed = glucoseObservedAt, observed.isFinite, observed <= now,
              now - observed <= Policy.reassessmentCandidates[0].maxGap else { return false }
        return state == .active && episode != nil
    }
}

protocol AttentionNotificationTransport {
    func requestPermission(_ completion: @escaping (Bool) -> Void)
    func checkPermission(_ completion: @escaping (Bool) -> Void)
    func add(_ request: UNNotificationRequest, completion: @escaping (Error?) -> Void)
    func remove(_ identifiers: [String])
}

private struct SystemAttentionNotificationTransport: AttentionNotificationTransport {
    let center = UNUserNotificationCenter.current()
    func requestPermission(_ completion: @escaping (Bool) -> Void) {
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            DispatchQueue.main.async { completion(granted) }
        }
    }
    func checkPermission(_ completion: @escaping (Bool) -> Void) {
        center.getNotificationSettings { settings in
            let allowed = settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional
            DispatchQueue.main.async { completion(allowed) }
        }
    }
    func add(_ request: UNNotificationRequest, completion: @escaping (Error?) -> Void) {
        center.add(request) { error in DispatchQueue.main.async { completion(error) } }
    }
    func remove(_ identifiers: [String]) {
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
        center.removeDeliveredNotifications(withIdentifiers: identifiers)
    }
}

/// Main-queue owner of optional Attention delivery. Does not own the notification
/// delegate, core alerts, sensor settings, treatments, engine policy or upload paths.
final class AttentionNotificationDelivery: ObservableObject {
    static let shared = AttentionNotificationDelivery()
    static let prefix = "com.diabetesattention.trial.prompt."
    static let categoryID = "com.diabetesattention.trial.category.v1"
    static let openActionID = "com.diabetesattention.trial.open.v1"
    static let setupPrefix = prefix + "setup."
    static var category: UNNotificationCategory {
        UNNotificationCategory(identifier: categoryID,
            actions: [UNNotificationAction(identifier: openActionID, title: "Open", options: [.foreground, .authenticationRequired])],
            intentIdentifiers: [], options: [])
    }
    static var availableInBuild: Bool {
        #if ATTENTION_TRIAL
        return true
        #else
        return false
        #endif
    }

    @Published private(set) var enabled: Bool
    @Published private(set) var status = "Attention notifications off"
    @Published var openQuickLogger = false
    private let defaults: UserDefaults
    private let transport: AttentionNotificationTransport
    private let clock: () -> Double
    private let available: Bool
    private var generation = 0
    private var preferenceGeneration = 0
    private var latest: AttentionDeliveryObservation?
    private var enabledAfter: Double
    private var lastAttempt: Double
    private var currentID: String?
    private let enabledKey = "attentionDelivery.enabled.v1"
    private let enabledAfterKey = "attentionDelivery.enabledAfter.v1"
    private let attemptKey = "attentionDelivery.attempt.v1"
    private let identifierKey = "attentionDelivery.identifier.v1"

    init(defaults: UserDefaults = .standard,
         transport: AttentionNotificationTransport? = nil,
         clock: @escaping () -> Double = { Date().timeIntervalSince1970 },
         available: Bool = AttentionNotificationDelivery.availableInBuild) {
        self.defaults = defaults
        self.transport = transport ?? SystemAttentionNotificationTransport()
        self.clock = clock
        self.available = available
        enabled = available && defaults.bool(forKey: enabledKey)
        enabledAfter = defaults.double(forKey: enabledAfterKey)
        lastAttempt = defaults.object(forKey: attemptKey) as? Double ?? -Double.infinity
        currentID = defaults.string(forKey: identifierKey)
        // Remove a previous session's possibly obsolete banner; never replay it.
        cancelCurrent()
        status = enabled ? "On · waiting for a new live decision" : "Attention notifications off"
    }

    func setEnabled(_ value: Bool) {
        generation += 1
        preferenceGeneration += 1
        let requestGeneration = preferenceGeneration
        cancelCurrent()
        if !value || !available {
            enabled = false
            defaults.set(false, forKey: enabledKey)
            status = "Attention notifications off"
            return
        }
        status = "Requesting notification permission…"
        transport.requestPermission { [weak self] granted in
            guard let self, self.preferenceGeneration == requestGeneration else { return }
            self.enabled = granted
            self.defaults.set(granted, forKey: self.enabledKey)
            if granted {
                self.enabledAfter = self.clock()
                self.defaults.set(self.enabledAfter, forKey: self.enabledAfterKey)
            }
            self.status = granted ? "On · waiting for a new live decision" : "Permission unavailable. Enable notifications in iPhone Settings, then try again."
        }
    }

    func consume(_ observation: AttentionDeliveryObservation) {
        latest = observation
        guard enabled else { return }
        generation += 1
        guard observation.isCurrent(at: clock()) else {
            cancelCurrent()
            status = "On · no current eligible episode; previous Attention prompt cleared"
            return
        }
        guard observation.decision.isPrompt, observation.at > enabledAfter, observation.at > lastAttempt else { return }
        let token = generation
        // Reserve before async work, so crashes or repeated callbacks cannot send
        // the same decision twice. A failed attempt is shown, never called delivered.
        lastAttempt = observation.at
        defaults.set(lastAttempt, forKey: attemptKey)
        cancelCurrent()
        let identifier = Self.prefix + UUID().uuidString
        currentID = identifier
        defaults.set(identifier, forKey: identifierKey)
        status = "Checking notification permission…"
        transport.checkPermission { [weak self] permitted in
            guard let self else { return }
            guard self.isStillEligible(token: token) else { self.removeAttempt(identifier); return }
            guard permitted else {
                self.removeAttempt(identifier)
                self.status = "Permission unavailable · no Attention notification scheduled"
                return
            }
            let content = UNMutableNotificationContent()
            content.title = observation.decision == .escalate ? "Attention: review the latest situation" : "Attention: check your glucose situation"
            content.body = "Open to review the latest readings and anything you want to log. This is an experimental Attention prompt."
            content.categoryIdentifier = Self.categoryID
            content.sound = .default
            // No glucose, dose, context, episode timestamps or inferred action in OS payload.
            let request = UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
            self.transport.add(request) { [weak self] error in
                guard let self else { return }
                guard self.isStillEligible(token: token) else { self.removeAttempt(identifier); return }
                if error != nil {
                    self.removeAttempt(identifier)
                    self.status = "Scheduling failed · no delivery confirmed; a new engine decision can try again"
                } else {
                    self.status = "Submitted to iOS · display or response not yet confirmed"
                }
            }
        }
    }

    private func isStillEligible(token: Int) -> Bool {
        enabled && generation == token && latest?.isCurrent(at: clock()) == true
    }

    /// Explicit setup action only: exercises real iOS delivery without inventing
    /// a glucose episode, changing opt-in or writing any health event.
    func sendSetupTest() {
        guard available else { return }
        generation += 1
        let token = generation
        cancelCurrent()
        transport.requestPermission { [weak self] permitted in
            guard let self, self.generation == token else { return }
            guard permitted else { self.status = "Test blocked by notification permission"; return }
            let id = Self.setupPrefix + UUID().uuidString
            self.currentID = id
            self.defaults.set(id, forKey: self.identifierKey)
            let content = UNMutableNotificationContent()
            content.title = "Attention setup test"
            content.body = "Test only — no glucose situation was detected. Open checks the quick-logging route without recording anything."
            content.categoryIdentifier = Self.categoryID
            content.sound = .default
            self.transport.add(UNNotificationRequest(identifier: id, content: content, trigger: nil)) { [weak self] error in
                guard let self else { return }
                guard self.generation == token else { self.removeAttempt(id); return }
                if error != nil { self.removeAttempt(id) }
                self.status = error == nil ? "Setup test submitted to iOS · live opt-in unchanged" : "Setup test could not be scheduled"
            }
        }
    }

    func owns(_ identifier: String) -> Bool { identifier.hasPrefix(Self.prefix) }

    @discardableResult
    func handleResponse(identifier: String, action: String) -> Bool {
        guard owns(identifier) else { return false }
        removeAttempt(identifier)
        if action == Self.openActionID || action == UNNotificationDefaultActionIdentifier {
            openQuickLogger = true
            status = "Opened logging · no treatment recorded by this action"
        }
        return true
    }

    func shouldPresent(identifier: String) -> Bool {
        guard owns(identifier), identifier == currentID else { return false }
        return identifier.hasPrefix(Self.setupPrefix) || (enabled && latest?.isCurrent(at: clock()) == true)
    }

    private func removeAttempt(_ identifier: String) {
        guard owns(identifier) else { return }
        transport.remove([identifier])
        if currentID == identifier {
            currentID = nil
            defaults.removeObject(forKey: identifierKey)
        }
    }

    private func cancelCurrent() {
        if let currentID { removeAttempt(currentID) }
    }
}
