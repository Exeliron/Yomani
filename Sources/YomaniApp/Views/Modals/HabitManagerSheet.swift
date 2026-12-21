import SwiftUI
import YomaniCore

public struct HabitManagerSheet: View {
    @Bindable var appState: AppState
    let palette: YomaniPalette

    @State private var draftHabits: [HabitDefinition] = []
    @State private var newTitle: String = ""
    @State private var newSchedule: HabitScheduleKind = .daily
    @State private var newReminderEnabled: Bool = false
    @State private var newReminderDate: Date = Calendar.current.date(bySettingHour: 20, minute: 0, second: 0, of: Date()) ?? Date()
    @State private var newIcon: String = "checkmark.circle.fill"
    @State private var newColor: String = "#4B8B6F"

    private let icons = ["checkmark.circle.fill", "sparkles", "figure.run", "book.fill", "drop.fill", "moon.fill", "heart.fill", "brain.head.profile"]
    private let colors = ["#4B8B6F", "#C66B3D", "#3D6B99", "#6D7BB0", "#C58C2D", "#8E5B88"]

    public var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Habit Tracker & Reminders")
                        .font(.system(size: 20, weight: .semibold, design: .serif))
                        .foregroundStyle(palette.primaryText)
                    Text("Habits are stored cleanly inside your Primary Journal's daily YAML frontmatter.")
                        .font(.caption)
                        .foregroundStyle(palette.secondaryText)
                }
                Spacer()
                Button("Done") {
                    appState.saveHabitsList(draftHabits)
                    appState.isHabitManagerPresented = false
                }
                .buttonStyle(.borderedProminent)
                .tint(palette.accent)
            }
            .padding(18)

            Divider().overlay(palette.border)

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    // Add New Habit Form
                    VStack(alignment: .leading, spacing: 10) {
                        Text("ADD NEW HABIT")
                            .font(.system(size: 10.5, weight: .semibold))
                            .tracking(0.7)
                            .foregroundStyle(palette.mutedText)

                        HStack(spacing: 8) {
                            TextField("Habit name (e.g., Walk 30 min, Journal before bed)", text: $newTitle)
                                .textFieldStyle(.roundedBorder)
                            Picker("", selection: $newSchedule) {
                                ForEach(HabitScheduleKind.allCases, id: \.self) { kind in
                                    Text(kind.displayName).tag(kind)
                                }
                            }
                            .frame(width: 170)
                        }

                        HStack(spacing: 12) {
                            Toggle("macOS Reminder", isOn: $newReminderEnabled)
                                .toggleStyle(.checkbox)
                            if newReminderEnabled {
                                DatePicker("", selection: $newReminderDate, displayedComponents: .hourAndMinute)
                                    .labelsHidden()
                                    .frame(width: 90)
                            }
                            Spacer()
                            ForEach(colors, id: \.self) { hex in
                                Circle()
                                    .fill(Color(hex: hex))
                                    .frame(width: 16, height: 16)
                                    .overlay(Circle().stroke(.white, lineWidth: newColor == hex ? 2 : 0))
                                    .onTapGesture { newColor = hex }
                            }
                            Button("Add Habit") {
                                addNewHabit()
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(newTitle.trimmingCharacters(in: .whitespaces).isEmpty)
                        }
                    }
                    .padding(14)
                    .background(palette.surfaceBackground)
                    .clipShape(RoundedRectangle(cornerRadius: 10))

                    // Existing Habits List
                    Text("ACTIVE HABITS")
                        .font(.system(size: 10.5, weight: .semibold))
                        .tracking(0.7)
                        .foregroundStyle(palette.mutedText)

                    ForEach($draftHabits) { $habit in
                        if !habit.isArchived {
                            HStack(spacing: 12) {
                                Image(systemName: habit.iconName)
                                    .foregroundStyle(Color(hex: habit.colorHex))
                                    .frame(width: 22)
                                TextField("Title", text: $habit.title)
                                    .textFieldStyle(.plain)
                                    .font(.system(size: 13.5, weight: .medium))
                                Spacer()
                                Text(habit.scheduleKind.displayName)
                                    .font(.caption)
                                    .foregroundStyle(palette.mutedText)
                                if let time = habit.formattedReminderTime {
                                    Label(time, systemImage: "bell.fill")
                                        .font(.caption)
                                        .foregroundStyle(palette.accent)
                                }
                                Button {
                                    habit.isArchived = true
                                } label: {
                                    Image(systemName: "archivebox")
                                        .foregroundStyle(palette.mutedText)
                                }
                                .buttonStyle(.plain)
                                .help("Archive habit (preserves historical streak data)")
                            }
                            .padding(10)
                            .background(palette.surfaceBackground)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                        }
                    }
                }
                .padding(18)
            }
        }
        .frame(width: 580, height: 520)
        .background(palette.canvasBackground)
        .onAppear {
            draftHabits = appState.habits
        }
    }

    private func addNewHabit() {
        let comps = Calendar.current.dateComponents([.hour, .minute], from: newReminderDate)
        let habit = HabitDefinition(
            title: newTitle.trimmingCharacters(in: .whitespacesAndNewlines),
            iconName: newIcon,
            colorHex: newColor,
            scheduleKind: newSchedule,
            reminderHour: newReminderEnabled ? comps.hour : nil,
            reminderMinute: newReminderEnabled ? comps.minute : nil,
            sortOrder: draftHabits.count
        )
        draftHabits.append(habit)
        newTitle = ""
    }
}
