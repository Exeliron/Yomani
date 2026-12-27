import SwiftUI
import AppKit
import YomaniCore

@main
struct YomaniApp: App {
    @State private var appState = AppState()

    var body: some Scene {
        WindowGroup("Yomani") {
            RootContentView(appState: appState)
                .frame(minWidth: 960, minHeight: 640)
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
                    appState.saveSelectedEntryNow()
                }
        }
        .windowStyle(.titleBar)
        .windowToolbarStyle(.unified(showsTitle: false))
        .commands {
            CommandGroup(after: .appInfo) {
                Button("Check for Updates…") {
                    guard !appState.lockManager.isLocked else { return }
                    appState.isUpdateSheetPresented = true
                }
                .disabled(appState.lockManager.isLocked)
            }

            CommandGroup(replacing: .newItem) {
                let commandsDisabled = !appState.hasVault || appState.lockManager.isLocked

                Button("Open Today's Page") {
                    guard !commandsDisabled else { return }
                    appState.openOrCreateTodayEntry()
                }
                .keyboardShortcut("n", modifiers: .command)
                .disabled(commandsDisabled)

                Button("Append Timestamped Moment") {
                    guard !commandsDisabled else { return }
                    appState.appendTimestampedMoment()
                }
                .keyboardShortcut("t", modifiers: .command)
                .disabled(commandsDisabled)

                Divider()

                Button("Start 5-Min Sprint Flow") {
                    guard !commandsDisabled else { return }
                    appState.startSprintFlow(minutes: 5)
                }
                .keyboardShortcut("s", modifiers: [.command, .shift])
                .disabled(commandsDisabled)

                Button("Start Open Flow (Pause to End)") {
                    guard !commandsDisabled else { return }
                    appState.startOpenFlow()
                }
                .keyboardShortcut("s", modifiers: [.command, .option])
                .disabled(commandsDisabled)

                Button("Seal Today's Page") {
                    guard !commandsDisabled else { return }
                    appState.sealCurrentPage()
                }
                .keyboardShortcut("e", modifiers: [.command, .shift])
                .disabled(commandsDisabled)

                Button("Open Guided \(appState.weeklyReviewWeekdayName) Review") {
                    guard !commandsDisabled else { return }
                    appState.openWeeklyReview(anchorDay: appState.selectedEntry?.day ?? appState.logicalToday)
                }
                .keyboardShortcut("r", modifiers: [.command, .option])
                .disabled(commandsDisabled)
            }

            CommandMenu("Navigate") {
                let commandsDisabled = !appState.hasVault || appState.lockManager.isLocked

                Button("Command Palette…") {
                    guard !commandsDisabled else { return }
                    appState.isPromptBrowserPresented = false
                    appState.isCommandPalettePresented.toggle()
                }
                .keyboardShortcut("k", modifiers: .command)
                .disabled(commandsDisabled)

                Button("Browse Prompts…") {
                    guard !commandsDisabled else { return }
                    appState.isCommandPalettePresented = false
                    appState.isPromptBrowserPresented.toggle()
                }
                .keyboardShortcut("p", modifiers: .option)
                .disabled(commandsDisabled)

                Button(appState.isFocusMode ? "Exit Focus Mode" : "Enter Focus Mode") {
                    guard !commandsDisabled else { return }
                    withAnimation(.easeInOut(duration: 0.2)) {
                        appState.isFocusMode.toggle()
                    }
                }
                .keyboardShortcut("f", modifiers: [.command, .shift])
                .disabled(commandsDisabled)

                Button(appState.isInspectorVisible ? "Hide Context & Habits Drawer" : "Show Context & Habits Drawer") {
                    guard !commandsDisabled else { return }
                    withAnimation(.easeInOut(duration: 0.2)) {
                        appState.isInspectorVisible.toggle()
                    }
                }
                .keyboardShortcut("i", modifiers: [.command, .option])
                .disabled(commandsDisabled)

                Divider()

                Button("Lock Yomani") {
                    guard appState.hasVault && !appState.lockManager.isLocked else { return }
                    appState.lockManager.lockImmediately()
                }
                .keyboardShortcut("l", modifiers: .command)
                .disabled(!appState.hasVault || appState.lockManager.isLocked)
            }
        }

        Settings {
            SettingsView(appState: appState)
                .frame(width: 620, height: 520)
        }
    }
}
