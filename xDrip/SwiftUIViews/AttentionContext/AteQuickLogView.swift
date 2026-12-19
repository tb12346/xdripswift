//
//  AteQuickLogView.swift
//  xdrip
//
//  The one-tap Ate confirmation and optional enrichment flow.
//

import SwiftUI

struct AteQuickLogView: View {
    @Environment(\.dismiss) private var dismiss

    let event: AttentionContextEvent
    let onLogFastInsulin: (Double, Date) -> Bool
    private let store = AttentionContextService.shared

    @State private var mealSize: AttentionContextEvent.MealSize?
    @State private var note = ""
    @State private var occurredAt: Date
    @State private var fastInsulinAmount = ""
    @State private var loggedFastInsulinAmount: Double?

    init(event: AttentionContextEvent, onLogFastInsulin: @escaping (Double, Date) -> Bool) {
        self.event = event
        self.onLogFastInsulin = onLogFastInsulin
        _mealSize = State(initialValue: event.mealSize)
        _note = State(initialValue: event.note ?? "")
        _occurredAt = State(initialValue: event.occurredAt)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 14) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 34))
                            .foregroundStyle(.green)
                        Text("Recorded")
                            .font(.title2.bold())
                    }
                    .frame(maxWidth: .infinity, alignment: .center)

                    if let loggedFastInsulinAmount {
                        Label("Logged \(loggedFastInsulinAmount.formatted()) U", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                            .frame(maxWidth: .infinity, alignment: .center)
                    } else {
                        TextField("Fast insulin", text: $fastInsulinAmount)
                            .keyboardType(.decimalPad)

                        Button("Log fast insulin") {
                            logFastInsulin()
                        }
                        .disabled(fastInsulinAmountValue == nil)
                        .frame(maxWidth: .infinity, alignment: .center)
                    }
                }

                Section("Carbs (optional)") {
                    Picker("Meal size", selection: $mealSize) {
                        Text("Not set").tag(AttentionContextEvent.MealSize?.none)
                        ForEach(AttentionContextEvent.MealSize.allCases) { size in
                            Text(size.title).tag(Optional(size))
                        }
                    }
                    .pickerStyle(.segmented)

                    Text("This records your meal context, not a carbohydrate amount.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section("When") {
                    DatePicker("Time", selection: $occurredAt, in: ...Date(), displayedComponents: [.date, .hourAndMinute])
                }

                Section("Note (optional)") {
                    TextField("What did you eat?", text: $note, axis: .vertical)
                        .lineLimit(3...6)
                }
            }
            .navigationTitle("Ate")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Undo", role: .destructive) {
                        store.undo(id: event.id)
                        dismiss()
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") {
                        store.updateAte(id: event.id, occurredAt: occurredAt, mealSize: mealSize, note: note)
                        dismiss()
                    }
                }
            }
        }
    }

    private var fastInsulinAmountValue: Double? {
        let amount = Double(fastInsulinAmount.replacingOccurrences(of: ",", with: "."))
        guard let amount, amount > 0 else { return nil }
        return amount
    }

    private func logFastInsulin() {
        guard let amount = fastInsulinAmountValue else { return }

        // Save the optional meal context first, then perform the explicit,
        // user-entered insulin write through the app's canonical treatment path.
        store.updateAte(id: event.id, occurredAt: occurredAt, mealSize: mealSize, note: note)
        guard onLogFastInsulin(amount, occurredAt) else { return }
        loggedFastInsulinAmount = amount
    }
}

/// Local-only exercise context. It deliberately records no insulin, carbs or
/// dose recommendation, and it is not uploaded as a treatment duration.
struct ExerciseQuickLogView: View {
    @Environment(\.dismiss) private var dismiss

    private enum EntryMode: String, CaseIterable, Identifiable {
        case now = "Now"
        case earlier = "Earlier"
        case done = "Done"

        var id: String { rawValue }
    }

    private let store = AttentionContextService.shared
    @State private var activeExercise: AttentionContextEvent?
    @State private var entryMode: EntryMode = .now
    @State private var start = Date.now.addingTimeInterval(-30 * 60)
    @State private var end = Date.now
    @State private var exerciseType: AttentionContextEvent.ExerciseType?

    init() {
        _activeExercise = State(initialValue: AttentionContextService.shared.activeExercise())
    }

    var body: some View {
        NavigationStack {
            Form {
                if let activeExercise {
                    Section {
                        Label("Exercise active", systemImage: "figure.run.circle.fill")
                            .foregroundStyle(.green)
                        TimelineView(.periodic(from: .now, by: 1)) { context in
                            Text("\(context.date.timeIntervalSince(activeExercise.occurredAt).formattedDuration) active")
                                .font(.title2.bold())
                                .frame(maxWidth: .infinity, alignment: .center)
                        }
                        Picker("Type", selection: $exerciseType) {
                            Text("Not set").tag(AttentionContextEvent.ExerciseType?.none)
                            ForEach(AttentionContextEvent.ExerciseType.allCases) { type in
                                Text(type.title).tag(Optional(type))
                            }
                        }
                        .pickerStyle(.segmented)
                        Button("Stop", role: .destructive) {
                            store.endExercise(id: activeExercise.id, type: exerciseType)
                            dismiss()
                        }
                        .frame(maxWidth: .infinity, alignment: .center)
                    }
                } else {
                    Section {
                        Picker("When", selection: $entryMode) {
                            ForEach(EntryMode.allCases) { mode in
                                Text(mode.rawValue).tag(mode)
                            }
                        }
                        .pickerStyle(.segmented)

                        Picker("Type", selection: $exerciseType) {
                            Text("Not set").tag(AttentionContextEvent.ExerciseType?.none)
                            ForEach(AttentionContextEvent.ExerciseType.allCases) { type in
                                Text(type.title).tag(Optional(type))
                            }
                        }
                        .pickerStyle(.segmented)
                    }

                    if entryMode == .now {
                        Section {
                            Button("Start") {
                                activeExercise = store.recordExercise(start: .now, type: exerciseType)
                            }
                            .frame(maxWidth: .infinity, alignment: .center)
                        }
                    } else {
                        Section("When") {
                            DatePicker("Start", selection: $start, in: ...Date(), displayedComponents: [.date, .hourAndMinute])
                            DatePicker("End", selection: $end, in: start...Date(), displayedComponents: [.date, .hourAndMinute])
                        }
                        Section {
                            Button("Log exercise") {
                                _ = store.recordExercise(start: start, end: end, type: exerciseType)
                                dismiss()
                            }
                            .frame(maxWidth: .infinity, alignment: .center)
                        }
                    }
                }
            }
            .navigationTitle("Exercise")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

private extension TimeInterval {
    var formattedDuration: String {
        let totalMinutes = max(0, Int(self) / 60)
        return totalMinutes >= 60
            ? "\(totalMinutes / 60)h \(totalMinutes % 60)m"
            : "\(totalMinutes)m"
    }
}

/// Editors for the local timeline context rows. These deliberately edit only
/// user-entered context and never create carbohydrate or exercise treatments.
struct AteContextEditView: View {
    @Environment(\.dismiss) private var dismiss
    let event: AttentionContextEvent
    private let store = AttentionContextService.shared

    @State private var mealSize: AttentionContextEvent.MealSize?
    @State private var note: String
    @State private var occurredAt: Date

    init(event: AttentionContextEvent) {
        self.event = event
        _mealSize = State(initialValue: event.mealSize)
        _note = State(initialValue: event.note ?? "")
        _occurredAt = State(initialValue: event.occurredAt)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Food") {
                    Picker("Estimate carb amount", selection: $mealSize) {
                        Text("?").tag(AttentionContextEvent.MealSize?.none)
                        ForEach(AttentionContextEvent.MealSize.allCases) { size in
                            Text(size.title).tag(Optional(size))
                        }
                    }
                    .pickerStyle(.segmented)
                }
                Section("When") {
                    DatePicker("Time", selection: $occurredAt, in: ...Date(), displayedComponents: [.date, .hourAndMinute])
                }
                Section("Note") {
                    TextField("What did you eat?", text: $note, axis: .vertical)
                        .lineLimit(3...6)
                }
            }
            .navigationTitle("Edit food")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Save") {
                        store.updateAte(id: event.id, occurredAt: occurredAt, mealSize: mealSize, note: note)
                        dismiss()
                    }
                }
            }
        }
    }
}

struct ExerciseContextEditView: View {
    @Environment(\.dismiss) private var dismiss
    let event: AttentionContextEvent
    private let store = AttentionContextService.shared

    @State private var start: Date
    @State private var end: Date
    @State private var isCompleted: Bool
    @State private var exerciseType: AttentionContextEvent.ExerciseType?

    init(event: AttentionContextEvent) {
        self.event = event
        _start = State(initialValue: event.occurredAt)
        _end = State(initialValue: event.endedAt ?? .now)
        _isCompleted = State(initialValue: event.endedAt != nil)
        _exerciseType = State(initialValue: event.exerciseType)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Exercise") {
                    Picker("Type", selection: $exerciseType) {
                        Text("Not set").tag(AttentionContextEvent.ExerciseType?.none)
                        ForEach(AttentionContextEvent.ExerciseType.allCases) { type in
                            Text(type.title).tag(Optional(type))
                        }
                    }
                    .pickerStyle(.segmented)
                    Picker("Status", selection: $isCompleted) {
                        Text("Active").tag(false)
                        Text("Done").tag(true)
                    }
                    .pickerStyle(.segmented)
                }
                Section("When") {
                    DatePicker("Start", selection: $start, in: ...Date(), displayedComponents: [.date, .hourAndMinute])
                    if isCompleted {
                        DatePicker("End", selection: $end, in: start...Date(), displayedComponents: [.date, .hourAndMinute])
                    }
                }
            }
            .navigationTitle("Edit exercise")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Save") {
                        store.updateExercise(id: event.id, start: start, end: isCompleted ? end : nil, type: exerciseType)
                        dismiss()
                    }
                }
            }
        }
    }
}

struct UnifiedTreatmentDraft {
    let ate: Bool
    let mealSize: AttentionContextEvent.MealSize?
    let foodTime: Date
    let foodNote: String
    let fastInsulin: Double?
    let longInsulin: Double?
    let insulinTime: Date
    let exerciseEnabled: Bool
    let exerciseType: AttentionContextEvent.ExerciseType?
    let exerciseWhen: String
    let exerciseStart: Date
    let exerciseEnd: Date
    let bgCheck: Double?
}

struct UnifiedTreatmentEntryView: View {
    @Environment(\.dismiss) private var dismiss

    let onLog: (UnifiedTreatmentDraft) -> Void
    let onCancel: () -> Void

    @State private var ate = false
    @State private var mealSize: AttentionContextEvent.MealSize?
    @State private var eventTime = Date.now
    @State private var foodNote = ""
    @State private var fastInsulin = ""
    @State private var longInsulin = ""
    @State private var exerciseEnabled = false
    @State private var exerciseTypeKey = "Not set"
    @State private var exerciseWhen = "Now"
    @State private var bgCheck = ""

    // Match the Treatments timeline: black canvas, lighter charcoal rows and
    // the app's restrained food/orange, insulin/blue and action/yellow accents.
    private let rowBackground = Color(white: 0.18)

    var body: some View {
        NavigationStack {
            Form {
                foodSection
                insulinSection
                exerciseSection
                timeSection
                moreSection
                bottomClearanceSection
            }
            .navigationTitle("New Treatment")
            .navigationBarTitleDisplayMode(.inline)
            .scrollContentBackground(.hidden)
            .background(Color.black)
            .foregroundStyle(Color(.colorPrimary))
            .tint(.yellow)
            .listRowSeparatorTint(Color.white.opacity(0.12))
            .toolbarBackground(Color.black, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .preferredColorScheme(.dark)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Cancel") {
                        onCancel()
                        dismiss()
                    }
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            HStack {
                Spacer()
                logButton
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
        }
        .background(Color.black)
        .environment(\.colorScheme, .dark)
        .preferredColorScheme(.dark)
    }

    private var foodSection: some View {
        // Compact, single-line header makes clear that S/M/L describes the
        // estimated carbohydrate amount, not the physical size of the meal.
        Section {
            HStack(spacing: 8) {
                mealButton("?", size: nil)
                mealButton("S", size: .small)
                mealButton("M", size: .medium)
                mealButton("L", size: .large)
            }
            TextField("Note", text: $foodNote)
        } header: {
            HStack(spacing: 6) {
                Text("Food")
                    .font(.headline)
                    .foregroundStyle(Color(.colorPrimary))
                Text("Estimate carb amount")
                    .font(.subheadline)
                    .foregroundStyle(Color(.colorSecondary))
            }
            .textCase(nil)
        }
        .listRowBackground(rowBackground)
    }

    private var insulinSection: some View {
        Section("Insulin") {
            amountRow(title: "Fast insulin", amount: $fastInsulin, presets: [2, 3, 4])
            if UserDefaults.standard.fastInsulinProduct != .notSet {
                Text(UserDefaults.standard.fastInsulinProduct.rawValue)
                    .font(.footnote)
                    .foregroundStyle(Color(.colorSecondary))
            }
            amountRow(title: "Long insulin", amount: $longInsulin, presets: [10, 12, 14])
        }
        .listRowBackground(rowBackground)
        .tint(.blue)
    }

    private var exerciseSection: some View {
        Section("Exercise") {
            HStack(spacing: 8) {
                exerciseButton("Active", when: "Now")
                exerciseButton("Done", when: "Done")
            }
            if exerciseEnabled {
                Text(exerciseStatusText)
                    .font(.footnote)
                    .foregroundStyle(Color(.colorSecondary))
                Picker("Type", selection: $exerciseTypeKey) {
                    Text("Not set").tag("Not set")
                    Text("Cardio").tag("Cardio")
                    Text("Strength").tag("Strength")
                    Text("Mixed").tag("Mixed")
                }
                .pickerStyle(.segmented)
                .tint(.pink)
            }
        }
        .listRowBackground(rowBackground)
    }

    private var moreSection: some View {
        Section("More") {
            amountRow(title: "BG check", amount: $bgCheck, unit: UserDefaults.standard.bloodGlucoseUnitIsMgDl ? "mg/dL" : "mmol")
        }
        .listRowBackground(rowBackground)
        .tint(Color(.colorSecondary))
    }

    private var timeSection: some View {
        Section("Time") {
            DatePicker("Time", selection: $eventTime, in: ...Date(), displayedComponents: [.date, .hourAndMinute])
                .datePickerStyle(.wheel)
                .labelsHidden()
        }
        .listRowBackground(rowBackground)
        .tint(.yellow)
    }

    private var logButton: some View {
        Button {
            onLog(draft)
            dismiss()
        } label: {
            Label("Log", systemImage: "checkmark")
                .font(.headline)
                .frame(minWidth: 112, minHeight: 52)
        }
        .buttonStyle(.borderedProminent)
        .tint(.yellow)
        .foregroundStyle(.black)
        .disabled(!hasSomethingToLog)
    }

    private var bottomClearanceSection: some View {
        Section {
            Color.clear
                .frame(height: 64)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
        }
    }

    private var draft: UnifiedTreatmentDraft {
        UnifiedTreatmentDraft(
            ate: ate,
            mealSize: mealSize,
            foodTime: eventTime,
            foodNote: foodNote,
            fastInsulin: positiveNumber(fastInsulin),
            longInsulin: positiveNumber(longInsulin),
            insulinTime: eventTime,
            exerciseEnabled: exerciseEnabled,
            exerciseType: selectedExerciseType,
            exerciseWhen: exerciseWhen,
            exerciseStart: eventTime,
            exerciseEnd: .now,
            bgCheck: positiveNumber(bgCheck)
        )
    }

    private var hasSomethingToLog: Bool {
        ate || positiveNumber(fastInsulin) != nil || positiveNumber(longInsulin) != nil || exerciseEnabled || positiveNumber(bgCheck) != nil
    }

    private var selectedExerciseType: AttentionContextEvent.ExerciseType? {
        switch exerciseTypeKey {
        case "Cardio": .cardio
        case "Strength": .strength
        case "Mixed": .mixed
        default: nil
        }
    }

    private var exerciseStatusText: String {
        switch exerciseWhen {
        case "Done": "Started at the shared time · ends now"
        default: "Active since the shared time"
        }
    }

    private func mealButton(_ title: String, size: AttentionContextEvent.MealSize?) -> some View {
        let isSelected = ate && mealSize == size
        return Button(title) {
            if isSelected {
                ate = false
                mealSize = nil
            } else {
                ate = true
                mealSize = size
            }
        }
        .buttonStyle(.borderedProminent)
        .tint(isSelected ? .green : Color(white: 0.25))
        .frame(maxWidth: .infinity)
    }

    private func exerciseButton(_ title: String, when: String) -> some View {
        let isSelected = exerciseEnabled && exerciseWhen == when
        let selectedColour: Color = when == "Now" ? .orange : .green
        return Button {
            if isSelected {
                exerciseEnabled = false
            } else {
                exerciseEnabled = true
                exerciseWhen = when
            }
        } label: {
            Text(title)
                .foregroundStyle(isSelected ? Color.black : Color(.colorPrimary))
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .tint(isSelected ? selectedColour : Color(white: 0.25))
    }

    private func positiveNumber(_ text: String) -> Double? {
        guard let value = Double(text.replacingOccurrences(of: ",", with: ".")), value > 0 else { return nil }
        return value
    }

    private func amountRow(title: String, amount: Binding<String>, unit: String = "U", presets: [Double] = []) -> some View {
        HStack {
            Text(title)
                .foregroundStyle(Color(.colorPrimary))
            Spacer(minLength: 8)
            ForEach(presets, id: \.self) { value in
                Button(presetLabel(for: value)) {
                    amount.wrappedValue = presetLabel(for: value)
                }
                .buttonStyle(.bordered)
                .tint(.blue)
                .frame(minWidth: 30)
            }
            TextField("0", text: amount)
                .multilineTextAlignment(.trailing)
                .foregroundStyle(Color(.colorPrimary))
                .keyboardType(.decimalPad)
                .frame(width: presets.isEmpty ? 100 : 42)
            Text(unit)
                .foregroundStyle(Color(.colorSecondary))
        }
    }

    private func presetLabel(for value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0)))
    }
}
