import SwiftUI
import YomaniCore

private struct PaletteCommand: Identifiable {
    let id = UUID()
    let title: String
    let subtitle: String
    let icon: String
    let action: () -> Void
}

public struct CommandPaletteView: View {
    @Bindable var appState: AppState
    let palette: YomaniPalette

    @State private var query: String = ""
    @FocusState private var isFocused: Bool

    private var commands: [PaletteCommand] {
        var list: [PaletteCommand] = [
            PaletteCommand(title: "Open Today's Page", subtitle: appState.logicalToday.isoString, icon: "sun.horizon.fill") {
                appState.openOrCreateTodayEntry()
            },
            PaletteCommand(title: "Start 5-Minute Sprint", subtitle: "Fixed 5:00 distraction-free freewrite (⇧⌘S)", icon: "timer") {
                appState.startSprintFlow(minutes: 5)
            },
            PaletteCommand(title: "Start Open Flow (Untimed)", subtitle: "Write endlessly — a \(appState.effectiveOpenFlowPauseSeconds)s pause gently ends flow", icon: "wind") {
                appState.startOpenFlow()
            },
            PaletteCommand(title: "Seal Today's Page", subtitle: "Closing ritual + AI marginalia & Vault Echo", icon: "seal.fill") {
                appState.sealCurrentPage()
            },
            PaletteCommand(title: "Append Timestamped Moment", subtitle: "Insert ### HH:mm into today's file", icon: "clock.badge.plus") {
                appState.appendTimestampedMoment()
            },
            PaletteCommand(title: "Open Guided \(appState.weeklyReviewWeekdayName) Review", subtitle: "7-day weekly synthesis", icon: "sparkles.rectangle.stack") {
                appState.openWeeklyReview(anchorDay: appState.logicalToday)
            },
            PaletteCommand(title: "Browse Prompts (Index Card Spread)", subtitle: "Deal 3 stationery prompt cards on demand (⌥P)", icon: "rectangle.stack.fill") {
                appState.isPromptBrowserPresented = true
            },
            PaletteCommand(title: "Insert Random Prompt", subtitle: "Pull from curated high-signal offline prompts", icon: "lightbulb.fill") {
                let p = appState.promptEngine.randomPrompt(state: appState.promptState)
                appState.insertPrompt(p)
                appState.selectedDestination = .timeline
            },
            PaletteCommand(title: "Insert Low-Energy Prompt", subtitle: "Quick list, sentence stem, or 10-second on-ramp", icon: "feather") {
                let p = appState.promptEngine.randomPrompt(effort: .low, state: appState.promptState)
                appState.insertPrompt(p)
                appState.selectedDestination = .timeline
            },
            PaletteCommand(title: appState.isFocusMode ? "Exit Focus Mode" : "Enter Focus Mode", subtitle: "⇧⌘F", icon: "arrow.up.left.and.arrow.down.right") {
                appState.isFocusMode.toggle()
            },
            PaletteCommand(title: "Lock Yomani", subtitle: "Touch ID / Password lock (⌘L)", icon: "lock.fill") {
                appState.lockManager.lockImmediately()
            },
            PaletteCommand(title: "Check for Updates…", subtitle: "Download latest Yomani release from GitHub", icon: "arrow.down.circle.fill") {
                appState.isUpdateSheetPresented = true
            }
        ]

        // Natural date jump if query looks like a date keyword or ISO date
        let lower = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if lower == "yesterday" {
            let yday = appState.logicalToday.adding(days: -1)
            list.insert(PaletteCommand(title: "Jump to Yesterday", subtitle: yday.isoString, icon: "calendar") {
                appState.openOrCreateEntry(on: yday, in: appState.primaryJournal)
            }, at: 0)
        } else if let parsedDay = LocalDay(isoString: lower) {
            list.insert(PaletteCommand(title: "Jump to \(parsedDay.isoString)", subtitle: "Open or create daily page", icon: "calendar") {
                appState.openOrCreateEntry(on: parsedDay, in: appState.primaryJournal)
            }, at: 0)
        }

        // Switch journals
        for journal in appState.journals {
            list.append(PaletteCommand(title: "Switch to \(journal.name)", subtitle: "Journal", icon: journal.iconName) {
                appState.selectedJournalFilterID = journal.id
                appState.selectedDestination = .timeline
                appState.runSearch()
            })
        }

        // Navigation views
        for dest in NavigationDestination.allCases {
            list.append(PaletteCommand(title: "Go to \(dest.rawValue)", subtitle: "View", icon: dest.iconName) {
                appState.selectedDestination = dest
            })
        }

        if lower.isEmpty { return list }
        return list.filter {
            $0.title.lowercased().contains(lower) || $0.subtitle.lowercased().contains(lower)
        }
    }

    public var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "command")
                    .foregroundStyle(palette.accent)
                TextField("Jump to date (YYYY-MM-DD, yesterday), journal, sprint, or action…", text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 15))
                    .focused($isFocused)
                    .onSubmit {
                        if let first = commands.first {
                            first.action()
                            appState.isCommandPalettePresented = false
                        }
                    }
                Button("Esc") {
                    appState.isCommandPalettePresented = false
                }
                .font(.caption)
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            .padding(14)

            Divider().overlay(palette.border)

            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(commands) { cmd in
                        Button {
                            cmd.action()
                            appState.isCommandPalettePresented = false
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: cmd.icon)
                                    .frame(width: 20)
                                    .foregroundStyle(palette.accent)
                                Text(cmd.title)
                                    .font(.system(size: 13.5, weight: .medium))
                                    .foregroundStyle(palette.primaryText)
                                Spacer()
                                Text(cmd.subtitle)
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(palette.mutedText)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(8)
            }
            .frame(maxHeight: 340)
        }
        .frame(width: 540)
        .background(palette.canvasBackground)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(palette.border, lineWidth: 1))
        .shadow(color: .black.opacity(0.24), radius: 22, y: 10)
        .onAppear { isFocused = true }
        .onKeyPress(.escape) {
            appState.isCommandPalettePresented = false
            return .handled
        }
    }
}
