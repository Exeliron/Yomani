import SwiftUI
import YomaniCore

public struct HabitManagerSheet: View {
    @Bindable var appState: AppState
    let palette: YomaniPalette

    @State private var draftHabits: [HabitDefinition] = []
    @State private var newTitle: String = ""
    @State private var newSchedule: HabitScheduleKind = .daily
    @State private var newCustomWeekdays: Set<Int> = [1, 2, 3, 4, 5]
    @State private var newReminderEnabled: Bool = false
    @State private var newReminderDate: Date = Calendar.current.date(bySettingHour: 20, minute: 0, second: 0, of: Date()) ?? Date()
    @State private var newIcon: String = "checkmark.circle.fill"
    @State private var newColor: String = "#4B8B6F"

    private let icons = ["checkmark.circle.fill", "sparkles", "figure.run", "book.fill", "drop.fill", "moon.fill", "heart.fill", "brain.head.profile"]
    private let colors = ["#4B8B6F", "#C66B3D", "#3D6B99", "#6D7BB0", "#C58C2D", "#8E5B88"]
    private let weekdayOptions: [(Int, String)] = [(1, "Sun"), (2, "Mon"), (3, "Tue"), (4, "Wed"), (5, "Thu"), (6, "Fri"), (7, "Sat")]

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

                        if newSchedule == .customDays {
                            HStack(spacing: 6) {
                                ForEach(weekdayOptions, id: \.0) { dayNum, label in
                                    let selected = newCustomWeekdays.contains(dayNum)
                                    Button {
                                        if selected && newCustomWeekdays.count > 1 {
                                            newCustomWeekdays.remove(dayNum)
                                        } else {
                                            newCustomWeekdays.insert(dayNum)
                                        }
                                    } label: {
                                        Text(label)
                                            .font(.system(size: 11, weight: selected ? .semibold : .regular))
                                            .padding(.horizontal, 9)
                                            .padding(.vertical, 4)
                                            .background(selected ? palette.accent : palette.canvasBackground)
                                            .foregroundStyle(selected ? .white : palette.secondaryText)
                                            .clipShape(Capsule())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }

                        // Icon Picker Row
                        HStack(spacing: 8) {
                            Text("Icon:")
                                .font(.caption)
                                .foregroundStyle(palette.mutedText)
                            ForEach(icons, id: \.self) { icon in
                                Button {
                                    newIcon = icon
                                } label: {
                                    Image(systemName: icon)
                                        .font(.system(size: 13))
                                        .foregroundStyle(newIcon == icon ? Color(hex: newColor) : palette.mutedText)
                                        .frame(width: 26, height: 26)
                                        .background(newIcon == icon ? Color(hex: newColor).opacity(0.16) : palette.canvasBackground)
                                        .clipShape(RoundedRectangle(cornerRadius: 6))
                                }
                                .buttonStyle(.plain)
                            }
                            Spacer()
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

                    let archivedCount = draftHabits.filter(\.isArchived).count
                    if archivedCount > 0 {
                        DisclosureGroup("Archived Habits (\(archivedCount))") {
                            VStack(spacing: 6) {
                                ForEach($draftHabits) { $habit in
                                    if habit.isArchived {
                                        HStack(spacing: 10) {
                                            Image(systemName: habit.iconName)
                                                .foregroundStyle(palette.mutedText)
                                                .frame(width: 20)
                                            Text(habit.title)
                                                .font(.system(size: 13))
                                                .foregroundStyle(palette.secondaryText)
                                            Spacer()
                                            Button("Restore") {
                                                habit.isArchived = false
                                            }
                                            .buttonStyle(.bordered)
                                            .controlSize(.small)
                                        }
                                        .padding(8)
                                        .background(palette.surfaceBackground)
                                        .clipShape(RoundedRectangle(cornerRadius: 7))
                                    }
                                }
                            }
                            .padding(.top, 6)
                        }
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(palette.mutedText)
                    }
                }
                .padding(18)
            }
        }
        .frame(width: 600, height: 560)
        .background(palette.canvasBackground)
        .onAppear {
            draftHabits = appState.habits
        }
    }

    private func addNewHabit() {
        let cleanedTitle = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanedTitle.isEmpty else { return }

        let existingIDs = Set(draftHabits.map { $0.id.lowercased() })
        let baseID = HabitDefinition.slugify(cleanedTitle)
        var uniqueID = baseID
        var suffix = 2
        while existingIDs.contains(uniqueID.lowercased()) {
            uniqueID = "\(baseID)_\(suffix)"
            suffix += 1
        }

        let comps = Calendar.current.dateComponents([.hour, .minute], from: newReminderDate)
        let habit = HabitDefinition(
            id: uniqueID,
            title: cleanedTitle,
            iconName: newIcon,
            colorHex: newColor,
            scheduleKind: newSchedule,
            customWeekdays: newSchedule == .customDays ? newCustomWeekdays.sorted() : [1, 2, 3, 4, 5, 6, 7],
            reminderHour: newReminderEnabled ? comps.hour : nil,
            reminderMinute: newReminderEnabled ? comps.minute : nil,
            sortOrder: draftHabits.count
        )
        draftHabits.append(habit)
        newTitle = ""
    }
}
