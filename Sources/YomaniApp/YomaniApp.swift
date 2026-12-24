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
                    appState.isUpdateSheetPresented = true
                }
            }

            CommandGroup(replacing: .newItem) {
                Button("Open Today's Page") {
                    appState.openOrCreateTodayEntry()
                }
                .keyboardShortcut("n", modifiers: .command)

                Button("Append Timestamped Moment") {
                    appState.appendTimestampedMoment()
                }
                .keyboardShortcut("t", modifiers: .command)

                Divider()

                Button("Start 5-Min Sprint Flow") {
                    appState.startSprintFlow(minutes: 5)
                }
                .keyboardShortcut("s", modifiers: [.command, .shift])

                Button("Start Open Flow (Pause to End)") {
                    appState.startOpenFlow()
                }
                .keyboardShortcut("s", modifiers: [.command, .option])

                Button("Seal Today's Page") {
                    appState.sealCurrentPage()
                }
                .keyboardShortcut("e", modifiers: [.command, .shift])

                Button("Open Guided Saturday Review") {
                    appState.isSaturdayReviewPresented = true
                }
                .keyboardShortcut("r", modifiers: [.command, .option])
            }

            CommandMenu("Navigate") {
                Button("Command Palette…") {
                    appState.isCommandPalettePresented.toggle()
                }
                .keyboardShortcut("k", modifiers: .command)

                Button("Browse Prompts…") {
                    appState.isPromptBrowserPresented.toggle()
                }
                .keyboardShortcut("p", modifiers: .option)

                Button(appState.isFocusMode ? "Exit Focus Mode" : "Enter Focus Mode") {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        appState.isFocusMode.toggle()
                    }
                }
                .keyboardShortcut("f", modifiers: [.command, .shift])

                Button(appState.isInspectorVisible ? "Hide Context & Habits Drawer" : "Show Context & Habits Drawer") {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        appState.isInspectorVisible.toggle()
                    }
                }
                .keyboardShortcut("i", modifiers: [.command, .option])

                Divider()

                Button("Lock Yomani") {
                    appState.lockManager.lockImmediately()
                }
                .keyboardShortcut("l", modifiers: .command)
            }
        }

        Settings {
            SettingsView(appState: appState)
                .frame(width: 620, height: 520)
        }
    }
}
