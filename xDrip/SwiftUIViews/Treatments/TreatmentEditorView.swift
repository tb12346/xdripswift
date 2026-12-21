//
//  TreatmentEditorView.swift
//  xdrip
//
//  Created by Paul Plant on 18/6/26.
//  Copyright © 2026 Johan Degraeve. All rights reserved.
//

import Foundation
import SwiftUI

/// Presents treatment type selection for new entries, or opens an existing entry directly.
struct TreatmentEditorContainerView: View {
    let coreDataManager: CoreDataManager
    let editorState: TreatmentEditorState
    let onSave: () -> Void
    let onCancel: () -> Void

    var body: some View {
        NavigationStack {
            switch editorState {
            case .add:
                List {
                    Section(Texts_TreatmentsView.treatmentType) {
                        ForEach(TreatmentEditorViewModel.supportedTreatmentTypes, id: \.rawValue) { treatmentType in
                            NavigationLink {
                                TreatmentEditorScreen(
                                    coreDataManager: coreDataManager,
                                    treatmentToEdit: nil,
                                    initialType: treatmentType,
                                    onSave: onSave
                                )
                            } label: {
                                HStack(spacing: 12) {
                                    treatmentType.iconView()
                                        .frame(width: 24)
                                        .accessibilityHidden(true)
                                    Text(treatmentType.asString())
                                        .foregroundStyle(ConstantsAppColors.rowTitleText)
                                }
                            }
                        }
                    }
                }
                .listStyle(.insetGrouped)
                .ipadReadableContentWidth(720)
                .navigationTitle(Texts_TreatmentsView.addTreatmentTitle)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .navigationBarLeading) {
                        Button(Texts_Common.Cancel, action: onCancel)
                            .foregroundStyle(ConstantsAppColors.toolbarNeutralAction)
                    }
                }
            case .edit(let treatment):
                // A stale or deleted row must not open an empty editor in add mode.
                if let entry = TreatmentEntryAccessor(coreDataManager: coreDataManager)
                    .getTreatment(objectID: treatment.objectID), !entry.isDeleted, !entry.treatmentdeleted {
                    TreatmentEditorScreen(
                        coreDataManager: coreDataManager,
                        treatmentToEdit: entry,
                        onSave: onSave,
                        onCancel: onCancel
                    )
                } else {
                    Text(Texts_TreatmentsView.noTreatmentsToShow)
                        .navigationTitle(Texts_TreatmentsView.editTreatmentTitle)
                        .toolbar {
                            ToolbarItem(placement: .navigationBarLeading) {
                                Button(Texts_Common.Cancel, action: onCancel)
                            }
                        }
                }
            }
        }
        .colorScheme(.dark)
    }
}

/// Owns a separate draft for each entry form, so choosing another type starts fresh.
private struct TreatmentEditorScreen: View {
    @StateObject private var viewModel: TreatmentEditorViewModel

    let onSave: () -> Void
    let onCancel: (() -> Void)?

    init(
        coreDataManager: CoreDataManager,
        treatmentToEdit: TreatmentEntry?,
        initialType: TreatmentType = .Carbs,
        onSave: @escaping () -> Void,
        onCancel: (() -> Void)? = nil
    ) {
        _viewModel = StateObject(wrappedValue: TreatmentEditorViewModel(
            coreDataManager: coreDataManager,
            treatmentToEdit: treatmentToEdit,
            initialType: initialType
        ))
        self.onSave = onSave
        self.onCancel = onCancel
    }

    var body: some View {
        TreatmentEditorView(
            viewModel: viewModel,
            onDelete: {
                if viewModel.deleteTreatment() {
                    onSave()
                }
            }
        )
        .navigationTitle(viewModel.navigationTitle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let onCancel = onCancel {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button(Texts_Common.Cancel, action: onCancel)
                        .foregroundStyle(ConstantsAppColors.toolbarNeutralAction)
                }
            }

            ToolbarItem(placement: .navigationBarTrailing) {
                Button(Texts_TreatmentsView.saveTreatment) {
                    if viewModel.saveTreatment() {
                        onSave()
                    }
                }
                .tint(ConstantsAppColors.toolbarAction)
                .disabled(!viewModel.canSaveTreatment)
            }
        }
    }
}

/// Native form used to add or edit a treatment.
struct TreatmentEditorView: View {
    // MARK: - private properties

    @ObservedObject var viewModel: TreatmentEditorViewModel

    let onDelete: (() -> Void)?

    // MARK: - SwiftUI views

    var body: some View {
        Form {
            Section(footer: editorFooterView()) {
                HStack {
                    Text(Texts_TreatmentsView.type)
                    Spacer()
                    HStack(spacing: 8) {
                        viewModel.selectedType.iconView()
                            .accessibilityHidden(true)
                        Text(viewModel.selectedType.asString())
                            .foregroundStyle(Color(.colorSecondary))
                    }
                }

                DatePicker(selection: $viewModel.selectedDate, in: ...viewModel.latestSelectableDate, displayedComponents: [.date, .hourAndMinute]) {
                    Text(Texts_BgReadings.date)
                        .foregroundStyle(Color(.colorPrimary))
                }
                .foregroundStyle(Color(.colorSecondary))

                if viewModel.showsNumericValueEditor {
                    LabeledContent(Texts_TreatmentsView.value) {
                        HStack(spacing: 6) {
                            TextField(viewModel.valuePlaceholder, text: $viewModel.enteredValue)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                                .textFieldStyle(.plain)
                                .foregroundStyle(Color(.colorSecondary))
                                .frame(maxWidth: .infinity, alignment: .trailing)

                            Text(viewModel.unitText)
                                .foregroundStyle(Color(.colorTertiary))
                        }
                    }
                }

                if viewModel.selectedType == .BasalInjection {
                    LabeledContent(Texts_TreatmentsView.insulinDescription) {
                        TextField(Texts_TreatmentsView.insulinDescriptionPlaceholder, text: $viewModel.enteredInsulinDescription)
                            .multilineTextAlignment(.trailing)
                            .textFieldStyle(.plain)
                            .foregroundStyle(Color(.colorSecondary))
                    }
                }

                if viewModel.showsNotesEditor {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(Texts_TreatmentsView.notes)
                        TextEditor(text: $viewModel.enteredNotesValue)
                            .frame(minHeight: 120)
                            .padding(6)
                            .background(ConstantsAppColors.groupedBackground)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                            .foregroundStyle(Color(.colorSecondary))
                            .overlay(alignment: .topLeading) {
                                if viewModel.enteredNotesValue.isEmpty {
                                    Text(Texts_TreatmentsView.notePlaceholder)
                                        .foregroundStyle(Color(.placeholderText))
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 14)
                                }
                            }
                    }
                }
            }

            Section {
                LabeledContent(Texts_TreatmentsView.enteredBy) {
                    TextField(Texts_Common.unknown, text: $viewModel.enteredByValue)
                        .multilineTextAlignment(.trailing)
                        .textFieldStyle(.plain)
                        .foregroundStyle(Color(.colorSecondary))
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
            }

            if let onDelete = onDelete, !viewModel.isAddMode {
                Section {
                    Button(role: .destructive, action: onDelete) {
                        Text(Texts_TreatmentsView.deleteTreatment)
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .colorScheme(.dark)
        .ipadReadableContentWidth(720)
        .alert(item: $viewModel.alertMessage) { message in
            Alert(
                title: Text(message.title),
                message: Text(message.message),
                dismissButton: .default(Text(Texts_Common.Ok))
            )
        }
        .onAppear {
            viewModel.validateSelectedDateIfNeeded()
        }
        .onChange(of: viewModel.selectedType) { _ in
            viewModel.validateSelectedDateIfNeeded()
        }
        .onChange(of: viewModel.selectedDate) { _ in
            viewModel.validateSelectedDateIfNeeded()
        }
    }

    @ViewBuilder private func editorFooterView() -> some View {
        if viewModel.selectedType == .BasalInjection, viewModel.didPrefillBasalInjection {
            Text(Texts_TreatmentsView.basalInjectionCopiedFooter)
        }

        if let helperText = viewModel.helperText {
            Text(helperText)
                .foregroundStyle(Color(.systemRed))
        }
    }
}

/// Direct, explicit insulin entry used from Home while the broader attention
/// context flow is ported to V7. It only fills user-editable values and then
/// delegates each write to the established treatment editor model.
struct QuickTreatmentEntryView: View {
    private enum FoodChoice: String, CaseIterable, Identifiable {
        case unknown = "?", small = "S", medium = "M", large = "L"
        var id: String { rawValue }

        var mealSize: AttentionContextEvent.MealSize? {
            switch self {
            case .unknown: return nil
            case .small: return .small
            case .medium: return .medium
            case .large: return .large
            }
        }
    }

    private enum ExerciseChoice: String, CaseIterable, Identifiable {
        case active = "Active", done = "Done"
        var id: String { rawValue }
    }

    @Environment(\.dismiss) private var dismiss

    let onSaved: () -> Void

    @StateObject private var fastInsulinWriter: TreatmentEditorViewModel
    @StateObject private var longInsulinWriter: TreatmentEditorViewModel
    @State private var fastInsulin = ""
    @State private var longInsulin = ""
    @State private var occurredAt = Date()
    @State private var foodChoice: FoodChoice?
    @State private var exerciseChoice: ExerciseChoice?
    @State private var exerciseType: AttentionContextEvent.ExerciseType?
    @State private var longInsulinName = UserDefaults.standard.lastBasalInjectionInsulinDescription
    @State private var confirmation: String?
    @State private var loggedInsulin = false
    @State private var contextSaveFailed = false

    private let coreDataManager: CoreDataManager

    init(coreDataManager: CoreDataManager, onSaved: @escaping () -> Void) {
        self.onSaved = onSaved
        self.coreDataManager = coreDataManager
        _fastInsulinWriter = StateObject(wrappedValue: TreatmentEditorViewModel(
            coreDataManager: coreDataManager,
            treatmentToEdit: nil
        ))
        _longInsulinWriter = StateObject(wrappedValue: TreatmentEditorViewModel(
            coreDataManager: coreDataManager,
            treatmentToEdit: nil
        ))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Food")
                        Text("Estimate carb amount")
                            .font(.subheadline)
                            .foregroundStyle(Color(.colorSecondary))
                        Picker("Food", selection: $foodChoice) {
                            ForEach(FoodChoice.allCases) { choice in
                                Text(choice.rawValue).tag(Optional(choice))
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                    }
                }

                Section("Insulin") {
                    amountRow(title: "Fast insulin", amount: $fastInsulin, shortcuts: [2, 3, 4])
                    amountRow(title: "Long insulin", amount: $longInsulin, shortcuts: [10, 12, 14])
                    if longAmount != nil {
                        TextField("Long insulin name, e.g. Tresiba", text: $longInsulinName)
                            .textInputAutocapitalization(.words)
                    }
                }

                Section("Exercise") {
                    Picker("Exercise", selection: $exerciseChoice) {
                        ForEach(ExerciseChoice.allCases) { choice in
                            Text(choice.rawValue).tag(Optional(choice))
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)

                    if exerciseChoice != nil {
                        Picker("Type", selection: $exerciseType) {
                            Text("Type").tag(AttentionContextEvent.ExerciseType?.none)
                            ForEach(AttentionContextEvent.ExerciseType.allCases) { type in
                                Text(type.title).tag(Optional(type))
                            }
                        }
                        .pickerStyle(.segmented)
                    }
                }

                Section("When") {
                    DatePicker("Time", selection: $occurredAt, in: ...Date(), displayedComponents: [.date, .hourAndMinute])
                }

                Section {
                    Button(action: log) {
                        Text("Log")
                            .frame(maxWidth: .infinity)
                    }
                    .disabled(!canLog)
                } footer: {
                    Text("Amounts are entered by you. This screen does not calculate or recommend a dose.")
                }

                if let confirmation {
                    Section {
                        Label(confirmation, systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                        if loggedInsulin {
                            // Re-read while the sheet is open so the line follows the sync.
                            TimelineView(.periodic(from: .now, by: 2)) { _ in
                                let status = TreatmentSyncStatus.current(coreDataManager: coreDataManager)
                                Text(status.message)
                                    .font(.footnote)
                                    .foregroundStyle(status.isProblem ? Color.orange : Color(.colorSecondary))
                            }
                        }
                    }
                }
            }
            .navigationTitle("New treatment")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button(Texts_Common.Cancel) { dismiss() }
                        .foregroundStyle(ConstantsAppColors.toolbarNeutralAction)
                }
            }
            .alert(item: $fastInsulinWriter.alertMessage) { message in
                Alert(title: Text(message.title), message: Text(message.message), dismissButton: .default(Text(Texts_Common.Ok)))
            }
            .alert("Couldn’t record context", isPresented: $contextSaveFailed) {
                Button(Texts_Common.Ok, role: .cancel) {}
            } message: {
                Text("Food and exercise context was not saved. No insulin treatment was recorded.")
            }
        }
        .colorScheme(.dark)
    }

    @ViewBuilder private func amountRow(title: String, amount: Binding<String>, shortcuts: [Int]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                TextField(title, text: amount)
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                Text(Texts_TreatmentsView.insulinUnit)
                    .foregroundStyle(Color(.colorSecondary))
            }

            HStack(spacing: 8) {
                ForEach(shortcuts, id: \.self) { shortcut in
                    Button("\(shortcut)") {
                        amount.wrappedValue = String(shortcut)
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
    }

    private var fastAmount: Double? { normalizedAmount(fastInsulin) }
    private var longAmount: Double? { normalizedAmount(longInsulin) }
    private var trimmedLongInsulinName: String {
        longInsulinName.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    private var canLog: Bool {
        let hasSomething = fastAmount != nil || longAmount != nil || foodChoice != nil || exerciseChoice != nil
        // Long-acting insulin is stored as a basal injection, which needs the insulin's name.
        return hasSomething && (longAmount == nil || !trimmedLongInsulinName.isEmpty)
    }

    private func normalizedAmount(_ value: String) -> Double? {
        guard let amount = Double(value.replacingOccurrences(of: ",", with: ".")), amount > 0 else {
            return nil
        }
        return amount
    }

    private func log() {
        // Prepare and validate every insulin entry before saving anything, so one invalid
        // entry cannot leave the others half-logged.
        if let fastAmount {
            fastInsulinWriter.selectedType = .Insulin
            fastInsulinWriter.selectedDate = occurredAt
            fastInsulinWriter.enteredValue = String(fastAmount)
            guard fastInsulinWriter.canSaveTreatment else { return }
        }

        if let longAmount {
            longInsulinWriter.selectedType = .BasalInjection
            longInsulinWriter.selectedDate = occurredAt
            longInsulinWriter.enteredValue = String(longAmount)
            longInsulinWriter.enteredInsulinDescription = trimmedLongInsulinName
            guard longInsulinWriter.canSaveTreatment else { return }
        }

        guard saveContext() else {
            contextSaveFailed = true
            return
        }

        if fastAmount != nil {
            guard fastInsulinWriter.saveTreatment() else { return }
        }

        if longAmount != nil {
            guard longInsulinWriter.saveTreatment() else { return }
        }

        loggedInsulin = fastAmount != nil || longAmount != nil
        confirmation = "Logged"
        onSaved()
    }

    private func saveContext() -> Bool {
        let service = AttentionContextService.shared

        if let foodChoice,
           !service.recordAte(at: occurredAt, size: foodChoice.mealSize) {
            return false
        }

        if let exerciseChoice {
            switch exerciseChoice {
            case .active:
                guard service.startExercise(at: occurredAt, type: exerciseType) else { return false }
            case .done:
                guard service.finishExercise(at: occurredAt, type: exerciseType) else { return false }
            }
        }

        return true
    }
}
