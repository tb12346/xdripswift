import Foundation

/// What happened to each Attention notification, for the daily review (roadmap M4).
/// Holds times and outcomes only: no glucose, dose, context or notification text.
/// Kept in UserDefaults so outcomes that arrive while the phone is locked are not lost.
struct AttentionPromptLogEntry: Codable, Equatable {
    enum Kind: String, Codable, CaseIterable {
        /// A live engine prompt was handed to iOS.
        case submitted
        /// iOS refused, or permission was missing; nothing was shown.
        case failed
        /// The prompt was withdrawn because the episode was no longer current.
        case cleared
        /// The user opened the prompt (tap or Open).
        case opened
        /// The user swiped the prompt away.
        case dismissed
        /// The user asked for a reminder; one was scheduled.
        case reminderScheduled
        /// A pending reminder was withdrawn after fresh evidence of recovery or a newer prompt.
        case reminderCancelled
        /// The user opened a reminder.
        case reminderOpened
        /// A setup test was sent. Never counted as a prompt.
        case setupTest
    }

    var at: Double
    var kind: Kind
    /// For `submitted`: "notify" or "escalate". Empty otherwise.
    var detail: String = ""
}

/// Reads straight from UserDefaults each time, so every instance over the same defaults agrees.
struct AttentionPromptLog {
    static let shared = AttentionPromptLog()
    static let maximumEntries = 2_000
    private let defaults: UserDefaults
    private let key = "attentionPromptLog.v1"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var entries: [AttentionPromptLogEntry] {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode([AttentionPromptLogEntry].self, from: $0) } ?? []
    }

    func record(_ kind: AttentionPromptLogEntry.Kind, at: Double, detail: String = "") {
        var all = entries
        all.append(.init(at: at, kind: kind, detail: detail))
        if all.count > Self.maximumEntries { all.removeFirst(all.count - Self.maximumEntries) }
        if let data = try? JSONEncoder().encode(all) { defaults.set(data, forKey: key) }
    }
}
