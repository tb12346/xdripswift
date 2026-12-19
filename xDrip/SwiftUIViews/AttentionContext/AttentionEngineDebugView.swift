//
//  AttentionEngineDebugView.swift
//  xdrip
//
//  Developer-only shadow-mode inspection. No alert or treatment action lives here.
//

import SwiftUI
import UniformTypeIdentifiers

struct AttentionEngineDebugView: View {
    @Environment(\.dismiss) private var dismiss
    let dataSource: AttentionEngineObservationDataSource?

    @State private var selectedTraceID = AttentionEngineSyntheticTraces.all[0].id
    @State private var syntheticTrace = AttentionEngineSyntheticTraces.all[0]
    @State private var observation: AttentionEngineObservationDataSource.Snapshot?
    @State private var shadowHistory = AttentionEngineShadowHistoryRead(entries: [], storageState: .available)
    @State private var showingTraceEditor = false
    @State private var showingHistoricalReplayImporter = false
    @State private var historicalReplayPreview: AttentionHistoricalReplayInMemoryPreview.Result?
    @State private var historicalCandidateReplay: AttentionHistoricalReplayInMemoryPreview.CandidateReplaySummary?
    @State private var nightscoutBaseURL = ""
    @State private var nightscoutReadableToken = ""
    @State private var nightscoutConnectionMessage: String?
    @State private var hasNightscoutConnection = false
    @State private var nightscoutConnectionTestResult: AttentionNightscoutReadOnlyConnectionTest.Result?
    @State private var candidateMismatchLedger = AttentionCandidateMismatchLedger()
    @State private var candidateGlucoseFloor = ""
    @State private var attentionGlucoseFloor = ""
    @State private var riseFromPriorSample = ""
    @State private var recoveryDropFromPriorSample = ""
    @State private var resolutionGlucoseCeiling = ""
    @State private var persistentSampleCount = ""
    @State private var escalationRiseFromPriorSample = ""

    private var scenario: AttentionEngineScenario {
        syntheticTrace.scenario()
    }

    private var candidatePolicy: AttentionEngineCandidatePolicy {
        AttentionEngineCandidatePolicy(parameters: .init(
            candidateGlucoseFloor: Double(candidateGlucoseFloor),
            attentionGlucoseFloor: Double(attentionGlucoseFloor),
            riseFromPriorSample: Double(riseFromPriorSample),
            recoveryDropFromPriorSample: Double(recoveryDropFromPriorSample),
            resolutionGlucoseCeiling: Double(resolutionGlucoseCeiling),
            persistentSampleCount: Int(persistentSampleCount),
            escalationRiseFromPriorSample: Double(escalationRiseFromPriorSample)
        ))
    }

    private var candidatePolicyPreview: AttentionEngineCandidatePolicy.Preview {
        candidatePolicy.replay(syntheticTrace)
    }

    private var candidatePolicySignature: String {
        [
            candidateGlucoseFloor,
            attentionGlucoseFloor,
            riseFromPriorSample,
            recoveryDropFromPriorSample,
            resolutionGlucoseCeiling,
            persistentSampleCount,
            escalationRiseFromPriorSample
        ].joined(separator: "|")
    }

    private var shadowReview: AttentionEngineShadowReview {
        AttentionEngineShadowReview.make(from: shadowHistory)
    }

    var body: some View {
        NavigationStack {
            List {
                Section("Shadow mode") {
                    Label("No notifications or automatic actions", systemImage: "eye.slash")
                    Text("This screen exposes local observation and synthetic decisions only. Candidate glucose policy, timing constants and IOB modelling are intentionally not configured yet.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section("Current local inputs") {
                    if let observation {
                        if let glucose = observation.latestGlucose {
                            LabeledContent("Latest glucose", value: glucose.calculatedValue.formatted())
                            LabeledContent("Reading age", value: glucose.timeStamp.formatted(.relative(presentation: .named)))
                        } else {
                            LabeledContent("Latest glucose", value: "No local reading")
                        }
                        LabeledContent("Recent glucose samples", value: "\(observation.recentGlucoseCount)")
                        LabeledContent("Recorded fast-insulin entries", value: "\(observation.recentFastInsulinCount) in recent context window")
                        LabeledContent("Ate events", value: "\(observation.recentAteCount) in recent context window")
                        LabeledContent("Exercise", value: observation.activeExercise ? "Active" : "Not active")
                        Text("Absence of a local record is unknown context, not proof that insulin, food or exercise did not occur.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("Local observation is unavailable until the app data store has finished loading.")
                            .foregroundStyle(.secondary)
                    }
                    Button("Refresh local inputs") { refresh() }
                }

                Section("V7 local context timeline") {
                    if let observation, !observation.recentContextTimeline.isEmpty {
                        ForEach(observation.recentContextTimeline) { item in
                            LabeledContent(item.title, value: item.occurredAt.formatted(.relative(presentation: .named)))
                                .foregroundStyle(item.isActive ? .orange : .primary)
                        }
                    } else {
                        Text("No local Ate or Exercise context in the recent context window.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    Text("Read-only V7 context. It is not exported to Nightscout and does not create an Attention decision by itself.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section("Live shadow evaluation") {
                    if let observation {
                        let assessment = AttentionEngineNoPolicy().assess(observation.engineObservation)
                        Label("Policy not configured", systemImage: "slider.horizontal.3")
                            .foregroundStyle(.secondary)
                        Text(assessment.explanation)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        Text("The app has observed \(observation.engineObservation.glucoseSamples.count) local glucose samples and \(observation.engineObservation.recordedContext.count) recorded context categories. Missing entries remain unknown; no live episode, notification or action is produced.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("Waiting for the local observation store.")
                            .foregroundStyle(.secondary)
                    }
                }

                Section("Local shadow history") {
                    if let observation {
                        Button("Capture local shadow observation") {
                            captureShadowObservation(observation)
                        }
                    }

                    if shadowHistory.storageState == .unavailable {
                        Label("History unavailable", systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.orange)
                        Text("The local audit store could not be read. This is unknown history, not evidence that nothing was observed.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } else if shadowHistory.entries.isEmpty {
                        Text("No local shadow observations captured yet.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(shadowHistory.entries) { entry in
                            VStack(alignment: .leading, spacing: 3) {
                                HStack {
                                    Text(entry.policyStatus.rawValue).font(.subheadline.weight(.semibold))
                                    Spacer()
                                    Text(entry.observedAt.formatted(date: .abbreviated, time: .shortened))
                                        .font(.footnote)
                                        .foregroundStyle(.secondary)
                                }
                                Text("\(entry.glucoseSampleCount) glucose samples · \(entry.recordedContext.isEmpty ? "No recorded context" : entry.recordedContext.joined(separator: ", "))")
                                    .font(.footnote)
                                Text(entry.rationale)
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Button("Clear local shadow history", role: .destructive) {
                            _ = AttentionEngineShadowHistoryStore.shared.clear()
                            refresh()
                        }
                    }
                    Text("Capture is manual and DEBUG-only. History stays on this device and excludes glucose values, treatment amounts, notes and individual reading timestamps.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section("Prospective review readiness") {
                    if shadowReview.storageState == .unavailable {
                        Label("Review unavailable", systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.orange)
                        Text("The local history cannot be read, so coverage is unknown. Do not treat this as an empty or complete review.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } else {
                        LabeledContent("Manual captures", value: "\(shadowReview.captureCount)")
                        LabeledContent("Captures with recorded context", value: "\(shadowReview.capturesWithRecordedContext)")
                        LabeledContent("Captures without recorded context", value: "\(shadowReview.capturesWithoutRecordedContext)")
                        if shadowReview.contextRepresentation.isEmpty {
                            Text("No context category is represented in the captured summaries yet.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(shadowReview.contextRepresentation) { context in
                                LabeledContent("Captured \(context.rawValue)", value: "\(context.captureCount)")
                            }
                        }
                    }
                    Label("Policy selection remains blocked", systemImage: "lock")
                        .foregroundStyle(.secondary)
                    Text("These counts only describe captured summaries. They neither prove an unrecorded action did not occur nor establish that a candidate policy is safe, sufficient or ready. Keep the live policy unconfigured; use synthetic replay to explain every mismatch before any later shadow-only review.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section("Historical replay import — local preview") {
                    Label("No upload or retained history", systemImage: "lock")
                        .foregroundStyle(.secondary)
                    Text("Contract \(AttentionHistoricalReplayImportContract.version): \(AttentionHistoricalReplayImportContract.requiredHeaders.joined(separator: ", ")). Selecting a file creates an aggregate in-memory preview only; individual readings, timestamps, file names and raw text are not retained or displayed.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Button("Choose local replay file") {
                        showingHistoricalReplayImporter = true
                    }
                    historicalReplayPreviewSection
                    Text("Use \(AttentionHistoricalReplayImportContract.privateInputDirectory)/ for private files; it is ignored by Git. The preview rejects doses, carbohydrate entries, notes, identifiers and device metadata. A blank context remains unknown, never means no action occurred.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section("Nightscout historical import — setup") {
                    Label("No download until a later explicit action", systemImage: "lock")
                        .foregroundStyle(.secondary)
                    Text("Save a dedicated Nightscout readable token only. This setup stores the site address and token in this device’s Keychain; it does not connect, download glucose data, request treatments, or change Nightscout.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    TextField("HTTPS Nightscout site address", text: $nightscoutBaseURL)
                        .textInputAutocapitalization(.never)
                        .keyboardType(.URL)
                        .autocorrectionDisabled()
                    SecureField("Dedicated readable token", text: $nightscoutReadableToken)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button("Save read-only connection") {
                        saveNightscoutConnection()
                    }
                    .disabled(nightscoutBaseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || nightscoutReadableToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    if let nightscoutConnectionMessage {
                        Text(nightscoutConnectionMessage)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    if hasNightscoutConnection {
                        Text("Testing authenticates the saved token only. It requests no glucose entries or other records.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        Button("Test read-only connection") {
                            testNightscoutConnection()
                        }
                        .disabled(nightscoutConnectionTestResult == .testing)
                        if let nightscoutConnectionTestResult {
                            Text(nightscoutConnectionTestResult.userMessage)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        Button("Remove saved Nightscout connection", role: .destructive) {
                            AttentionNightscoutConnectionStore.shared.remove()
                            nightscoutReadableToken = ""
                            hasNightscoutConnection = false
                            nightscoutConnectionTestResult = nil
                            nightscoutConnectionMessage = "Saved Nightscout connection removed from this device."
                        }
                    }
                }

                Section("Synthetic replay — local only") {
                    Picker("Trace", selection: $selectedTraceID) {
                        ForEach(AttentionEngineSyntheticTraces.all) { trace in
                            Text(trace.title).tag(trace.id)
                        }
                    }
                    Text(scenario.summary)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Button("Edit synthetic trace") {
                        showingTraceEditor = true
                    }
                    Text("The glucose values and context below are invented test inputs. Evidence labels are authored explicitly; they are not clinical thresholds or recommendations.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section("Provisional policy lab — synthetic only") {
                    Text("Leave every field blank to keep the policy unconfigured. Values entered here are in-memory test inputs, not defaults, recommendations or live settings.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    LabeledContent(
                        "CGM reporting reference",
                        value: ">\(AttentionEngineReportingReference.levelOneHyperglycemiaMgDl.formatted()) / >\(AttentionEngineReportingReference.levelTwoHyperglycemiaMgDl.formatted()) mg/dL"
                    )
                    Text("These standardized reporting bands are orientation only. They do not fill any policy field and do not define when the app should interrupt.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    policyField("Candidate glucose floor", value: $candidateGlucoseFloor)
                    policyField("Attention glucose floor", value: $attentionGlucoseFloor)
                    policyField("Rise from prior sample", value: $riseFromPriorSample)
                    policyField("Recovery drop from prior sample", value: $recoveryDropFromPriorSample)
                    policyField("Resolution glucose ceiling", value: $resolutionGlucoseCeiling)
                    TextField("Persistent sample count (at least 2)", text: $persistentSampleCount)
                        .keyboardType(.numberPad)
                    policyField("Escalation rise from prior sample", value: $escalationRiseFromPriorSample)

                    switch candidatePolicyPreview {
                    case .incomplete(let missingFields):
                        Label("Policy incomplete — no preview", systemImage: "pause.circle")
                            .foregroundStyle(.secondary)
                        Text(missingFields.isEmpty ? "Persistent sample count must be at least 2." : "Needed: \(missingFields.joined(separator: ", ")).")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    case .results(let results):
                        Label("Provisional replay output", systemImage: "flask")
                            .foregroundStyle(.orange)
                        ForEach(results) { result in
                            Text("\(result.label): \(result.state.rawValue) · \(result.decision.rawValue)")
                                .font(.footnote)
                        }
                        if let comparison = candidatePolicy.compare(syntheticTrace) {
                            Label("\(comparison.matchCount) matching · \(comparison.mismatchCount) mismatching", systemImage: comparison.mismatchCount == 0 ? "checkmark.circle" : "exclamationmark.triangle")
                                .foregroundStyle(comparison.mismatchCount == 0 ? .green : .orange)
                            Text("Expected output is authored for this synthetic trace; it is a product test oracle, not a clinical conclusion.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                            candidateComparisonRows(comparison)
                        }
                        if let catalogue = candidatePolicy.reviewCatalogue(AttentionEngineSyntheticTraces.all) {
                            candidateCatalogueReview(catalogue)
                        }
                    }
                }

                Section("Decision history") {
                    ForEach(scenario.replay()) { result in
                        VStack(alignment: .leading, spacing: 5) {
                            HStack {
                                Text(result.label).font(.headline)
                                Spacer()
                                Text(result.decision.rawValue)
                                    .foregroundStyle(decisionColor(result.decision))
                            }
                            Text("Episode: \(result.state.rawValue)")
                                .font(.subheadline)
                            Text(result.rationale)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }

                Section("Evidence contract") {
                    Text("The reducer is deterministic and testable: it accepts named evidence and produces Active, Resolving or Resolved with Quiet, Notify, Escalate or Resolve. Future replay chooses the clinical boundaries that create those evidence terms; it must not change the state model or core safety alerts.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Attention Engine debug")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Done") { dismiss() }
                }
            }
            .onAppear {
                refresh()
                loadNightscoutConnectionStatus()
            }
            .onChange(of: selectedTraceID) { id in
                syntheticTrace = AttentionEngineSyntheticTraces.all.first { $0.id == id } ?? AttentionEngineSyntheticTraces.all[0]
            }
            .sheet(isPresented: $showingTraceEditor) {
                AttentionEngineSyntheticTraceEditor(trace: $syntheticTrace)
            }
            .fileImporter(
                isPresented: $showingHistoricalReplayImporter,
                allowedContentTypes: [.commaSeparatedText, .plainText],
                allowsMultipleSelection: false,
                onCompletion: importHistoricalReplayFile
            )
        }
    }

    @ViewBuilder
    private var historicalReplayPreviewSection: some View {
        if let preview = historicalReplayPreview {
            switch preview {
            case .ready(let session):
                let summary = session.summary
                LabeledContent("Rows in memory", value: "\(summary.rowCount)")
                LabeledContent("Rows with recorded context", value: "\(summary.rowsWithRecordedContext)")
                LabeledContent("Rows with unknown context", value: "\(summary.rowsWithUnknownContext)")
                LabeledContent("Input order", value: summary.inputWasChronological ? "Chronological" : "Reordered locally for replay")
                LabeledContent("Distinct sampling intervals", value: "\(summary.distinctPositiveSamplingIntervals)")
                ForEach(summary.contextRepresentation) { context in
                    LabeledContent("Recorded \(context.rawValue)", value: "\(context.rowCount)")
                }
                historicalCandidateReplaySection(session)
                Text("These are file-quality facts only. The preview creates no episode evidence, notification or action; replay does not interpret sample spacing or use context as policy evidence.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            case .invalidContract:
                Label("File rejected: contract mismatch", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
            case .unreadableFile:
                Label("File could not be read", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
            case .invalidRows:
                Label("File rejected: invalid or unsupported rows", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
            case .duplicateTimestamps:
                Label("File rejected: duplicate timestamps", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
            }
            Button("Discard preview", role: .destructive) {
                historicalReplayPreview = nil
                historicalCandidateReplay = nil
            }
        }
    }

    @ViewBuilder
    private func historicalCandidateReplaySection(_ session: AttentionHistoricalReplayInMemoryPreview.Session) -> some View {
        switch candidatePolicyPreview {
        case .incomplete:
            Text("Complete the blank provisional synthetic-policy fields before a local candidate run is available.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        case .results:
            Button("Run selected candidate locally") {
                historicalCandidateReplay = session.replay(
                    using: candidatePolicy,
                    policySignature: candidatePolicySignature
                )
            }
            if let historicalCandidateReplay {
                if historicalCandidateReplay.policySignature != candidatePolicySignature {
                    Label("Candidate changed — rerun required", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                } else {
                    LabeledContent("Hypothetical episode results", value: "\(historicalCandidateReplay.episodeResultCount)")
                    LabeledContent("Final lifecycle", value: historicalCandidateReplay.finalState?.rawValue ?? "No episode")
                    ForEach(historicalCandidateReplay.decisionCounts) { item in
                        LabeledContent("Hypothetical \(item.decision.rawValue)", value: "\(item.count)")
                    }
                    Text("Aggregate shadow result only. It does not assess treatment, recommend insulin, schedule a notification or alter any existing alert.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    @ViewBuilder
    private func candidateComparisonRows(_ comparison: AttentionEngineCandidatePolicy.Comparison) -> some View {
        ForEach(comparison.rows.filter { !$0.matches }) { row in
            VStack(alignment: .leading, spacing: 2) {
                Text(row.label).font(.footnote.weight(.semibold))
                Text(row.explanation)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private func candidateCatalogueReview(_ catalogue: AttentionEngineCandidatePolicy.CatalogueReview) -> some View {
        let hasMismatches = catalogue.mismatchCount > 0
        Label(
            "Six-trace catalogue: \(catalogue.matchCount) matching · \(catalogue.mismatchCount) mismatching",
            systemImage: hasMismatches ? "exclamationmark.triangle" : "checkmark.circle"
        )
        .foregroundStyle(hasMismatches ? .orange : .green)
        Text("A candidate cannot be selected from one favourable trace. Review each mismatch below, including missing and conflicting context, before any later local-only historical comparison.")
            .font(.footnote)
            .foregroundStyle(.secondary)

        let mismatchingTraces = catalogue.traces.filter { $0.comparison.mismatchCount > 0 }
        let unreviewed = candidateMismatchLedger.unreviewedTraceIDs(
            in: mismatchingTraces.map(\.traceID),
            policySignature: candidatePolicySignature
        )
        let reviewIsComplete = unreviewed.isEmpty
        Label(
            reviewIsComplete ? "Every mismatch classified — policy still unconfigured" : "\(unreviewed.count) mismatch traces not yet classified",
            systemImage: reviewIsComplete ? "checkmark.circle" : "exclamationmark.triangle"
        )
        .foregroundStyle(reviewIsComplete ? Color.secondary : Color.orange)
        ForEach(mismatchingTraces) { trace in
            Picker(trace.title, selection: mismatchDispositionBinding(for: trace.traceID)) {
                ForEach(AttentionCandidateMismatchDisposition.allCases) { disposition in
                    Text(disposition.rawValue).tag(disposition)
                }
            }
        }
        Text("Classification is temporary DEBUG bookkeeping, not a clinical explanation or a selection approval. Editing any candidate field resets these classifications.")
            .font(.footnote)
            .foregroundStyle(.secondary)
    }

    private func mismatchDispositionBinding(for traceID: String) -> Binding<AttentionCandidateMismatchDisposition> {
        Binding(
            get: { candidateMismatchLedger.disposition(for: traceID, policySignature: candidatePolicySignature) },
            set: { candidateMismatchLedger.record($0, for: traceID, policySignature: candidatePolicySignature) }
        )
    }

    private func refresh() {
        observation = dataSource?.snapshot()
        shadowHistory = AttentionEngineShadowHistoryStore.shared.load()
    }

    private func captureShadowObservation(_ observation: AttentionEngineObservationDataSource.Snapshot) {
        let assessment = AttentionEngineNoPolicy().assess(observation.engineObservation)
        _ = AttentionEngineShadowHistoryStore.shared.capture(
            observation: observation.engineObservation,
            assessment: assessment
        )
        refresh()
    }

    private func importHistoricalReplayFile(_ result: Result<[URL], Error>) {
        switch result {
        case .failure:
            historicalReplayPreview = .unreadableFile
            historicalCandidateReplay = nil
        case .success(let urls):
            guard let url = urls.first else {
                historicalReplayPreview = .unreadableFile
                historicalCandidateReplay = nil
                return
            }
            let hasAccess = url.startAccessingSecurityScopedResource()
            defer {
                if hasAccess { url.stopAccessingSecurityScopedResource() }
            }
            guard let csv = try? String(contentsOf: url, encoding: .utf8) else {
                historicalReplayPreview = .unreadableFile
                historicalCandidateReplay = nil
                return
            }
            historicalReplayPreview = AttentionHistoricalReplayInMemoryPreview.preview(csv: csv)
            historicalCandidateReplay = nil
        }
    }

    private func loadNightscoutConnectionStatus() {
        guard let connection = AttentionNightscoutConnectionStore.shared.load() else { return }
        nightscoutBaseURL = connection.baseURL.absoluteString
        nightscoutReadableToken = ""
        hasNightscoutConnection = true
        nightscoutConnectionMessage = "A read-only connection is saved securely on this device."
    }

    private func saveNightscoutConnection() {
        do {
            let baseURL = try AttentionNightscoutConnectionStore.shared.save(
                baseURLInput: nightscoutBaseURL,
                readableToken: nightscoutReadableToken
            )
            nightscoutBaseURL = baseURL.absoluteString
            nightscoutReadableToken = ""
            hasNightscoutConnection = true
            nightscoutConnectionTestResult = nil
            nightscoutConnectionMessage = "Read-only connection saved securely. No data was downloaded."
        } catch {
            nightscoutConnectionMessage = error.localizedDescription
        }
    }

    private func testNightscoutConnection() {
        guard let connection = AttentionNightscoutConnectionStore.shared.load() else {
            nightscoutConnectionTestResult = .invalidConfiguration
            return
        }
        nightscoutConnectionTestResult = .testing
        Task {
            let result = await AttentionNightscoutReadOnlyConnectionTest.test(connection)
            nightscoutConnectionTestResult = result
        }
    }

    private func decisionColor(_ decision: AttentionEpisodeDecision) -> Color {
        switch decision {
        case .quiet: return .secondary
        case .notify: return .orange
        case .escalate: return .red
        case .resolve: return .green
        }
    }

    private func policyField(_ title: String, value: Binding<String>) -> some View {
        TextField(title, text: value)
            .keyboardType(.decimalPad)
    }
}

private struct AttentionEngineSyntheticTraceEditor: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var trace: AttentionEngineSyntheticTrace

    var body: some View {
        NavigationStack {
            Form {
                Section("Trace") {
                    TextField("Name", text: $trace.title)
                    TextField("Purpose", text: $trace.summary, axis: .vertical)
                        .lineLimit(2...4)
                }

                ForEach($trace.samples) { $sample in
                    Section("T+\(sample.minuteOffset)m") {
                        TextField("Glucose (mg/dL)", value: $sample.glucoseMgDl, format: .number)
                            .keyboardType(.decimalPad)
                        Picker("Local context", selection: $sample.context) {
                            ForEach(AttentionEngineSyntheticTrace.Sample.Context.allCases) { context in
                                Text(context.rawValue).tag(context)
                            }
                        }
                        Toggle("Candidate episode", isOn: $sample.evidence.candidateExists)
                        Toggle("Persistent recovery", isOn: $sample.evidence.recoveryIsPersistent)
                        Toggle("Persistent resolution", isOn: $sample.evidence.resolutionIsPersistent)
                        Toggle("Attention would help", isOn: $sample.evidence.attentionWouldHelp)
                        Toggle("Material deterioration", isOn: $sample.evidence.materialDeterioration)
                        Toggle("Prior attention", isOn: $sample.evidence.priorAttention)
                    }
                }

                Section {
                    Button("Add reading") {
                        let minute = (trace.samples.last?.minuteOffset ?? -5) + 5
                        let glucose = trace.samples.last?.glucoseMgDl ?? 100
                        trace.samples.append(.init(minuteOffset: minute, glucoseMgDl: glucose, context: .none, evidence: .init()))
                    }
                }

                Section {
                    Text("This editor only changes an in-memory synthetic trace for this DEBUG session. It does not read or write CGM, Nightscout, treatment, or notification data.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Edit synthetic trace")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
