import SwiftUI

/// Inspection and explicit trial delivery controls. No dose or automatic upload path.
struct AttentionEngineDebugView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var shadow = AttentionShadowRuntime.shared
    @ObservedObject private var delivery = AttentionNotificationDelivery.shared
    @State private var syntheticResults: [String] = []
    @State private var iobModel = ""
    private let source: AttentionEngineObservationDataSource
    @State private var captures: [String] = UserDefaults.standard.stringArray(forKey: "attentionEngineShadowHistory.v1") ?? []
    @State private var replaySummary: AttentionHistoricalReplay.Summary?
    @State private var replaySession: AttentionHistoricalReplay.Session?
    @State private var replayMessage: String?
    @State private var downloadingReplay = false
    @State private var nightscoutURL = AttentionReadOnlyNightscout.shared.savedURL() ?? ""
    @State private var nightscoutToken = ""
    @State private var nightscoutMessage: String?
    @State private var hasSavedNightscoutConnection = AttentionReadOnlyNightscout.shared.wasConfigured

    private let coreDataManager: CoreDataManager

    init(coreDataManager: CoreDataManager) {
        self.coreDataManager = coreDataManager
        source = AttentionEngineObservationDataSource(coreDataManager: coreDataManager)
    }

    var body: some View {
        NavigationStack {
            List {
                #if ATTENTION_TRIAL
                Section("Phone companion trial") {
                    Text("V7 interface · C-v2 rules (C-v1 compared) · \(delivery.enabled ? "Attention notifications on" : "shadow only")")
                    NavigationLink {
                        AttentionDailyReviewView()
                    } label: {
                        Label("Daily review", systemImage: "calendar")
                    }
                    if let expiry = AttentionTrialRenewal.expiry {
                        Text(AttentionTrialRenewal.message(expiry: expiry, now: .now))
                            .font(.footnote)
                            .foregroundStyle(expiry.timeIntervalSinceNow < 2 * 86400 ? Color.orange : Color.secondary)
                    }
                    #if ATTENTION_TRIAL_FREE
                    LabeledContent("Build", value: "Free-account trial")
                    Text("Phone installations signed with a free Apple account expire after seven days and need rebuilding from your Mac. NFC sensor scanning is disabled. Keep Zukka running independently. This label identifies the build variant, not verified signing or phone readiness.")
                        .font(.footnote).foregroundStyle(.secondary)
                    #endif
                    Text("Keep Zukka active as your safety app. This build also contains existing xDrip alerts; their settings remain separate. Optional Attention prompts, with a one-off 10-minute reminder, can be enabled below.")
                        .font(.footnote).foregroundStyle(.secondary)
                    LabeledContent("Glucose mode", value: UserDefaults.standard.isMaster ? "Direct sensor — not configured for companion use" : "Follower: \(UserDefaults.standard.followerDataSourceType.description)")
                    Text("For the companion trial, use the verified follower setup, not a second sensor pairing. The historical replay connection below is separate from live data. Do not import your Zukka backup or log the same treatment in both apps.")
                        .font(.footnote).foregroundStyle(.secondary)
                    TimelineView(.periodic(from: .now, by: 5)) { _ in
                        let status = TreatmentSyncStatus.current(coreDataManager: coreDataManager)
                        Label(status.message, systemImage: status.isProblem ? "exclamationmark.triangle" : "arrow.up.circle")
                            .font(.footnote)
                            .foregroundStyle(status.isProblem ? Color.orange : Color.secondary)
                    }
                    Text("As a follower on a read-only token, treatments you log here stay on this phone and are used as Attention context only. Keep logging where you do now; the trial reads treatments that reach Nightscout.")
                        .font(.footnote).foregroundStyle(.secondary)
                    Text("Isolated app storage · outward pump-system sharing disabled")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Section("Attention notifications — experimental") {
                    Toggle("Enable Attention prompts", isOn: Binding(get: { delivery.enabled }, set: { delivery.setEnabled($0) }))
                    Text(delivery.status).font(.footnote)
                    Button("Send clearly labelled setup test") { delivery.sendSetupTest() }
                    Text("Off by default. Open takes you to the existing quick logger; it never records a treatment by itself. Prompts use provisional C-v2 rules, not dose advice: they never suggest insulin. Turning this off clears only Attention prompts. Zukka and existing xDrip alerts are unchanged.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                #endif
                Section("Engine observations") {
                    Label(delivery.enabled ? "Optional Attention prompts on" : "Attention notifications off", systemImage: delivery.enabled ? "bell" : "eye.slash")
                    Text("C-v2 rules, using only when insulin was logged (never how much). Decisions below describe what it would do, never instructions to take insulin. Frozen C-v1 is compared in the daily review.")
                        .font(.footnote).foregroundStyle(.secondary)
                    Text(shadow.status).font(.footnote)
                    if let row = shadow.latest {
                        Text("Last evaluated: \(Date(timeIntervalSince1970: row.at).formatted(date: .abbreviated, time: .shortened))").font(.caption)
                        LabeledContent("Episode", value: row.state?.rawValue.capitalized ?? "None")
                        LabeledContent("Would decide", value: row.decision.rawValue.capitalized)
                        Text(row.reason).font(.footnote)
                    }
                    Button("Refresh shadow observation") { shadow.capture() }
                }
                Section("Existing xDrip IOB") {
                    Text(shadow.iobText)
                    Text("Supplied by xDrip’s 7.1 provider. Shown alongside the decision, but it does not change the timing-only rules. Missing IOB is unknown, not zero.").font(.footnote).foregroundStyle(.secondary)
                    if UserDefaults.standard.dataFlowPolicy.externalIOBSource == nil {
                        Picker("Match your phone’s insulin model", selection: $iobModel) {
                            Text("Not confirmed").tag("")
                            ForEach(TherapyInsulinPreset.allCases, id: \.rawValue) { Text($0.rawValue).tag($0.rawValue) }
                        }
                        .onChange(of: iobModel) { value in
                            if let preset = TherapyInsulinPreset(rawValue: value) {
                                UserDefaults.standard.set(preset.peak, forKey: "localInsulinPeak")
                                UserDefaults.standard.set(true, forKey: "attentionIOBModelConfirmed.v1")
                            } else { UserDefaults.standard.set(false, forKey: "attentionIOBModelConfirmed.v1") }
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1.1) { shadow.capture() }
                        }
                    }
                }
                Section("Numeric synthetic replay — no CGM needed") {
                    Button("Run frozen C-v1 scenarios") { syntheticResults = AttentionShadowRuntime.syntheticSummary() }
                    ForEach(syntheticResults, id: \.self) { Text($0).font(.footnote) }
                }
                Section("Retained shadow decisions") {
                    Text("Device-local research journal, excluded from backup. Missing input and gaps never establish recovery. Existing safety alerts remain independent.").font(.footnote).foregroundStyle(.secondary)
                    ForEach(Array(shadow.history.enumerated().reversed()), id: \.offset) { _, row in
                        VStack(alignment: .leading) {
                            Text("\(Date(timeIntervalSince1970: row.at).formatted(date: .abbreviated, time: .shortened)) · \(row.decision.rawValue.capitalized)")
                            Text(row.reason).font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                }
                Section("Legacy observation history") {
                    Button("Clear local debug history", role: .destructive) {
                        UserDefaults.standard.removeObject(forKey: "attentionEngineShadowHistory.v1")
                        captures = []
                    }.disabled(captures.isEmpty)
                }
                Section("What V7 can observe") {
                    let observation = source.observation()
                    LabeledContent("Recent glucose samples", value: "\(observation.glucoseSamples.count)")
                    LabeledContent("Recorded context", value: observation.recordedContext.isEmpty ? "Unknown / none recorded" : observation.recordedContext.map(\.rawValue).sorted().joined(separator: ", "))
                    Text("Missing records are unknown, never proof that nothing happened.").font(.footnote).foregroundStyle(.secondary)
                }
                Section("Replay scenarios") {
                    ForEach(AttentionEngineScenarios.all) { scenario in
                        VStack(alignment: .leading) {
                            Text(scenario.title)
                            Text(scenario.replay().map { "\($0.state.rawValue) → \($0.decision.rawValue)" }.joined(separator: " · ")).font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                }
                Section("Historical replay — local preview") {
                    Text("Download up to 14 days of CGM entries only for this open replay screen. The readings are not retained, uploaded, or used for alerts.").font(.footnote).foregroundStyle(.secondary)
                    Button(downloadingReplay ? "Downloading local preview…" : "Download last 14 days of glucose") {
                        downloadReplay()
                    }
                    .disabled(downloadingReplay || !hasSavedNightscoutConnection)
                    if let replaySummary { Text("\(replaySummary.rows) glucose readings · \(replaySummary.unknownRows) with unknown treatment context") }
                    if let replayMessage { Text(replayMessage).font(.footnote).foregroundStyle(.secondary) }
                }
                Section("Nightscout replay connection") {
                    Text("Separate read-only replay setup. It never enables V7 Nightscout upload.").font(.footnote).foregroundStyle(.secondary)
                    TextField("HTTPS Nightscout site address", text: $nightscoutURL).textInputAutocapitalization(.never).keyboardType(.URL)
                    SecureField("Dedicated readable token", text: $nightscoutToken).textInputAutocapitalization(.never)
                    Button("Save read-only replay connection") {
                        if let url = AttentionReadOnlyNightscout.shared.save(urlText: nightscoutURL, token: nightscoutToken) { nightscoutURL = url; nightscoutToken = ""; hasSavedNightscoutConnection = true; nightscoutMessage = "Saved securely for Attention replay only. No network request was made." } else { hasSavedNightscoutConnection = false; nightscoutMessage = "Secure storage was unavailable, or the URL/token was invalid." }
                    }
                    Button("Test read-only connection") { Task { nightscoutMessage = await AttentionReadOnlyNightscout.shared.test() } }
                        .disabled(!hasSavedNightscoutConnection)
                    if let nightscoutMessage { Text(nightscoutMessage).font(.footnote).foregroundStyle(.secondary) }
                }
                Section("Local debug history") {
                    if captures.isEmpty { Text("No observations captured yet.").foregroundStyle(.secondary) }
                    ForEach(captures, id: \.self) { Text($0).font(.footnote) }
                }
            }
            .navigationTitle("Attention Engine").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .navigationBarTrailing) { Button("Done", action: dismiss.callAsFunction) } }
            .onChange(of: delivery.openQuickLogger) { requested in if requested { dismiss() } }
            .onAppear {
                hasSavedNightscoutConnection = AttentionReadOnlyNightscout.shared.savedURL() != nil || AttentionReadOnlyNightscout.shared.wasConfigured
                if UserDefaults.standard.bool(forKey: "attentionIOBModelConfirmed.v1") {
                    iobModel = TherapyInsulinPreset.nearest(to: TherapyModelSettings(defaults: .standard).insulinPeak).rawValue
                }
                shadow.capture()
            }
        }
    }

    private func downloadReplay() {
        downloadingReplay = true
        replayMessage = nil
        Task {
            let result = await AttentionReadOnlyNightscout.shared.downloadRecentGlucose()
            await MainActor.run {
                downloadingReplay = false
                switch result {
                case .success(let download):
                    replaySession = AttentionHistoricalReplay.preview(download.readings)
                    replaySummary = replaySession?.summary
                    replayMessage = "Downloaded \(download.readings.count) CGM readings for a local, in-memory replay preview. No treatment data was requested; missing context remains unknown."
                case .failure(let error):
                    replaySession = nil
                    replaySummary = nil
                    replayMessage = error.localizedDescription
                }
            }
        }
    }

    private func capture() {
        let observation = source.observation()
        let assessment = AttentionEngineNoPolicy().assess(observation)
        let line = "\(observation.glucoseSamples.count) samples · \(observation.recordedContext.isEmpty ? "no recorded context" : observation.recordedContext.map(\.rawValue).sorted().joined(separator: ", ")) · \(assessment.explanation)"
        captures = Array(([line] + captures).prefix(50))
        UserDefaults.standard.set(captures, forKey: "attentionEngineShadowHistory.v1")
    }
}
