import Foundation
import Combine
import UserNotifications
import UIKit
import AttentionPolicyV2Core

/// App-side delivery facts. Contains no dose, raw context or health text for notifications.
struct AttentionDeliveryObservation {
    var at: Double
    var decision: Decision
    var state: EpisodeState?
    var episode: Int?
    var glucoseObservedAt: Double?
    var reliable: Bool

    /// Reliable, finite and recent enough to say something about now. Says nothing
    /// about whether an episode is active; stale or unreliable data is *unknown*.
    func isFresh(at now: Double) -> Bool {
        guard reliable, at.isFinite, now.isFinite, at <= now,
              now - at <= AttentionShadowRuntime.promptPolicy.maxGap,
              let observed = glucoseObservedAt, observed.isFinite, observed <= now,
              now - observed <= AttentionShadowRuntime.promptPolicy.maxGap else { return false }
        return true
    }

    func isCurrent(at now: Double) -> Bool {
        isFresh(at: now) && state == .active && episode != nil
    }

    /// Fresh evidence of convincing recovery: resolved, resolve decision or no episode.
    /// Tentative improvement (`.resolving`) is deliberately not recovery.
    func showsConvincingRecovery(at now: Double) -> Bool {
        isFresh(at: now) && (state == .resolved || decision == .resolve || episode == nil)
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
    static let reminderPrefix = prefix + "reminder."
    static let reminderCategoryID = "com.diabetesattention.trial.category.reminder.v1"
    static let remindActionID = "com.diabetesattention.trial.remind.v1"
    static let setupCategoryID = "com.diabetesattention.trial.category.setup.v1"
    /// Explicit user choice, not a clinical threshold. Reminders are one-shot.
    static let reminderInterval: TimeInterval = 10 * 60
    private static let reminderExpiryGrace: TimeInterval = 5 * 60
    static var category: UNNotificationCategory {
        UNNotificationCategory(identifier: categoryID,
            actions: [UNNotificationAction(identifier: openActionID, title: "Open", options: [.foreground, .authenticationRequired]),
                      // Runs in the background: it only schedules a reminder and records nothing.
                      UNNotificationAction(identifier: remindActionID, title: "Remind in 10 min", options: [])],
            // Custom dismiss lets the daily review tell "swiped away" from "never answered".
            intentIdentifiers: [], options: [.customDismissAction])
    }
    /// Reminders offer Open only, so a reminder cannot be chained into endless snoozing.
    static var reminderCategory: UNNotificationCategory {
        UNNotificationCategory(identifier: reminderCategoryID,
            actions: [UNNotificationAction(identifier: openActionID, title: "Open", options: [.foreground, .authenticationRequired])],
            intentIdentifiers: [], options: [.customDismissAction])
    }
    /// A setup test cannot create a reminder, so it offers Open only rather than a button that does nothing.
    static var setupCategory: UNNotificationCategory {
        UNNotificationCategory(identifier: setupCategoryID,
            actions: [UNNotificationAction(identifier: openActionID, title: "Open", options: [.foreground, .authenticationRequired])],
            intentIdentifiers: [], options: [])
    }
    static var categories: [UNNotificationCategory] { [category, reminderCategory, setupCategory] }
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
    private let log: AttentionPromptLog
    private let transport: AttentionNotificationTransport
    private let clock: () -> Double
    private let available: Bool
    private var generation = 0
    private var preferenceGeneration = 0
    private var latest: AttentionDeliveryObservation?
    private var enabledAfter: Double
    private var lastAttempt: Double
    private var currentID: String?
    private var reminderID: String?
    private var reminderDue: Double?
    private let runInBackground: (@escaping (@escaping () -> Void) -> Void) -> Void
    private let enabledKey = "attentionDelivery.enabled.v1"
    private let enabledAfterKey = "attentionDelivery.enabledAfter.v1"
    private let attemptKey = "attentionDelivery.attempt.v1"
    private let identifierKey = "attentionDelivery.identifier.v1"
    private let reminderIDKey = "attentionDelivery.reminderID.v1"
    private let reminderDueKey = "attentionDelivery.reminderDue.v1"

    init(defaults: UserDefaults = .standard,
         transport: AttentionNotificationTransport? = nil,
         clock: @escaping () -> Double = { Date().timeIntervalSince1970 },
         available: Bool = AttentionNotificationDelivery.availableInBuild,
         log: AttentionPromptLog? = nil,
         runInBackground: @escaping (@escaping (@escaping () -> Void) -> Void) -> Void = AttentionNotificationDelivery.systemBackgroundRunner) {
        self.runInBackground = runInBackground
        self.defaults = defaults
        self.log = log ?? AttentionPromptLog(defaults: defaults)
        self.transport = transport ?? SystemAttentionNotificationTransport()
        self.clock = clock
        self.available = available
        enabled = available && defaults.bool(forKey: enabledKey)
        enabledAfter = defaults.double(forKey: enabledAfterKey)
        lastAttempt = defaults.object(forKey: attemptKey) as? Double ?? -Double.infinity
        currentID = defaults.string(forKey: identifierKey)
        // Remove a previous session's possibly obsolete banner; never replay it.
        cancelCurrent()
        // A pending reminder is intent the user asked for and is owned by iOS: keep it
        // across restarts. Only an expired or opted-out one is cleared.
        reminderID = defaults.string(forKey: reminderIDKey)
        reminderDue = defaults.object(forKey: reminderDueKey) as? Double
        if let id = reminderID {
            if !enabled || reminderDue.map({ $0 + Self.reminderExpiryGrace < clock() }) ?? true {
                dropReminder(id)
            }
        }
        status = enabled ? (reminderID != nil ? "On · reminder pending" : "On · waiting for a new live decision") : "Attention notifications off"
    }

    /// Holds the app awake briefly so a background notification action can finish scheduling.
    static let systemBackgroundRunner: (@escaping (@escaping () -> Void) -> Void) -> Void = { work in
        var task = UIBackgroundTaskIdentifier.invalid
        task = UIApplication.shared.beginBackgroundTask(withName: "AttentionReminder") {
            UIApplication.shared.endBackgroundTask(task); task = .invalid
        }
        work {
            if task != .invalid { UIApplication.shared.endBackgroundTask(task); task = .invalid }
        }
    }

    func setEnabled(_ value: Bool) {
        generation += 1
        preferenceGeneration += 1
        let requestGeneration = preferenceGeneration
        cancelCurrent()
        if !value || !available { cancelReminder() }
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
        var cancelledReminder = false
        if reminderID != nil, observation.showsConvincingRecovery(at: clock()) {
            // Only fresh, reliable evidence cancels. Stale or unreliable data is unknown, never safe.
            cancelReminder()
            cancelledReminder = true
            log.record(.reminderCancelled, at: clock(), detail: "recovery")
        }
        guard observation.isCurrent(at: clock()) else {
            if let currentID, !currentID.hasPrefix(Self.setupPrefix) { log.record(.cleared, at: clock()) }
            cancelCurrent()
            status = cancelledReminder ? "On · reminder cancelled after recovery"
                                       : "On · no current eligible episode; previous Attention prompt cleared"
            return
        }
        guard observation.decision.isPrompt, observation.at > enabledAfter, observation.at > lastAttempt else { return }
        let token = generation
        // Reserve before async work, so crashes or repeated callbacks cannot send
        // the same decision twice. A failed attempt is shown, never called delivered.
        lastAttempt = observation.at
        defaults.set(lastAttempt, forKey: attemptKey)
        cancelCurrent()
        if reminderID != nil { log.record(.reminderCancelled, at: clock(), detail: "superseded") }
        cancelReminder() // a newer engine prompt (e.g. worsening) supersedes a pending reminder
        let identifier = Self.prefix + UUID().uuidString
        currentID = identifier
        defaults.set(identifier, forKey: identifierKey)
        status = "Checking notification permission…"
        transport.checkPermission { [weak self] permitted in
            guard let self else { return }
            guard self.isStillEligible(token: token) else { self.removeAttempt(identifier); return }
            guard permitted else {
                self.removeAttempt(identifier)
                self.log.record(.failed, at: self.clock(), detail: "permission")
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
                    self.log.record(.failed, at: self.clock(), detail: "ios")
                    self.status = "Scheduling failed · no delivery confirmed; a new engine decision can try again"
                } else {
                    self.log.record(.submitted, at: self.clock(), detail: observation.decision.rawValue)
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
            content.categoryIdentifier = Self.setupCategoryID
            content.sound = .default
            self.transport.add(UNNotificationRequest(identifier: id, content: content, trigger: nil)) { [weak self] error in
                guard let self else { return }
                guard self.generation == token else { self.removeAttempt(id); return }
                if error != nil { self.removeAttempt(id) } else { self.log.record(.setupTest, at: self.clock()) }
                self.status = error == nil ? "Setup test submitted to iOS · live opt-in unchanged" : "Setup test could not be scheduled"
            }
        }
    }

    func owns(_ identifier: String) -> Bool { identifier.hasPrefix(Self.prefix) }

    @discardableResult
    func handleResponse(identifier: String, action: String) -> Bool {
        guard owns(identifier) else { return false }
        if action == Self.remindActionID {
            scheduleReminder(fromPrompt: identifier)
            return true
        }
        let wasReminder = identifier == reminderID || identifier.hasPrefix(Self.reminderPrefix)
        let isSetup = identifier.hasPrefix(Self.setupPrefix)
        removeAttempt(identifier)
        if identifier == reminderID { clearReminderState() }
        let opened = action == Self.openActionID || action == UNNotificationDefaultActionIdentifier
        if !isSetup {
            if opened { log.record(wasReminder ? .reminderOpened : .opened, at: clock()) }
            else if action == UNNotificationDismissActionIdentifier { log.record(.dismissed, at: clock(), detail: wasReminder ? "reminder" : "") }
        }
        if opened {
            openQuickLogger = true
            status = "Opened logging · no treatment recorded by this action"
        }
        return true
    }

    func shouldPresent(identifier: String) -> Bool {
        guard owns(identifier) else { return false }
        // A user-requested reminder shows even if the situation is unknown: its wording is generic.
        if identifier == reminderID { return enabled }
        guard identifier == currentID else { return false }
        return identifier.hasPrefix(Self.setupPrefix) || (enabled && latest?.isCurrent(at: clock()) == true)
    }

    /// Schedules one 10 minute OS-owned reminder for a tapped live prompt. The prompt must still be
    /// the one we issued; setup tests and superseded prompts cannot create reminders.
    private func scheduleReminder(fromPrompt identifier: String) {
        guard enabled, identifier == currentID,
              !identifier.hasPrefix(Self.setupPrefix), !identifier.hasPrefix(Self.reminderPrefix) else {
            removeAttempt(identifier)
            if identifier == reminderID { clearReminderState() } // a tapped reminder is consumed, never renewed
            status = "No reminder scheduled · that prompt is no longer current"
            return
        }
        removeAttempt(identifier)
        cancelReminder()
        let id = Self.reminderPrefix + UUID().uuidString
        let due = clock() + Self.reminderInterval
        reminderID = id; reminderDue = due
        defaults.set(id, forKey: reminderIDKey); defaults.set(due, forKey: reminderDueKey)
        let content = UNMutableNotificationContent()
        content.title = "Attention: reminder"
        content.body = "You asked for a reminder. Open to review the latest readings. This is not a fresh assessment."
        content.categoryIdentifier = Self.reminderCategoryID
        content.sound = .default
        let request = UNNotificationRequest(identifier: id, content: content,
            trigger: UNTimeIntervalNotificationTrigger(timeInterval: Self.reminderInterval, repeats: false))
        status = "Scheduling reminder…"
        runInBackground { [weak self] finish in
            self?.transport.add(request) { [weak self] error in
                defer { finish() }
                guard let self, self.reminderID == id else { self?.transport.remove([id]); return }
                if error != nil {
                    self.dropReminder(id)
                    self.status = "Reminder could not be scheduled · open the app to review"
                } else {
                    self.log.record(.reminderScheduled, at: self.clock())
                    self.status = "Reminder scheduled for 10 minutes · not a fresh assessment"
                }
            }
        }
    }

    private func cancelReminder() {
        if let reminderID { dropReminder(reminderID) }
    }

    private func dropReminder(_ id: String) {
        transport.remove([id])
        clearReminderState()
    }

    private func clearReminderState() {
        reminderID = nil; reminderDue = nil
        defaults.removeObject(forKey: reminderIDKey); defaults.removeObject(forKey: reminderDueKey)
    }

    var reminderPending: Bool { reminderID != nil }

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
