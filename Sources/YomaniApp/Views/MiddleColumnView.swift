import SwiftUI
import YomaniCore

public struct MiddleColumnView: View {
    @Bindable var appState: AppState
    let palette: YomaniPalette

    private var groupedByMonth: [(String, [JournalEntry])] {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMMM yyyy"
        var groups: [(String, [JournalEntry])] = []
        var map: [String: Int] = [:]

        for entry in appState.filteredEntries {
            let key = formatter.string(from: entry.day.toDate()).uppercased()
            if let idx = map[key] {
                groups[idx].1.append(entry)
            } else {
                map[key] = groups.count
                groups.append((key, [entry]))
            }
        }
        return groups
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
                        filterChip("★ Starred", active: appState.searchFilter.starredOnly) {
                            appState.searchFilter.starredOnly.toggle()
                        }
                        filterChip("750w ✓", active: appState.searchFilter.goalMetOnly) {
                            appState.searchFilter.goalMetOnly.toggle()
                        }
                        filterChip("📷 Media", active: appState.searchFilter.hasMediaOnly) {
                            appState.searchFilter.hasMediaOnly.toggle()
                        }
                        filterChip("☀️ Mood 4+", active: appState.searchFilter.minimumMood == 4) {
                            appState.searchFilter.minimumMood = appState.searchFilter.minimumMood == 4 ? nil : 4
                        }
                        if let activeTag = appState.searchFilter.tag {
                            filterChip("#\(activeTag) ×", active: true) {
                                appState.searchFilter.tag = nil
                            }
                        }
                    }
                }
            }
            .padding(10)

            Divider().overlay(palette.border)

            // Subtle On This Day Resurfacing Pill
            if !appState.onThisDayEntries.isEmpty {
                Button {
                    appState.selectedDestination = .onThisDay
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "sparkles")
                            .foregroundStyle(palette.warmGold)
                        Text("On This Day — \(appState.onThisDayEntries.count) \(appState.onThisDayEntries.count == 1 ? "memory" : "memories")")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(palette.primaryText)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(palette.mutedText)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(palette.warmGold.opacity(0.12))
                }
                .buttonStyle(.plain)
                Divider().overlay(palette.border)
            }

            // Timeline List
            if appState.filteredEntries.isEmpty {
                VStack(spacing: 10) {
                    Spacer()
                    Image(systemName: "text.book.closed")
                        .font(.system(size: 28))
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
                    LazyVStack(alignment: .leading, spacing: 6) {
                        ForEach(groupedByMonth, id: \.0) { monthHeader, monthEntries in
                            Text(monthHeader)
                                .font(.system(size: 10.5, weight: .semibold))
                                .tracking(0.8)
                                .foregroundStyle(palette.mutedText)
                                .padding(.horizontal, 12)
                                .padding(.top, 10)
                                .padding(.bottom, 2)

                            ForEach(monthEntries) { entry in
                                timelineCard(for: entry)
                            }
                        }
                    }
                    .padding(.bottom, 16)
                }
            }
        }
        .background(palette.canvasBackground)
    }

    private func filterChip(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(active ? palette.accent.opacity(0.18) : palette.surfaceBackground)
                .foregroundStyle(active ? palette.accent : palette.secondaryText)
                .clipShape(Capsule())
                .overlay(Capsule().stroke(active ? palette.accent.opacity(0.4) : palette.border, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func timelineCard(for entry: JournalEntry) -> some View {
        let isSelected = appState.selectedEntryID == entry.id
        let journal = appState.journals.first(where: { $0.id == entry.journalID })
        let weekdayFormatter: DateFormatter = {
            let f = DateFormatter()
            f.dateFormat = "EEE"
            return f
        }()
        let hitSnippet = appState.searchHits.first(where: { $0.id == entry.id })?.snippet

        return Button {
            appState.selectEntry(entry)
        } label: {
            HStack(alignment: .top, spacing: 10) {
                // Day One–inspired Date Column
                VStack(spacing: 1) {
                    Text(String(format: "%02d", entry.day.day))
                        .font(.system(size: 18, weight: .semibold, design: .serif))
                        .foregroundStyle(isSelected ? palette.accent : palette.primaryText)
                    Text(weekdayFormatter.string(from: entry.day.toDate()).uppercased())
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(palette.mutedText)
                }
                .frame(width: 34)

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
                        .lineLimit(2)

                    HStack(spacing: 6) {
                        if let journal {
                            Circle()
                                .fill(Color(hex: journal.colorHex))
                                .frame(width: 6, height: 6)
                        }
                        Text("\(entry.wordCount)w")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(entry.wordGoalMet ? palette.successGreen : palette.mutedText)
                        if entry.wordGoalMet {
                            Image(systemName: "checkmark.seal.fill")
                                .font(.system(size: 10))
                                .foregroundStyle(palette.successGreen)
                        }
                        if let mood = entry.mood {
                            Text(mood.emoji)
                                .font(.system(size: 10.5))
                        }
                        if let weather = entry.weather {
                            Image(systemName: weather.symbol)
                                .font(.system(size: 10))
                                .foregroundStyle(palette.mutedText)
                        }
                        if !entry.referencedMediaRelativePaths.isEmpty {
                            Image(systemName: "photo")
                                .font(.system(size: 10))
                                .foregroundStyle(palette.mutedText)
                        }
                        Spacer()
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
            .background(isSelected ? palette.surfaceBackground : .clear)
            .clipShape(RoundedRectangle(cornerRadius: 9))
            .overlay(
                RoundedRectangle(cornerRadius: 9)
                    .stroke(isSelected ? palette.accent.opacity(0.35) : .clear, lineWidth: 1)
            )
            .padding(.horizontal, 8)
        }
        .buttonStyle(.plain)
    }
}
