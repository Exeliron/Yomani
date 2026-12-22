import SwiftUI
import YomaniCore

public struct SidebarView: View {
    @Bindable var appState: AppState
    let palette: YomaniPalette

    @State private var newJournalName: String = ""
    @State private var newJournalColor: String = "#5B8A72"
    @State private var newJournalIcon: String = "book.closed.fill"

    private let colorChoices = ["#C66B3D", "#3D6B99", "#4B8B6F", "#8E5B88", "#C58C2D", "#5A6577"]
    private let iconChoices = ["book.closed.fill", "sun.horizon.fill", "briefcase.fill", "map.fill", "heart.fill", "leaf.fill"]

    public var body: some View {
        VStack(spacing: 0) {
            // Single Primary Action: Open Today's Entry
            Button {
                appState.openOrCreateTodayEntry()
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "square.and.pencil")
                        .font(.system(size: 13, weight: .medium))
                    Text("Write Today")
                        .font(.system(size: 13, weight: .semibold))
                    Spacer()
                    Text("⌘N")
                        .font(.system(size: 11, weight: .medium))
                        .opacity(0.7)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .frame(maxWidth: .infinity)
                .background(palette.accent)
                .foregroundStyle(.white)
                .clipShape(RoundedRectangle(cornerRadius: 9))
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 12)
            .padding(.top, 14)
            .padding(.bottom, 16)

            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    // VIEWS
                    VStack(alignment: .leading, spacing: 2) {
                        sectionHeader("VIEWS")
                        ForEach(NavigationDestination.allCases) { dest in
                            sidebarNavRow(dest)
                        }
                    }

                    // JOURNALS
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            sectionHeader("JOURNALS")
                            Spacer()
                            Button {
                                appState.isNewJournalPresented = true
                            } label: {
                                Image(systemName: "plus")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(palette.mutedText)
                                    .padding(4)
                            }
                            .buttonStyle(.plain)
                            .popover(isPresented: $appState.isNewJournalPresented) {
                                newJournalPopover
                            }
                        }

                        journalRow(id: nil, name: "All Journals", icon: "tray.full.fill", colorHex: "#8E837A", isPrimary: false, count: appState.entries.count)

                        ForEach(appState.journals) { journal in
                            let count = appState.entries.filter { $0.journalID == journal.id }.count
                            journalRow(
                                id: journal.id,
                                name: journal.name,
                                icon: journal.iconName,
                                colorHex: journal.colorHex,
                                isPrimary: journal.isPrimary,
                                count: count
                            )
                        }
                    }

                    // TAGS
                    if !appState.allTagCounts.isEmpty {
                        VStack(alignment: .leading, spacing: 2) {
                            sectionHeader("TAGS")
                            ForEach(appState.allTagCounts.prefix(12), id: \.0) { tag, count in
                                Button {
                                    appState.selectedDestination = .timeline
                                    appState.searchFilter.tag = (appState.searchFilter.tag == tag) ? nil : tag
                                } label: {
                                    HStack(spacing: 6) {
                                        Text("#\(tag)")
                                            .font(.system(size: 12.5))
                                            .foregroundStyle(appState.searchFilter.tag == tag ? palette.accent : palette.secondaryText)
                                        Spacer()
                                        Text("\(count)")
                                            .font(.system(size: 11))
                                            .foregroundStyle(palette.mutedText)
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(appState.searchFilter.tag == tag ? palette.accent.opacity(0.12) : .clear)
                                    .clipShape(RoundedRectangle(cornerRadius: 6))
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 20)
            }

            if appState.availableUpdate != nil {
                Divider().overlay(palette.border.opacity(0.75))
                updateFooter
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
            }
        }
        .background(palette.sidebarBackground)
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 10, weight: .semibold))
            .tracking(1.0)
            .foregroundStyle(palette.mutedText)
            .padding(.horizontal, 8)
            .padding(.bottom, 4)
    }

    private func sidebarNavRow(_ dest: NavigationDestination) -> some View {
        let selected = appState.selectedDestination == dest
        return Button {
            appState.selectedDestination = dest
        } label: {
            HStack(spacing: 8) {
                Image(systemName: dest.iconName)
                    .font(.system(size: 13))
                    .frame(width: 18)
                    .foregroundStyle(selected ? palette.accent : palette.secondaryText)
                Text(dest.rawValue)
                    .font(.system(size: 13, weight: selected ? .semibold : .regular))
                    .foregroundStyle(selected ? palette.primaryText : palette.secondaryText)
                Spacer()
                if dest == .onThisDay && !appState.onThisDayEntries.isEmpty {
                    Text("\(appState.onThisDayEntries.count)")
                        .font(.system(size: 10.5, weight: .semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(palette.warmGold.opacity(0.22))
                        .foregroundStyle(palette.warmGold)
                        .clipShape(Capsule())
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(selected ? palette.accent.opacity(0.13) : .clear)
            .clipShape(RoundedRectangle(cornerRadius: 7))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func journalRow(id: String?, name: String, icon: String, colorHex: String, isPrimary: Bool, count: Int) -> some View {
        let selected = appState.selectedJournalFilterID == id && appState.selectedDestination == .timeline
        return Button {
            appState.selectedJournalFilterID = id
            appState.selectedDestination = .timeline
            appState.runSearch()
        } label: {
            HStack(spacing: 8) {
                Circle()
                    .fill(Color(hex: colorHex))
                    .frame(width: 9, height: 9)
                Text(name)
                    .font(.system(size: 13, weight: selected ? .semibold : .regular))
                    .foregroundStyle(selected ? palette.primaryText : palette.secondaryText)
                    .lineLimit(1)
                if isPrimary {
                    Image(systemName: "star.fill")
                        .font(.system(size: 9))
                        .foregroundStyle(palette.warmGold)
                        .help("Primary Journal (750-word goal, Habits & Mood)")
                }
                Spacer()
                Text("\(count)")
                    .font(.system(size: 11))
                    .foregroundStyle(palette.mutedText)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(selected ? palette.surfaceBackground : .clear)
            .clipShape(RoundedRectangle(cornerRadius: 7))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var updateFooter: some View {
        Button {
            appState.isUpdateSheetPresented = true
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "arrow.down.circle.fill")
                    .font(.system(size: 11.5))
                    .foregroundStyle(palette.successGreen)
                Text("Update to \(appState.availableUpdate?.tagName ?? "Latest")")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(palette.primaryText)
                Spacer()
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background(palette.successGreen.opacity(0.14))
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Install the latest Yomani release")
    }

    private var newJournalPopover: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("New Journal")
                .font(.headline)
            TextField("Journal Name (e.g., Gratitude)", text: $newJournalName)
                .textFieldStyle(.roundedBorder)
            HStack(spacing: 8) {
                ForEach(colorChoices, id: \.self) { hex in
                    Circle()
                        .fill(Color(hex: hex))
                        .frame(width: 20, height: 20)
                        .overlay(
                            Circle().stroke(.white, lineWidth: newJournalColor == hex ? 2.5 : 0)
                        )
                        .onTapGesture { newJournalColor = hex }
                }
            }
            HStack(spacing: 10) {
                ForEach(iconChoices, id: \.self) { icon in
                    Image(systemName: icon)
                        .padding(6)
                        .background(newJournalIcon == icon ? Color.accentColor.opacity(0.2) : .clear)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                        .onTapGesture { newJournalIcon = icon }
                }
            }
            HStack {
                Spacer()
                Button("Create") {
                    appState.addJournal(name: newJournalName, colorHex: newJournalColor, iconName: newJournalIcon)
                    newJournalName = ""
                    appState.isNewJournalPresented = false
                }
                .buttonStyle(.borderedProminent)
                .disabled(newJournalName.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(16)
        .frame(width: 260)
    }
}
