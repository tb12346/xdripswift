//
//  AttentionPrototypeView.swift
//  xdrip
//
//  Throwaway, fake-data-only interaction prototype.
//  It is deliberately not connected to treatments, alerts, glucose, persistence,
//  notifications, or any production safety behaviour.
//

#if DEBUG
import SwiftUI

/// A Canvas-only prototype for evaluating the agreed attention-management flows.
/// Nothing in this file writes a treatment or schedules an alert.
struct AttentionPrototypeView: View {
    private enum Sheet: Identifiable {
        case ate, exercise, insulin, notification, liveActivity
        var id: String { String(describing: self) }
    }

    @State private var sheet: Sheet?
    @State private var confirmation: String?
    @State private var showingLockScreen = false
    private let openExistingInsulinEntry: () -> Void

    init(openExistingInsulinEntry: @escaping () -> Void = {}) {
        self.openExistingInsulinEntry = openExistingInsulinEntry
    }

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Home")
                            .font(.largeTitle.bold())
                        Text("Prototype · fake data only")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }

                    VStack(spacing: 12) {
                        actionButton("Ate", icon: "fork.knife") { sheet = .ate }
                        actionButton("Exercise", icon: "figure.run") { sheet = .exercise }
                        actionButton("Insulin", icon: "syringe") { sheet = .insulin }
                    }

                    Button {
                        sheet = .notification
                    } label: {
                        HStack {
                            Image(systemName: "bell.badge")
                            Text("Notification preview")
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.bold))
                        }
                        .font(.headline)
                        .padding()
                        .foregroundStyle(.primary)
                        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 16))
                    }

                    Button {
                        sheet = .liveActivity
                    } label: {
                        HStack {
                            Image(systemName: "waveform.path.ecg")
                            Text("Live Activity preview")
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.bold))
                        }
                        .font(.headline)
                        .padding()
                        .foregroundStyle(.primary)
                        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 16))
                    }

                    Button {
                        showingLockScreen = true
                    } label: {
                        HStack {
                            Image(systemName: "lock.fill")
                            Text("Quick controls preview")
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.bold))
                        }
                        .font(.headline)
                        .padding()
                        .foregroundStyle(.primary)
                        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 16))
                    }

                    if let confirmation {
                        Label(confirmation, systemImage: "checkmark.circle.fill")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.green)
                            .transition(.opacity)
                    }
                }
                .padding()
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationBarTitleDisplayMode(.inline)
        }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .ate:
                AtePrototype(
                    onComplete: { confirmation = $0 },
                    onInsulin: { self.sheet = .insulin }
                )
            case .exercise:
                ExercisePrototype { confirmation = $0 }
            case .insulin:
                InsulinPrototype(
                    onComplete: { confirmation = $0 },
                    onOpenExistingEntry: openExistingInsulinEntry
                )
            case .notification:
                AttentionNotificationPrototype { confirmation = $0 }
            case .liveActivity:
                AttentionLiveActivityPrototype { confirmation = $0 }
            }
        }
        .fullScreenCover(isPresented: $showingLockScreen) {
            LockScreenPrototype { showingLockScreen = false }
        }
    }

    private func actionButton(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .font(.title3)
                    .frame(width: 24)
                Text(title)
                    .font(.title3.weight(.semibold))
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
            }
            .padding(18)
            .foregroundStyle(.white)
            .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 18))
        }
    }
}

private struct LockScreenPrototype: View {
    let onClose: () -> Void
    @State private var message: String?

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(red: 0.08, green: 0.12, blue: 0.20), Color(red: 0.02, green: 0.03, blue: 0.06)],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            VStack(spacing: 18) {
                HStack {
                    Button("Close", action: onClose)
                        .buttonStyle(.bordered)
                    Spacer()
                    Image(systemName: "lock.fill")
                        .foregroundStyle(.white.opacity(0.8))
                }
                .padding(.horizontal)

                Spacer()

                Text("20:46")
                    .font(.system(size: 74, weight: .thin, design: .rounded))
                    .foregroundStyle(.white)

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("13.4")
                            .font(.title.bold())
                        Image(systemName: "arrow.up.right")
                            .font(.title2.bold())
                            .foregroundStyle(.orange)
                        Spacer()
                        Text("Rising")
                            .foregroundStyle(.secondary)
                    }
                    Text("Attention needed")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding()
                .frame(maxWidth: 310)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18))

                Spacer()

                if let message {
                    Text(message)
                        .font(.footnote.weight(.medium))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.white)
                        .padding(.horizontal)
                }

                HStack(spacing: 76) {
                    lockControl(icon: "fork.knife", action: "Ate")
                    lockControl(icon: "syringe", action: "Insulin")
                }

                Text("Lock Screen: Ate and Insulin. Exercise remains available in Control Center and the app. Unlock to record.")
                    .font(.caption2)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.white.opacity(0.65))
                    .padding(.horizontal)
                    .padding(.bottom, 18)
            }
        }
    }

    private func lockControl(icon: String, action: String) -> some View {
        Button {
            message = "Unlock to \(action.lowercased())."
        } label: {
            Image(systemName: icon)
                .font(.title2)
                .frame(width: 56, height: 56)
                .foregroundStyle(.white)
                .background(.white.opacity(0.18), in: Circle())
        }
        .accessibilityLabel(action)
    }
}

private struct AtePrototype: View {
    @Environment(\.dismiss) private var dismiss
    let onComplete: (String) -> Void
    let onInsulin: () -> Void
    @State private var showingDetails = false
    @State private var mealSize = ""
    @State private var note = ""
    @State private var time = "Now"

    var body: some View {
        NavigationView {
            Group {
                if showingDetails {
                    Form {
                        Section("Size (optional)") {
                            Picker("Size", selection: $mealSize) {
                                Text("Not set").tag("")
                                Text("Small").tag("Small")
                                Text("Medium").tag("Medium")
                                Text("Large").tag("Large")
                            }
                            .pickerStyle(.segmented)
                        }

                        Section("When") {
                            Picker("Time", selection: $time) {
                                Text("Now").tag("Now")
                                Text("15m").tag("15m")
                                Text("30m").tag("30m")
                                Text("45m").tag("45m")
                                Text("1h").tag("1h")
                            }
                            .pickerStyle(.segmented)
                        }

                        Section("Note (optional)") {
                            TextField("What did you eat?", text: $note, axis: .vertical)
                                .lineLimit(3...6)
                        }
                    }
                } else {
                    VStack(spacing: 20) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 52))
                            .foregroundStyle(.green)
                        Text("Recorded")
                            .font(.largeTitle.bold())
                        Button("Insulin") { onInsulin() }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.large)
                        Button("Add details") { showingDetails = true }
                            .buttonStyle(.bordered)
                        Spacer()
                    }
                    .padding()
                }
            }
            .navigationTitle(showingDetails ? "Add details" : "Ate")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if showingDetails {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Back") { showingDetails = false }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") {
                            dismiss()
                            onComplete("Ate details recorded in prototype")
                        }
                    }
                } else {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Undo", role: .destructive) {
                            dismiss()
                            onComplete("Ate undone in prototype")
                        }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                    }
                }
            }
        }
    }
}

private struct ExercisePrototype: View {
    @Environment(\.dismiss) private var dismiss
    let onComplete: (String) -> Void
    @State private var isActive = false
    @State private var timing = "Now"
    @State private var kind = ""
    @State private var startedAt = Date()
    @State private var endedAt = Date()

    var body: some View {
        NavigationView {
            Form {
                Section {
                    Picker("When", selection: $timing) {
                        Text("Now").tag("Now")
                        Text("Earlier").tag("Earlier")
                    }
                    .pickerStyle(.segmented)

                    if timing == "Earlier" {
                        DatePicker("Started", selection: $startedAt, in: ...Date(), displayedComponents: [.date, .hourAndMinute])
                        DatePicker("Ended", selection: $endedAt, in: startedAt...Date(), displayedComponents: [.date, .hourAndMinute])
                    }
                }

                Section("Type (optional)") {
                    Picker("Type", selection: $kind) {
                        Text("None").tag("")
                        Text("Cardio").tag("Cardio")
                        Text("Strength").tag("Strength")
                        Text("Mixed").tag("Mixed")
                    }
                    .pickerStyle(.segmented)
                }

                Section {
                    if isActive {
                        HStack {
                            Text("Duration")
                            Spacer()
                            Text(startedAt, style: .timer)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        Button("Stop", role: .destructive) {
                            isActive = false
                            onComplete("Exercise stopped in prototype")
                        }
                    } else {
                        Button(timing == "Now" ? "Start" : "Done") {
                            if timing == "Now" {
                                startedAt = Date()
                                isActive = true
                            } else {
                                dismiss()
                                onComplete("Earlier exercise recorded")
                            }
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
            }
            .navigationTitle(isActive ? "Exercise active" : "Exercise")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        }
    }
}

private struct InsulinPrototype: View {
    @Environment(\.dismiss) private var dismiss
    let onComplete: (String) -> Void
    let onOpenExistingEntry: () -> Void
    @State private var amount = "0"
    @State private var logged = false
    @State private var loggedAt = Date()
    @State private var showingTime = false

    var body: some View {
        NavigationView {
            Group {
                if logged {
                    VStack(spacing: 20) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 52))
                            .foregroundStyle(.green)
                        Text("Logged \(amount) U")
                            .font(.largeTitle.bold())
                        Text(loggedAt.formatted(date: .omitted, time: .shortened))
                            .foregroundStyle(.secondary)
                        HStack {
                            Button("Undo", role: .destructive) {
                                logged = false
                                amount = "0"
                            }
                            .buttonStyle(.bordered)
                            Button("Edit") { logged = false }
                                .buttonStyle(.bordered)
                        }
                        Spacer()
                    }
                    .padding()
                } else {
                    VStack(alignment: .leading, spacing: 20) {
                        Button("Use xDrip treatment entry") {
                            dismiss()
                            onOpenExistingEntry()
                        }
                        .frame(maxWidth: .infinity)
                        .buttonStyle(.bordered)

                        Text("Amount")
                            .font(.headline)
                        Text("\(amount) U")
                            .font(.system(size: 48, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .frame(maxWidth: .infinity)
                            .padding()
                            .foregroundStyle(.primary)
                            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))

                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                            ForEach(["1", "2", "3", "4", "5", "6", "7", "8", "9", ".", "0"], id: \.self) { key in
                                Button(key) { add(key) }
                                    .font(.title3.weight(.semibold))
                                    .frame(maxWidth: .infinity, minHeight: 48)
                                    .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
                            }
                            Button {
                                deleteLast()
                            } label: {
                                Image(systemName: "delete.left")
                                    .frame(maxWidth: .infinity, minHeight: 48)
                            }
                            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
                        }

                        Button("Time") { showingTime.toggle() }
                            .buttonStyle(.bordered)

                        if showingTime {
                            DatePicker("Time", selection: $loggedAt, in: ...Date(), displayedComponents: [.date, .hourAndMinute])
                        }

                        Button("Log") {
                            logged = true
                            onComplete("Insulin log mock · no treatment written")
                        }
                        .frame(maxWidth: .infinity)
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .disabled((Double(amount) ?? 0) <= 0)
                        Spacer()
                    }
                    .padding()
                }
            }
            .padding()
            .navigationTitle("Insulin")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        }
    }

    private func add(_ key: String) {
        if key == "." && amount.contains(".") { return }
        if amount == "0" && key != "." {
            amount = key
        } else {
            amount += key
        }
    }

    private func deleteLast() {
        guard amount.count > 1 else {
            amount = "0"
            return
        }
        amount.removeLast()
    }
}

private struct AttentionNotificationPrototype: View {
    @Environment(\.dismiss) private var dismiss
    let onComplete: (String) -> Void
    @State private var showingMore = false

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 18) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Image(systemName: "drop.fill").foregroundStyle(.orange)
                            Text("ATTENTION").font(.caption.weight(.bold)).foregroundStyle(.secondary)
                            Spacer()
                            Text("now").font(.caption).foregroundStyle(.secondary)
                        }
                        Text("13.4 and rising")
                            .font(.title.bold())
                        MiniGlucoseChart()
                            .frame(height: 92)
                        Text("The rise is still continuing.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .padding()
                    .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))

                    VStack(spacing: 10) {
                        action("Open")
                        action("Remind 10m")
                        Button("More…") { showingMore = true }
                            .frame(maxWidth: .infinity)
                            .buttonStyle(.bordered)
                    }
                }
                .padding()
            }
            .navigationTitle("Notification mock")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
            .confirmationDialog("More actions", isPresented: $showingMore, titleVisibility: .visible) {
                Button("No insulin") { finish("No insulin") }
                Button("Remind 30m") { finish("Remind 30m") }
                Button("Cancel", role: .cancel) {}
            }
        }
    }

    private func action(_ title: String) -> some View {
        Button(title) {
            finish(title)
        }
        .frame(maxWidth: .infinity)
        .buttonStyle(.borderedProminent)
    }

    private func finish(_ title: String) {
        dismiss()
        onComplete("\(title) selected in notification mock")
    }
}

private struct AttentionLiveActivityPrototype: View {
    @Environment(\.dismiss) private var dismiss
    let onComplete: (String) -> Void
    @State private var showingMore = false

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("Expanded Lock Screen view")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)

                    VStack(alignment: .leading, spacing: 12) {
                        HStack(alignment: .firstTextBaseline) {
                            Text("13.4")
                                .font(.system(size: 42, weight: .bold, design: .rounded))
                            Image(systemName: "arrow.up.right")
                                .font(.title2.bold())
                                .foregroundStyle(.orange)
                            Spacer()
                            Text("now")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        MiniGlucoseChart()
                            .frame(height: 82)
                        Text("The rise is still continuing.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)

                        Divider()

                        HStack(spacing: 10) {
                            action("Open")
                            action("Remind 10m")
                        }
                        Button("More…") { showingMore = true }
                            .frame(maxWidth: .infinity)
                            .buttonStyle(.bordered)
                    }
                    .padding()
                    .foregroundStyle(.white)
                    .background(Color.black, in: RoundedRectangle(cornerRadius: 20))

                    Text("Prototype only: the real Live Activity would use the existing xDrip surface and require authentication for sensitive actions from the Lock Screen.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .padding()
            }
            .navigationTitle("Live Activity mock")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
            .confirmationDialog("More actions", isPresented: $showingMore, titleVisibility: .visible) {
                Button("No insulin") { finish("No insulin") }
                Button("Remind 30m") { finish("Remind 30m") }
                Button("Cancel", role: .cancel) {}
            }
        }
    }

    private func action(_ title: String) -> some View {
        Button(title) { finish(title) }
            .frame(maxWidth: .infinity)
            .buttonStyle(.borderedProminent)
    }

    private func finish(_ title: String) {
        dismiss()
        onComplete("\(title) selected in Live Activity mock")
    }
}

private struct MiniGlucoseChart: View {
    private let points: [CGFloat] = [0.20, 0.25, 0.22, 0.32, 0.36, 0.48, 0.56, 0.70, 0.76, 0.88]

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                Path { path in
                    let y = proxy.size.height * 0.45
                    path.move(to: CGPoint(x: 0, y: y))
                    path.addLine(to: CGPoint(x: proxy.size.width, y: y))
                }
                .stroke(.orange.opacity(0.25), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))

                Path { path in
                    for (index, point) in points.enumerated() {
                        let x = proxy.size.width * CGFloat(index) / CGFloat(points.count - 1)
                        let y = proxy.size.height * (1 - point)
                        index == 0 ? path.move(to: CGPoint(x: x, y: y)) : path.addLine(to: CGPoint(x: x, y: y))
                    }
                }
                .stroke(.orange, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
            }
        }
    }
}

struct AttentionPrototypeView_Previews: PreviewProvider {
    static var previews: some View {
        AttentionPrototypeView()
            .previewDevice("iPhone 16 Pro")
    }
}
#endif
