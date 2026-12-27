import SwiftUI
import YomaniCore

public struct MiddleColumnView: View {
    @Bindable var appState: AppState
    let palette: YomaniPalette

    private static let monthHeaderFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MMMM yyyy"
        return f
    }()

    private static let weekdayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "EEE"
        return f
    }()

    private var groupedByMonth: [(String, [JournalEntry])] {
        let filtered = appState.filteredEntries
        var groups: [(String, [JournalEntry])] = []

        let pinned = filtered.filter(\.pinned)
        if !pinned.isEmpty {
            groups.append(("PINNED", pinned))
        }

        var map: [String: Int] = [:]
        for entry in filtered where !entry.pinned {
            let key = Self.monthHeaderFormatter.string(from: entry.day.toDate()).uppercased()
            if let idx = map[key] {
                groups[idx].1.append(entry)
            } else {
                map[key] = groups.count
                groups.append((key, [entry]))
            }
        }
        return groups
    }

    private var activeDateRangeLabel: String? {
        guard appState.searchFilter.startDay != nil || appState.searchFilter.endDay != nil else { return nil }
        if let start = appState.searchFilter.startDay, let end = appState.searchFilter.endDay {
            if start.year == end.year && start.month == end.month {
                return Self.monthHeaderFormatter.string(from: start.toDate())
            }
            return "\(start.isoString) – \(end.isoString)"
        }
        if let start = appState.searchFilter.startDay {
            return "From \(start.isoString)"
        }
        if let end = appState.searchFilter.endDay {
            return "Until \(end.isoString)"
        }
        return nil
    }

    public var body: some View {
        VStack(spacing: 0) {
            // Search + Filter Chips
            VStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 12))
                        .foregroundStyle(palette.mutedText)
                    TextField("Search entries, #tags, places…", text: $appState.searchFilter.query)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13))
                        .onChange(of: appState.searchFilter.query) { _, _ in
                            appState.runSearch()
                        }
                    if !appState.searchFilter.query.isEmpty {
                        Button {
                            appState.searchFilter.query = ""
                            appState.runSearch()
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(palette.mutedText)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(palette.surfaceBackground)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(palette.border, lineWidth: 1))

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        filterChip("Starred", icon: "star.fill", active: appState.searchFilter.starredOnly) {
                            appState.searchFilter.starredOnly.toggle()
                        }
                        filterChip("\(appState.settings.dailyWordGoal)w", icon: "checkmark.circle", active: appState.searchFilter.goalMetOnly) {
                            appState.searchFilter.goalMetOnly.toggle()
                        }
                        filterChip("Media", icon: "photo", active: appState.searchFilter.hasMediaOnly) {
                            appState.searchFilter.hasMediaOnly.toggle()
                        }
                        filterChip("Mood 4+", icon: "sun.max", active: appState.searchFilter.minimumMood == 4) {
                            appState.searchFilter.minimumMood = appState.searchFilter.minimumMood == 4 ? nil : 4
                        }
                        if let activeTag = appState.searchFilter.tag {
                            filterChip("#\(activeTag)", icon: "xmark", active: true) {
                                appState.searchFilter.tag = nil
                            }
                        }
                        if let rangeLabel = activeDateRangeLabel {
                            filterChip(rangeLabel, icon: "xmark", active: true) {
                                appState.searchFilter.startDay = nil
                                appState.searchFilter.endDay = nil
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 14)
            .padding(.bottom, 10)

            Divider().overlay(palette.border.opacity(0.75))

            // Timeline List
            if appState.filteredEntries.isEmpty {
                VStack(spacing: 10) {
                    Spacer()
                    Image(systemName: "text.book.closed")
                        .font(.system(size: 26))
                        .foregroundStyle(palette.mutedText)
                    Text(appState.searchFilter.isActive ? "No entries match your filters" : "No entries yet")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(palette.secondaryText)
                    if appState.searchFilter.isActive {
                        Button("Clear Filters") {
                            appState.searchFilter = SearchFilter()
                            appState.runSearch()
                        }
                        .buttonStyle(.link)
                    }
                    Spacer()
                }
                .padding()
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        ForEach(groupedByMonth, id: \.0) { monthHeader, monthEntries in
                            Text(monthHeader)
                                .font(.system(size: 10, weight: .semibold))
                                .tracking(1.0)
                                .foregroundStyle(palette.mutedText)
                                .padding(.horizontal, 16)
                                .padding(.top, 16)
                                .padding(.bottom, 4)

                            ForEach(monthEntries) { entry in
                                timelineCard(for: entry)
                            }
                        }
                    }
                    .padding(.bottom, 20)
                }
            }
        }
        .background(palette.canvasBackground)
    }

    private func filterChip(_ title: String, icon: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 9.5, weight: .semibold))
                Text(title)
                    .font(.system(size: 11, weight: .medium))
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(active ? palette.accent.opacity(0.16) : palette.surfaceBackground)
            .foregroundStyle(active ? palette.accent : palette.secondaryText)
            .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func timelineCard(for entry: JournalEntry) -> some View {
        let isSelected = appState.selectedEntryID == entry.id
        let journal = appState.journals.first(where: { $0.id == entry.journalID })
        let hitSnippet = appState.searchHits.first(where: { $0.id == entry.id })?.snippet

        return Button {
            appState.selectEntry(entry)
        } label: {
            HStack(alignment: .top, spacing: 11) {
                // Day One–inspired Date Column
                VStack(spacing: 1) {
                    Text(String(format: "%02d", entry.day.day))
                        .font(.system(size: 19, weight: .semibold, design: .serif))
                        .foregroundStyle(isSelected ? palette.accent : palette.primaryText)
                    Text(Self.weekdayFormatter.string(from: entry.day.toDate()).uppercased())
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(palette.mutedText)
                }
                .frame(width: 32)

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 5) {
                        if entry.pinned {
                            Image(systemName: "pin.fill")
                                .font(.system(size: 9.5))
                                .foregroundStyle(palette.accent)
                        }
                        Text(entry.displayTitle)
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(palette.primaryText)
                            .lineLimit(1)
                        Spacer()
                        if entry.starred {
                            Image(systemName: "star.fill")
                                .font(.system(size: 10))
                                .foregroundStyle(palette.warmGold)
                        }
                    }

                    Text(hitSnippet ?? entry.bodyPreview)
                        .font(.system(size: 12))
                        .foregroundStyle(palette.secondaryText)
                        .lineSpacing(2)
                        .lineLimit(2)

                    HStack(spacing: 7) {
                        if let journal {
                            Circle()
                                .fill(Color(hex: journal.colorHex))
                                .frame(width: 6, height: 6)
                        }
                        Text("\(entry.wordCount)w")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(entry.wordGoalMet ? palette.successGreen : palette.mutedText)
                        if let mood = entry.mood {
                            Text(mood.emoji)
                                .font(.system(size: 10.5))
                        }
                        if !entry.referencedMediaRelativePaths.isEmpty {
                            Image(systemName: "photo")
                                .font(.system(size: 10))
                                .foregroundStyle(palette.mutedText)
                        }
                        Spacer()
                    }
                    .padding(.top, 1)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 11)
            .background(isSelected ? palette.surfaceBackground : .clear)
            .clipShape(RoundedRectangle(cornerRadius: 9))
            .contentShape(Rectangle())
            .padding(.horizontal, 8)
        }
        .buttonStyle(.plain)
    }
}
