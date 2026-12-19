//
//  TreatmentEditorView.swift
//  xdrip
//
//  Created by Paul Plant on 18/6/26.
//  Copyright © 2026 Johan Degraeve. All rights reserved.
//

import Foundation
import SwiftUI

/// Owns one treatment editor model for the lifetime of its sheet.
struct TreatmentEditorContainerView: View {
    // MARK: - private properties

    let onSave: () -> Void
    let onCancel: () -> Void

    @StateObject private var viewModel: TreatmentEditorViewModel

    // MARK: - initialization

    init(
        coreDataManager: CoreDataManager,
        editorState: TreatmentEditorState,
        onSave: @escaping () -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.onSave = onSave
        self.onCancel = onCancel

        switch editorState {
        case .add:
            _viewModel = StateObject(
                wrappedValue: TreatmentEditorViewModel(coreDataManager: coreDataManager, treatmentToEdit: nil)
            )
        case .edit(let treatment):
            let treatmentEntryAccessor = TreatmentEntryAccessor(coreDataManager: coreDataManager)
            let treatmentEntry = treatmentEntryAccessor.getTreatment(objectID: treatment.objectID)
            _viewModel = StateObject(
                wrappedValue: TreatmentEditorViewModel(
                    coreDataManager: coreDataManager,
                    treatmentToEdit: treatmentEntry
                )
            )
        }
    }

    // MARK: - SwiftUI views

    var body: some View {
        NavigationStack {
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
                ToolbarItem(placement: .navigationBarLeading) {
                    Button(Texts_Common.Cancel) {
                        onCancel()
                    }
                    .foregroundStyle(ConstantsAppColors.toolbarNeutralAction)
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
        .colorScheme(.dark)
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
                if viewModel.isAddMode {
                    Menu {
                        ForEach(TreatmentEditorViewModel.supportedTreatmentTypes, id: \.rawValue) { treatmentType in
                            Button {
                                viewModel.selectedType = treatmentType
                            } label: {
                                if viewModel.selectedType == treatmentType {
                                    Label(treatmentType.asString(), systemImage: "checkmark")
                                } else {
                                    Text(treatmentType.asString())
                                }
                            }
                        }
                    } label: {
                        conventionalMenuLabel(
                            title: Texts_TreatmentsView.type,
                            value: viewModel.selectedType.asString()
                        )
                    }
                    .buttonStyle(.plain)
                } else {
                    HStack {
                        Text(Texts_TreatmentsView.type)
                        Spacer()
                        Text(viewModel.selectedType.asString())
                            .foregroundStyle(Color(.colorSecondary))
                    }
                }

                DatePicker(selection: $viewModel.selectedDate, displayedComponents: [.date, .hourAndMinute]) {
                    Text(Texts_BgReadings.date)
                }

                if viewModel.showsNumericValueEditor {
                    LabeledContent(Texts_TreatmentsView.value) {
                        HStack(spacing: 6) {
                            TextField(viewModel.valuePlaceholder, text: $viewModel.enteredValue)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                                .textFieldStyle(.plain)
                                .foregroundStyle(Color(.colorPrimary))
                                .frame(minWidth: 72, maxWidth: 96, alignment: .trailing)

                            Text(viewModel.unitText)
                                .foregroundStyle(Color(.colorSecondary))
                        }
                        .fixedSize(horizontal: true, vertical: false)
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
                            .foregroundStyle(Color(.colorPrimary))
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
                        .foregroundStyle(Color(.colorPrimary))
                        .frame(minWidth: 120, maxWidth: 220, alignment: .trailing)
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
        .onChange(of: viewModel.selectedType) { _ in
            viewModel.validateSelectedDateIfNeeded()
        }
        .onChange(of: viewModel.selectedDate) { _ in
            viewModel.validateSelectedDateIfNeeded()
        }
    }

    private func conventionalMenuLabel(title: String, value: String) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .foregroundStyle(ConstantsAppColors.rowTitleText)
            Spacer(minLength: 8)
            Text(value)
                .foregroundStyle(ConstantsAppColors.rowDetailText)
            Image(systemName: "chevron.up.chevron.down")
                .font(.caption.weight(.semibold))
                .foregroundStyle(ConstantsAppColors.rowDetailText)
        }
        .contentShape(Rectangle())
    }

    @ViewBuilder private func editorFooterView() -> some View {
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
    @State private var confirmation: String?
    @State private var contextSaveFailed = false

    init(coreDataManager: CoreDataManager, onSaved: @escaping () -> Void) {
        self.onSaved = onSaved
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
    private var canLog: Bool {
        fastAmount != nil || longAmount != nil || foodChoice != nil || exerciseChoice != nil
    }

    private func normalizedAmount(_ value: String) -> Double? {
        guard let amount = Double(value.replacingOccurrences(of: ",", with: ".")), amount > 0 else {
            return nil
        }
        return amount
    }

    private func log() {
        guard saveContext() else {
            contextSaveFailed = true
            return
        }

        if let fastAmount {
            fastInsulinWriter.selectedType = .Insulin
            fastInsulinWriter.selectedDate = occurredAt
            fastInsulinWriter.enteredValue = String(fastAmount)
            guard fastInsulinWriter.saveTreatment() else { return }
        }

        if let longAmount {
            longInsulinWriter.selectedType = .LongActingInsulin
            longInsulinWriter.selectedDate = occurredAt
            longInsulinWriter.enteredValue = String(longAmount)
            guard longInsulinWriter.saveTreatment() else { return }
        }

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
