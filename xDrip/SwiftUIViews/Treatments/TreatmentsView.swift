//
//  TreatmentsView.swift
//  xdrip
//
//  Created by Paul Plant on 18/6/26.
//  Copyright © 2026 Johan Degraeve. All rights reserved.
//

import Foundation
import SwiftUI
import Combine

/// Owns the treatment list model and presents the add/edit sheet.
struct TreatmentsView: View {
    // MARK: - private properties

    @StateObject private var viewModel: TreatmentsViewModel
    @State private var treatmentEditorState: TreatmentEditorState?
    @State private var contextEventToEdit: AttentionContextEvent?
    @State private var showingAttentionEngineDebug = false

    // MARK: - initialization

    init(coreDataManager: CoreDataManager) {
        _viewModel = StateObject(wrappedValue: TreatmentsViewModel(coreDataManager: coreDataManager))
    }

    // MARK: - SwiftUI views

    var body: some View {
        TreatmentsListView(
            viewModel: viewModel,
            onAddTreatment: {
                treatmentEditorState = .add
            },
            onSelectTreatment: { treatment in
                treatmentEditorState = .edit(treatment)
            },
            onSelectContextEvent: { event in
                contextEventToEdit = event
            },
            onShowAttentionEngineDebug: { showingAttentionEngineDebug = true }
        )
        .sheet(item: $treatmentEditorState) { editorState in
            TreatmentEditorContainerView(
                coreDataManager: viewModel.coreDataManager,
                editorState: editorState,
                onSave: {
                    viewModel.reloadTreatments()
                    treatmentEditorState = nil
                },
                onCancel: {
                    treatmentEditorState = nil
                }
            )
        }
        .sheet(item: $contextEventToEdit) { event in
            AttentionContextEditorView(event: event) {
                contextEventToEdit = nil
            }
        }
        .sheet(isPresented: $showingAttentionEngineDebug) {
            AttentionEngineDebugView(coreDataManager: viewModel.coreDataManager)
        }
        .onAppear {
            AttentionEngineShadowRecorder.shared.start(coreDataManager: viewModel.coreDataManager)
        }
    }
}

/// Displays treatments for one day with the persisted treatment filters.
struct TreatmentsListView: View {
    // MARK: - private properties

    @ObservedObject var viewModel: TreatmentsViewModel
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.scenePhase) private var scenePhase
    @State private var showScrollToTopButton = false
    @State private var contextEvents: [AttentionContextEvent] = []
    private let topScrollAnchorID = "treatmentsTop"
    private let scrollToTopButtonThresholdIndex = 4

    let onAddTreatment: () -> Void
    let onSelectTreatment: (TreatmentSnapshot) -> Void
    let onSelectContextEvent: (AttentionContextEvent) -> Void
    let onShowAttentionEngineDebug: () -> Void

    // MARK: - SwiftUI views

    var body: some View {
        ScrollViewReader { scrollProxy in
            ZStack(alignment: .bottomTrailing) {
                GeometryReader { geometry in
                    if IPadLayoutClass.resolve(
                        isPad: UIDevice.current.userInterfaceIdiom == .pad,
                        width: geometry.size.width,
                        usesAccessibilityText: dynamicTypeSize.isAccessibilitySize
                    ) != .compact {
                        ipadContent
                    } else {
                        phoneContent
                    }
                }
                .background(Color(.systemGroupedBackground).ignoresSafeArea())

                if showScrollToTopButton {
                    Button {
                        withAnimation {
                            if let firstTreatment = viewModel.filteredTreatments.first {
                                scrollProxy.scrollTo(firstTreatment.objectID, anchor: .top)
                            } else {
                                scrollProxy.scrollTo(topScrollAnchorID, anchor: .top)
                            }
                        }
                    } label: {
                        Image(systemName: "arrow.up")
                            .font(.title3.weight(.bold))
                            .foregroundStyle(.yellow)
                            .frame(width: 48, height: 48)
                            .background(Color(.secondarySystemGroupedBackground), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .shadow(color: .black.opacity(0.25), radius: 10, x: 0, y: 4)
                    .padding(.trailing, 20)
                    .padding(.bottom, 20)
                    .transition(.scale.combined(with: .opacity))
                }
            }
            .animation(.easeInOut(duration: 0.2), value: showScrollToTopButton)
            .navigationTitle(Texts_TreatmentsView.treatmentsTitle)
            .navigationBarTitleDisplayMode(.large)
            .colorScheme(.dark)
            .toolbar {
                ToolbarItemGroup(placement: .navigationBarTrailing) {
                    OnlineHelpButton(topic: .treatments)
                    Button(action: onShowAttentionEngineDebug) { Image(systemName: "waveform.path.ecg") }
                        .accessibilityLabel("Attention Engine debug")

                    Button(action: onAddTreatment) {
                        Image(systemName: "plus")
                    }
                    .tint(ConstantsAppColors.toolbarAction)
                }
            }
            .onAppear {
                viewModel.initializeViewIfNeeded()
                reloadContextEvents()
            }
            .onChange(of: scenePhase) { phase in
                if phase == .active {
                    viewModel.initializeViewIfNeeded()
                }
            }
            // Also advance the date if the Treatments tab stays open across midnight.
            .onReceive(
                NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: RunLoop.main)
            ) { _ in
                viewModel.initializeViewIfNeeded()
            }
            .onReceive(
                NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification).receive(on: RunLoop.main)
            ) { _ in
                viewModel.handleUserDefaultsDidChange()
            }
            .onReceive(NotificationCenter.default.publisher(for: .attentionContextDidChange)) { _ in
                reloadContextEvents()
            }
        }
    }

    private var phoneContent: some View {
        VStack(spacing: 8) {
            controlsCard
                .padding(.horizontal, 16)
                .padding(.top, 8)

            treatmentList(horizontalPadding: 16)
        }
    }

    private var ipadContent: some View {
        HStack(alignment: .top, spacing: 18) {
            VStack(spacing: 16) {
                controlsCard

                VStack(alignment: .leading, spacing: 8) {
                    Label(
                        viewModel.selectedDateDayName,
                        systemImage: "calendar"
                    )
                    .font(.headline)

                    Text("\(viewModel.filteredTreatments.count) \(Texts_TreatmentsView.treatmentsTitle.lowercased())")
                        .font(.subheadline)
                        .foregroundStyle(Color(.colorSecondary))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .background(Color(.secondarySystemGroupedBackground))
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                Spacer()
            }
            .frame(width: 310)

            treatmentList(horizontalPadding: 0)
                .frame(maxWidth: 920)
        }
        .frame(maxWidth: .infinity, alignment: .center)
        .padding(.horizontal, 24)
        .padding(.vertical, 12)
    }

    private var controlsCard: some View {
        TreatmentsControlsCard(viewModel: viewModel)
            .id(topScrollAnchorID)
            .onAppear { showScrollToTopButton = false }
    }

    private func treatmentList(horizontalPadding: CGFloat) -> some View {
        List {
            if !viewModel.filteredTreatments.isEmpty {
                ForEach(Array(viewModel.filteredTreatments.enumerated()), id: \.element.objectID) { index, treatment in
                    treatmentRow(for: treatment)
                        .id(treatment.objectID)
                        .onAppear {
                            if index == 0 {
                                showScrollToTopButton = false
                            } else if index >= scrollToTopButtonThresholdIndex {
                                showScrollToTopButton = true
                            }
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            Button(role: .destructive) {
                                viewModel.deleteTreatment(treatment)
                            } label: {
                                Label(Texts_Common.delete, systemImage: "trash")
                            }
                            .tint(.red)
                        }
                }
                .listRowBackground(Color(.secondarySystemGroupedBackground))
            } else if contextEventsForSelectedDate.isEmpty {
                Text(Texts_TreatmentsView.noTreatmentsToShow)
                    .foregroundStyle(Color(.colorSecondary))
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            }

            if !contextEventsForSelectedDate.isEmpty {
                Section("Food & exercise") {
                    ForEach(contextEventsForSelectedDate) { event in
                        Button {
                            onSelectContextEvent(event)
                        } label: {
                            AttentionContextRow(event: event)
                        }
                        .buttonStyle(.plain)
                    }
                    .listRowBackground(Color(.secondarySystemGroupedBackground))
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Color(.systemGroupedBackground))
        .padding(.horizontal, horizontalPadding)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    @ViewBuilder private func treatmentRow(for treatment: TreatmentSnapshot) -> some View {
        if treatment.isEditable {
            Button {
                onSelectTreatment(treatment)
            } label: {
                TreatmentRowView(treatment: treatment)
            }
            .buttonStyle(.plain)
        } else {
            TreatmentRowView(treatment: treatment)
        }
    }

    private var contextEventsForSelectedDate: [AttentionContextEvent] {
        contextEvents
            .filter { event in
                event.undoneAt == nil && Calendar.current.isDate(event.occurredAt, inSameDayAs: viewModel.selectedDate)
            }
            .sorted { $0.occurredAt > $1.occurredAt }
    }

    private func reloadContextEvents() {
        // A malformed local store remains unknown rather than being shown as an empty history.
        contextEvents = AttentionContextStore.shared.events() ?? []
    }
}

/// Persistent top controls for date selection and treatment filters.
private struct TreatmentsControlsCard: View {
    @AppStorage(UserDefaults.Key.smallBolusTreatmentThreshold.rawValue)
    private var smallBolusTreatmentThreshold = ConstantsGlucoseChart.defaultSmallBolusTreatmentThreshold

    @ObservedObject var viewModel: TreatmentsViewModel

    var body: some View {
        VStack(spacing: 0) {
            DatePicker(selection: Binding(get: {
                viewModel.selectedDate
            }, set: { newDate in
                viewModel.selectedDateChanged(newDate)
            }), in: ...latestSelectableDate, displayedComponents: .date) {
                HStack {
                    Text(Texts_BgReadings.date)
                    Spacer()
                    Text(viewModel.selectedDateDayName)
                        .foregroundStyle(Color(.colorSecondary))
                }
            }
            .id(viewModel.datePickerReset)
            .tint(ConstantsAppColors.navigationTint)
            .padding(.horizontal, 16)
            .padding(.vertical, 14)

            Divider()
                .overlay(Color(.separator))
                .padding(.horizontal, 16)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: TreatmentFilterLayout.spacing) {
                    TreatmentFilterChip(
                        systemImage: GlucoseChartTreatmentStyle.bolusSymbol,
                        tintColor: ConstantsGlucoseChart.bolusTreatmentColor,
                        isSelected: viewModel.showBolusTreatments
                    ) {
                        viewModel.toggleBolusFilter()
                    }

                    // With no threshold there are no small boluses to filter.
                    if smallBolusTreatmentThreshold > 0 {
                        TreatmentFilterChip(
                            systemImage: GlucoseChartTreatmentStyle.bolusSymbol,
                            tintColor: ConstantsGlucoseChart.bolusTreatmentColor,
                            isSelected: viewModel.showSmallBolusTreatments,
                            isEnabled: viewModel.showBolusTreatments,
                            symbolScale: .medium,
                            symbolFont: .system(size: TreatmentFilterLayout.symbolSize * GlucoseChartTreatmentStyle.smallBolusScale, weight: .regular)
                        ) {
                            viewModel.toggleSmallBolusFilter()
                        }
                    }

                    TreatmentFilterChip(
                        systemImage: GlucoseChartTreatmentStyle.carbsSymbol,
                        tintColor: ConstantsGlucoseChart.carbsTreatmentColor,
                        isSelected: viewModel.showCarbsTreatments
                    ) {
                        viewModel.toggleCarbsFilter()
                    }

                    TreatmentFilterChip(
                        systemImage: GlucoseChartTreatmentStyle.bgCheckSymbol,
                        tintColor: ConstantsGlucoseChart.bgCheckTreatmentColorInner,
                        isSelected: viewModel.showBgCheckTreatments
                    ) {
                        viewModel.toggleBgCheckFilter()
                    }

                    TreatmentFilterChip(
                        systemImage: GlucoseChartTreatmentStyle.noteSymbol,
                        tintColor: ConstantsGlucoseChart.noteTreatmentColor,
                        isSelected: viewModel.showNoteTreatments
                    ) {
                        viewModel.toggleNoteFilter()
                    }

                    TreatmentFilterChip(
                        systemImage: TreatmentType.BasalInjection.iconSystemName,
                        tintColor: ConstantsGlucoseChart.basalInjectionTreatmentColor,
                        isSelected: viewModel.showBasalInjectionTreatments
                    ) {
                        viewModel.toggleBasalInjectionFilter()
                    }
                    .accessibilityLabel(Texts_TreatmentsView.basalInjection)

                    if viewModel.showBasalFilter {
                        TreatmentFilterChip(
                            systemImage: "chart.bar.fill",
                            tintColor: ConstantsGlucoseChart.basalTreatmentColor,
                            isSelected: viewModel.showBasalTreatments
                        ) {
                            viewModel.toggleBasalFilter()
                        }
                    }
                }
                .padding(.vertical, 4)
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 12)
        }
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
    }

    /// Last selectable timestamp for the date-only picker.
    /// This keeps tomorrow disabled without making today's selected value invalid by a few milliseconds.
    private var latestSelectableDate: Date {
        Calendar.current.date(byAdding: DateComponents(day: 1, second: -1), to: Date().toMidnight()) ?? Date()
    }
}

/// One treatment row using the same symbols and units as the glucose chart.
private struct TreatmentRowView: View {
    let treatment: TreatmentSnapshot

    var body: some View {
        HStack(spacing: 12) {
            // Keep equal gaps around the symbol without hidden padding from a fixed time width.
            HStack(spacing: 8) {
                Text(treatment.timeString)
                    .font(.body)
                    .foregroundStyle(treatment.primaryTextColor)
                    .fixedSize(horizontal: true, vertical: false)

                treatment.treatmentType.iconView(size: treatment.iconSize)
                    .opacity(treatment.date > Date() ? 0.5 : 1)
                    .frame(width: 16)

                treatmentTitleView
                    .lineLimit(treatment.treatmentType == .Note ? 2 : 1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .layoutPriority(1)

            if let valueText = treatment.valueText, let unitText = treatment.unitText {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(valueText)
                        .foregroundStyle(Color(.colorSecondary))

                    Text(unitText)
                        .foregroundStyle(Color(.colorTertiary))
                }
                .fixedSize(horizontal: true, vertical: false)
            }

            if treatment.isEditable {
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color(.colorTertiary))
            }
        }
    }

    private var treatmentTitleView: Text {
        var title = Text(treatment.typeText)
            .foregroundColor(Color(.colorPrimary))

        if let secondaryText = treatment.secondaryText {
            let separator = treatment.treatmentType == .Note ? ": " : " "
            title = title + Text(separator + secondaryText) // swiftlint:disable:this shorthand_operator
                .font(.subheadline)
                .foregroundColor(Color(.colorTertiary))
        }

        return title
    }
}

/// Filter sizing for the horizontally scrolling treatment controls.
private enum TreatmentFilterLayout {
    static let diameter: CGFloat = 36
    static let symbolSize: CGFloat = 16
    static let spacing: CGFloat = 6
    static let tapWidth: CGFloat = 40
}

/// Compact circular button used to enable or disable one treatment category.
private struct TreatmentFilterChip: View {
    let systemImage: String
    let tintColor: Color
    let isSelected: Bool
    let isEnabled: Bool
    let symbolScale: Image.Scale
    let symbolFont: Font?
    let action: () -> Void

    init(
        systemImage: String,
        tintColor: Color,
        isSelected: Bool,
        isEnabled: Bool = true,
        symbolScale: Image.Scale = .medium,
        symbolFont: Font? = nil,
        action: @escaping () -> Void
    ) {
        self.systemImage = systemImage
        self.tintColor = tintColor
        self.isSelected = isSelected
        self.isEnabled = isEnabled
        self.symbolScale = symbolScale
        self.symbolFont = symbolFont
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            ZStack(alignment: .bottomTrailing) {
                Image(systemName: displayAsSelected ? systemImage : systemImage.replacingOccurrences(of: ".fill", with: ""))
                    .font(symbolFont ?? .system(size: TreatmentFilterLayout.symbolSize))
                    .imageScale(symbolScale)
                    .frame(width: TreatmentFilterLayout.diameter, height: TreatmentFilterLayout.diameter)
                    .background(chipBackgroundColor)
                    .foregroundStyle(chipForegroundColor)
                    .clipShape(Circle())
                    .overlay(
                        Circle()
                            .stroke(chipBorderColor.opacity(isEnabled || isSelected ? 1.0 : 0.6), lineWidth: 1)
                    )

                if displayAsSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.black, .green)
                        .offset(x: 2, y: 2)
                }
            }
            // Keep extra tappable space around each circle.
            .frame(width: TreatmentFilterLayout.tapWidth, height: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
    }

    private var displayAsSelected: Bool {
        isEnabled && isSelected
    }

    private var chipBackgroundColor: Color {
        if displayAsSelected {
            return tintColor.opacity(0.22)
        }

        return Color(white: 0.14)
    }

    private var chipForegroundColor: Color {
        if displayAsSelected {
            return tintColor
        }

        return Color(.colorSecondary)
    }

    private var chipBorderColor: Color {
        if displayAsSelected {
            return tintColor
        }

        return Color(.colorSecondary)
    }
}

// MARK: - Local attention context

/// A local context entry shown alongside treatments without implying that it is a carbohydrate
/// count, duration treatment, or insulin recommendation.
private struct AttentionContextRow: View {
    let event: AttentionContextEvent

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: event.kind == .ate ? "fork.knife" : "figure.run")
                .foregroundStyle(.orange)
                .frame(width: 22)

            VStack(alignment: .leading, spacing: 3) {
                Text(event.kind == .ate ? "Food" : "Exercise")
                    .foregroundStyle(Color(.colorPrimary))
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(Color(.colorSecondary))
            }

            Spacer()

            Text(event.occurredAt.formatted(date: .omitted, time: .shortened))
                .foregroundStyle(Color(.colorSecondary))

            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Color(.colorSecondary))
        }
        .padding(.vertical, 4)
    }

    private var detail: String {
        switch event.kind {
        case .ate:
            return "Estimate: \(event.mealSize?.shortTitle ?? "?")"
        case .exercise:
            let type = event.exerciseType?.title ?? "Type not set"
            guard let endedAt = event.endedAt else { return "\(type) · Active" }
            let minutes = max(0, Int(endedAt.timeIntervalSince(event.occurredAt) / 60))
            return "\(type) · \(minutes) min"
        }
    }
}

/// Edits a local food or exercise fact. Insulin remains in the standard treatment editor.
private struct AttentionContextEditorView: View {
    let event: AttentionContextEvent
    let onClose: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var occurredAt: Date
    @State private var mealSize: AttentionContextEvent.MealSize?
    @State private var exerciseType: AttentionContextEvent.ExerciseType?
    @State private var endedAt: Date?

    init(event: AttentionContextEvent, onClose: @escaping () -> Void) {
        self.event = event
        self.onClose = onClose
        _occurredAt = State(initialValue: event.occurredAt)
        _mealSize = State(initialValue: event.mealSize)
        _exerciseType = State(initialValue: event.exerciseType)
        _endedAt = State(initialValue: event.endedAt)
    }

    var body: some View {
        NavigationStack {
            Form {
                switch event.kind {
                case .ate:
                    Section {
                        Picker("Estimate carb amount", selection: $mealSize) {
                            Text("?").tag(nil as AttentionContextEvent.MealSize?)
                            ForEach(AttentionContextEvent.MealSize.allCases) { size in
                                Text(size.shortTitle).tag(Optional(size))
                            }
                        }
                        .pickerStyle(.segmented)

                        DatePicker("When", selection: $occurredAt, displayedComponents: [.date, .hourAndMinute])
                    } header: {
                        Text("Food")
                    } footer: {
                        Text("This is local food context, not a numerical carbohydrate entry.")
                    }

                case .exercise:
                    Section("Exercise") {
                        Picker("Type", selection: $exerciseType) {
                            Text("Not set").tag(nil as AttentionContextEvent.ExerciseType?)
                            ForEach(AttentionContextEvent.ExerciseType.allCases) { type in
                                Text(type.title).tag(Optional(type))
                            }
                        }

                        DatePicker("Started", selection: $occurredAt, displayedComponents: [.date, .hourAndMinute])

                        if let endedAtBinding = Binding($endedAt) {
                            DatePicker("Ended", selection: endedAtBinding, in: occurredAt..., displayedComponents: [.date, .hourAndMinute])
                        } else {
                            Button("End now") {
                                endedAt = Date()
                            }
                            .foregroundStyle(.orange)
                        }
                    }
                }
            }
            .navigationTitle(event.kind == .ate ? "Food" : "Exercise")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button(Texts_Common.Cancel, action: close)
                        .foregroundStyle(ConstantsAppColors.toolbarNeutralAction)
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(Texts_TreatmentsView.saveTreatment, action: save)
                        .tint(ConstantsAppColors.toolbarAction)
                }
            }
        }
        .colorScheme(.dark)
    }

    private func save() {
        var updated = event
        updated.occurredAt = occurredAt
        updated.mealSize = mealSize
        updated.exerciseType = exerciseType
        if let endedAt {
            updated.endedAt = max(endedAt, occurredAt)
        }

        guard AttentionContextService.shared.updateEvent(updated) else { return }
        close()
    }

    private func close() {
        dismiss()
        onClose()
    }
}
