import Foundation
import SwiftUI
import AttentionPolicyV2Core

/// One local day of the trial, for the M4 reliability and usefulness review.
/// Decisions come from replaying the retained journal through C-v2 (the prompt rules), with
/// frozen C-v1 replayed alongside for comparison; outcomes come from the prompt log.
/// No glucose values are shown.
struct AttentionDayReview: Equatable, Identifiable {
    var day: Date
    var id: Date { day }
    /// Hours of the day the engine was demonstrably running (inputs no more than 15 minutes apart).
    var monitoredHours: Double
    /// Hours of the day that have passed (a whole day, or up to now for today).
    var elapsedHours: Double
    var longestGapMinutes: Double
    var readingsReceived: Int
    var episodesStarted: Int
    var enginePrompts: Int
    var engineOvernightPrompts: Int
    /// What frozen C-v1 would have prompted on the same inputs (comparison only, never sent).
    var frozenPrompts: Int = 0
    var frozenOvernightPrompts: Int = 0
    var sent: Int
    var sentOvernight: Int
    var opened: Int
    var dismissed: Int
    var remindersScheduled: Int
    var remindersOpened: Int
    var cleared: Int
    var failed: Int
    var setupTests: Int
    /// Sent prompts with no recorded open, dismiss, reminder or withdrawal.
    var noResponse: Int { max(0, sent - opened - dismissed - remindersScheduled - cleared) }
    var isEmpty: Bool { monitoredHours == 0 && readingsReceived == 0 && sent + failed + setupTests == 0 }
    var coverage: Double { elapsedHours > 0 ? min(1, monitoredHours / elapsedHours) : 0 }
}

enum AttentionDailyReview {
    /// Inputs further apart than this leave the time between them unmonitored.
    static let monitoredSpacing: Double = 15 * 60
    /// Local hours counted as overnight: 23:00 up to 07:00.
    static func isOvernight(_ at: Double, calendar: Calendar) -> Bool {
        let hour = calendar.component(.hour, from: Date(timeIntervalSince1970: at))
        return hour >= 23 || hour < 7
    }

    /// Newest first. Consecutive empty days fold into one run (first = newest, last = oldest);
    /// days with observations stand alone.
    static func runs(_ reviews: [AttentionDayReview]) -> [(first: AttentionDayReview, last: AttentionDayReview)] {
        var result: [(first: AttentionDayReview, last: AttentionDayReview)] = []
        for review in reviews {
            if review.isEmpty, let previous = result.last, previous.first.isEmpty {
                result[result.count - 1].last = review
            } else {
                result.append((review, review))
            }
        }
        return result
    }

    static func build(events: [Event], log: [AttentionPromptLogEntry], now: Double,
                      calendar: Calendar = .current, maxDays: Int = 14) -> [AttentionDayReview] {
        guard var engine = try? Engine(policy: AttentionShadowRuntime.promptPolicy) else { return [] }
        let rows = events.map { engine.process($0) }
        var frozen = AttentionFrozenShadow()
        let frozenPromptTimes = events.filter { frozen.wouldPrompt(.init($0)) }.map(\.at)
        let times = events.map(\.at).filter { $0.isFinite && $0 <= now }.sorted()
        guard let first = times.first ?? log.map(\.at).min() else { return [] }

        var reviews: [AttentionDayReview] = []
        var day = calendar.startOfDay(for: Date(timeIntervalSince1970: now))
        let firstDay = calendar.startOfDay(for: Date(timeIntervalSince1970: first))
        var seenEpisodes = Set<Int>()
        // Episodes are numbered in order; count each on the day it first appears.
        var episodeDay: [Int: Double] = [:]
        for row in rows { if let ep = row.episode, !seenEpisodes.contains(ep) { seenEpisodes.insert(ep); episodeDay[ep] = row.at } }

        while day >= firstDay && reviews.count < maxDays {
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            let lo = max(day.timeIntervalSince1970, first), hi = min(next.timeIntervalSince1970, now)
            var monitored = 0.0, longest = 0.0
            if hi > lo {
                // Walk the spacing between consecutive inputs, clipped to this day.
                var last = times.last { $0 <= lo }
                for t in times where t > lo && t <= hi {
                    let start = max(last ?? lo, lo)
                    if let last, t - last <= monitoredSpacing { monitored += t - start } else { longest = max(longest, t - start) }
                    last = t
                }
                let start = max(last ?? lo, lo)
                if let last, hi - last <= monitoredSpacing { monitored += hi - start } else { longest = max(longest, hi - start) }
            }
            let inDay: (Double) -> Bool = { $0 >= day.timeIntervalSince1970 && $0 < next.timeIntervalSince1970 }
            let prompts = rows.filter { $0.decision.isPrompt && inDay($0.at) }
            let entries = log.filter { inDay($0.at) }
            func count(_ kind: AttentionPromptLogEntry.Kind, _ match: (AttentionPromptLogEntry) -> Bool = { _ in true }) -> Int {
                entries.filter { $0.kind == kind && match($0) }.count
            }
            reviews.append(AttentionDayReview(
                day: day,
                monitoredHours: monitored / 3600,
                elapsedHours: max(0, hi - lo) / 3600,
                longestGapMinutes: longest / 60,
                readingsReceived: events.filter { if case .reading = $0 { return inDay($0.at) }; return false }.count,
                episodesStarted: episodeDay.values.filter(inDay).count,
                enginePrompts: prompts.count,
                engineOvernightPrompts: prompts.filter { isOvernight($0.at, calendar: calendar) }.count,
                frozenPrompts: frozenPromptTimes.filter(inDay).count,
                frozenOvernightPrompts: frozenPromptTimes.filter { inDay($0) && isOvernight($0, calendar: calendar) }.count,
                sent: count(.submitted),
                sentOvernight: count(.submitted) { isOvernight($0.at, calendar: calendar) },
                opened: count(.opened),
                dismissed: count(.dismissed) { $0.detail != "reminder" },
                remindersScheduled: count(.reminderScheduled),
                remindersOpened: count(.reminderOpened),
                cleared: count(.cleared),
                failed: count(.failed),
                setupTests: count(.setupTest)))
            guard let previousDay = calendar.date(byAdding: .day, value: -1, to: day) else { break }
            day = previousDay
        }
        return reviews
    }
}

/// Daily review screen. Honest about gaps: silence is never shown as "all fine".
struct AttentionDailyReviewView: View {
    @ObservedObject private var shadow = AttentionShadowRuntime.shared
    @State private var reviews: [AttentionDayReview] = []

    var body: some View {
        List {
            Section {
                if let expiry = AttentionTrialRenewal.expiry {
                    Label(AttentionTrialRenewal.message(expiry: expiry, now: .now), systemImage: "calendar.badge.exclamationmark")
                        .foregroundStyle(expiry.timeIntervalSinceNow < 2 * 86400 ? Color.orange : Color.primary)
                }
                Text("Each day shows how long the engine was actually running, what it decided, and what happened to each prompt. Unmonitored time means unknown, never that glucose was fine.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if reviews.isEmpty {
                Text("No retained observations yet.").foregroundStyle(.secondary)
            }
            ForEach(AttentionDailyReview.runs(reviews), id: \.first.day) { run in
                Section(title(run)) {
                    if run.first.isEmpty {
                        Label("No observations. The app wasn't running or wasn't receiving data.", systemImage: "moon.zzz")
                            .foregroundStyle(.orange)
                    } else { dayRows(run.first) }
                }
            }
            Section {
                Text("Prompts come from the C-v2 rules: untreated highs repeat every 45 min; after insulin is logged, 45 min of quiet, then one check at 2 hours. Earlier days are replayed through C-v2, so they show what it would have done, not what was sent. \"Old rules\" is frozen C-v1 on the same data, for comparison only. Prompts wanted can exceed prompts sent when notifications were off or a decision was already out of date.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Daily review")
        .onAppear(perform: refresh)
        .refreshable { refresh() }
    }

    @ViewBuilder private func dayRows(_ day: AttentionDayReview) -> some View {
        LabeledContent("Monitored", value: "\(hours(day.monitoredHours)) of \(hours(day.elapsedHours)) · \(Int((day.coverage * 100).rounded()))%")
            .foregroundStyle(day.coverage < 0.9 ? Color.orange : Color.primary)
        if day.longestGapMinutes >= AttentionDailyReview.monitoredSpacing / 60 {
            LabeledContent("Longest gap", value: minutes(day.longestGapMinutes))
        }
        LabeledContent("Readings received", value: "\(day.readingsReceived)")
        LabeledContent("Episodes started", value: "\(day.episodesStarted)")
        LabeledContent("Rules wanted to prompt", value: overnight(day.enginePrompts, day.engineOvernightPrompts))
        LabeledContent("Old rules (C-v1) would have", value: overnight(day.frozenPrompts, day.frozenOvernightPrompts))
            .foregroundStyle(.secondary)
        LabeledContent("Prompts sent", value: overnight(day.sent, day.sentOvernight))
        if day.sent + day.failed > 0 {
            LabeledContent("Opened", value: "\(day.opened)")
            LabeledContent("Remind in 10 min", value: day.remindersScheduled == 0 ? "0" : "\(day.remindersScheduled) · \(day.remindersOpened) reminder\(day.remindersOpened == 1 ? "" : "s") opened")
            LabeledContent("Swiped away", value: "\(day.dismissed)")
            LabeledContent("Withdrawn (no longer current)", value: "\(day.cleared)")
            LabeledContent("No response recorded", value: "\(day.noResponse)")
        }
        if day.failed > 0 {
            LabeledContent("Could not send", value: "\(day.failed)").foregroundStyle(.orange)
        }
        if day.setupTests > 0 { LabeledContent("Setup tests", value: "\(day.setupTests)") }
    }

    private func refresh() {
        reviews = AttentionDailyReview.build(events: shadow.journalEvents, log: AttentionPromptLog.shared.entries,
                                             now: Date().timeIntervalSince1970)
    }
    private func title(_ run: (first: AttentionDayReview, last: AttentionDayReview)) -> String {
        let style = Date.FormatStyle.dateTime.weekday(.wide).day().month()
        return run.first.day == run.last.day ? run.first.day.formatted(style)
            : "\(run.last.day.formatted(style)) – \(run.first.day.formatted(style))"
    }
    private func hours(_ h: Double) -> String { h >= 23.95 ? "24 h" : String(format: "%.1f h", h) }
    private func minutes(_ m: Double) -> String { m >= 90 ? String(format: "%.1f h", m / 60) : "\(Int(m.rounded())) min" }
    private func overnight(_ total: Int, _ night: Int) -> String { night > 0 ? "\(total) · \(night) overnight" : "\(total)" }
}
