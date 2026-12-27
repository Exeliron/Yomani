import SwiftUI
import YomaniCore

public struct CalendarGridView: View {
    @Bindable var appState: AppState
    let palette: YomaniPalette

    @State private var displayedMonth: Date = Date()
    private let weekdays = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]

    private var calendar: Calendar {
        var c = Calendar.current
        c.firstWeekday = 1 // Sunday–Saturday week
        return c
    }

    private var monthTitle: String {
        let f = DateFormatter()
        f.dateFormat = "MMMM yyyy"
        return f.string(from: displayedMonth)
    }

    private var gridDays: [LocalDay?] {
        let comps = calendar.dateComponents([.year, .month], from: displayedMonth)
        guard let firstOfMonth = calendar.date(from: comps),
              let range = calendar.range(of: .day, in: .month, for: firstOfMonth) else {
            return []
        }
        let firstWeekday = calendar.component(.weekday, from: firstOfMonth) // 1 = Sun
        let leadingBlanks = max(0, firstWeekday - 1)
        var cells: [LocalDay?] = Array(repeating: nil, count: leadingBlanks)
        let year = comps.year ?? 2026
        let month = comps.month ?? 1
        for day in range {
            cells.append(LocalDay(year: year, month: month, day: day))
        }
        return cells
    }

    public var body: some View {
        VStack(spacing: 20) {
            HStack {
                Text(monthTitle)
                    .font(.system(size: 28, weight: .semibold, design: .serif))
                    .foregroundStyle(palette.primaryText)
                Spacer()
                HStack(spacing: 8) {
                    Button {
                        shiftMonth(-1)
                    } label: {
                        Image(systemName: "chevron.left")
                    }
                    .buttonStyle(.bordered)
                    Button("Today") {
                        displayedMonth = appState.logicalToday.toDate()
                    }
                    .buttonStyle(.bordered)
                    Button {
                        shiftMonth(1)
                    } label: {
                        Image(systemName: "chevron.right")
                    }
                    .buttonStyle(.bordered)
                }
            }

            // Weekday headers
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 7), spacing: 10) {
                ForEach(weekdays, id: \.self) { label in
                    Text(label.uppercased())
                        .font(.system(size: 10, weight: .semibold))
                        .tracking(0.8)
                        .foregroundStyle(palette.mutedText)
                }
            }

            // Day grid
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 7), spacing: 10) {
                ForEach(Array(gridDays.enumerated()), id: \.offset) { _, maybeDay in
                    if let day = maybeDay {
                        dayCell(for: day)
                    } else {
                        Color.clear.frame(height: 88)
                    }
                }
            }

            Spacer()
        }
        .padding(32)
        .frame(maxWidth: 980)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(palette.canvasBackground)
    }

    private func dayCell(for day: LocalDay) -> some View {
        let dayEntries = appState.entries.filter { entry in
            entry.day == day && (appState.selectedJournalFilterID == nil || entry.journalID == appState.selectedJournalFilterID)
        }
        let primaryEntry = dayEntries.first(where: { $0.journalID == appState.primaryJournal.id }) ?? dayEntries.first
        let isPrimaryEntry = primaryEntry?.journalID == appState.primaryJournal.id
        let words = primaryEntry?.wordCount ?? 0
        let entryGoal = primaryEntry?.wordGoal ?? appState.settings.dailyWordGoal
        let progress = WordCountEngine.progress(wordCount: words, goal: entryGoal)
        let isToday = day == appState.logicalToday

        return Button {
            let targetJournal = appState.journals.first(where: { $0.id == appState.selectedJournalFilterID }) ?? appState.primaryJournal
            appState.openOrCreateEntry(on: day, in: targetJournal)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("\(day.day)")
                        .font(.system(size: 13.5, weight: isToday ? .bold : .medium))
                        .foregroundStyle(isToday ? palette.accent : (words > 0 ? palette.primaryText : palette.mutedText))
                    Spacer()
                    if let mood = primaryEntry?.mood {
                        Text(mood.emoji).font(.system(size: 11))
                    }
                }

                Spacer()

                if words > 0 {
                    HStack(spacing: 5) {
                        if isPrimaryEntry {
                            ZStack {
                                Circle().stroke(palette.border, lineWidth: 2.5)
                                Circle()
                                    .trim(from: 0, to: progress.fraction)
                                    .stroke(Color(hex: progress.steppingStone.accentHex), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                                    .rotationEffect(.degrees(-90))
                            }
                            .frame(width: 14, height: 14)
                        } else {
                            Circle()
                                .fill(palette.accent.opacity(0.75))
                                .frame(width: 7, height: 7)
                        }

                        Text("\(words)w")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle((isPrimaryEntry && progress.isComplete) ? palette.successGreen : palette.secondaryText)
                    }
                }
            }
            .padding(10)
            .frame(height: 88)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(words > 0 ? palette.surfaceBackground : palette.canvasBackground)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(isToday ? palette.accent : palette.border.opacity(words > 0 ? 0.9 : 0.45), lineWidth: isToday ? 1.5 : 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func shiftMonth(_ delta: Int) {
        if let shifted = calendar.date(byAdding: .month, value: delta, to: displayedMonth) {
            displayedMonth = shifted
        }
    }
}
