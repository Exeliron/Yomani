import SwiftUI
import AppKit
import YomaniCore

public struct SettingsView: View {
    @Bindable var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var systemScheme

    @State private var apiKeyDraft: String = ""
    @State private var keySavedMessage: String?
    @State private var githubTokenDraft: String = ""
    @State private var githubTokenMsg: String?
    @State private var showGoogleCalendarSheet: Bool = false
    @State private var showUpdateSheet: Bool = false

    public init(appState: AppState) {
        self.appState = appState
    }

    private var palette: YomaniPalette {
        YomaniPalette.forMode(appState.settings.themeMode, systemScheme: systemScheme)
    }

    private func closeSettingsWindow() {
        if let window = NSApp.keyWindow, window.title.localizedCaseInsensitiveContains("settings") || window.identifier?.rawValue.contains("Settings") == true {
            window.close()
        } else {
            dismiss()
        }
    }

    public var body: some View {
        TabView {
            vaultAndAppearanceTab
                .tabItem { Label("General", systemImage: "book.pages") }

            writingGoalAndRemindersTab
                .tabItem { Label("\(appState.settings.dailyWordGoal)w & Habits", systemImage: "flame") }

            privacyAndSecurityTab
                .tabItem { Label("Privacy & Lock", systemImage: "lock.shield") }

            byoAITab
                .tabItem { Label("Opt-In AI", systemImage: "sparkles") }

            updatesTab
                .tabItem { Label("Updates", systemImage: "arrow.down.circle") }
        }
        .padding(16)
        .background {
            Button("") {
                closeSettingsWindow()
            }
            .keyboardShortcut(.cancelAction)
            .opacity(0)
            .allowsHitTesting(false)
        }
        .onKeyPress(.escape) {
            closeSettingsWindow()
            return .handled
        }
        .sheet(isPresented: $showGoogleCalendarSheet) {
            GoogleCalendarSheet(appState: appState, palette: palette)
        }
        .sheet(isPresented: $showUpdateSheet) {
            UpdateSheetView(appState: appState, palette: palette)
        }
        .onChange(of: appState.settings) { _, _ in
            appState.persistSettings()
        }
    }

    private var vaultAndAppearanceTab: some View {
        Form {
            Section("Markdown Vault (iCloud Drive / Google Drive / Local)") {
                HStack {
                    Text(appState.vaultDisplayPath.isEmpty ? "No vault selected" : appState.vaultDisplayPath)
                        .font(.system(size: 12, design: .monospaced))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                    Button("Change Folder…") {
                        pickVaultFolder()
                    }
                    Button("Reveal in Finder") {
                        if let url = appState.vaultManager.vaultURL {
                            NSWorkspace.shared.activateFileViewerSelecting([url])
                        }
                    }
                }
            }

            Section("Theme & Editorial Typography") {
                Picker("Theme", selection: $appState.settings.themeMode) {
                    ForEach(YomaniThemeMode.allCases, id: \.self) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                Picker("Font Family", selection: $appState.settings.fontFamily) {
                    ForEach(EditorFontFamily.allCases, id: \.self) { family in
                        Text(family.displayName).tag(family)
                    }
                }
                Slider(value: $appState.settings.fontSize, in: 13...22, step: 0.5) {
                    Text("Font Size (\(String(format: "%.1f", appState.settings.fontSize)) pt)")
                }
                Toggle("Full-Width Editor", isOn: $appState.settings.useFullWidthEditor)
                Slider(value: $appState.settings.maxEditorWidth, in: 580...1200, step: 20) {
                    Text("Paper Width (\(Int(appState.settings.maxEditorWidth)) px)")
                }
                .disabled(appState.settings.useFullWidthEditor)
                Toggle("Typewriter Scrolling (Keep Active Line Centered)", isOn: $appState.settings.typewriterScrolling)
            }

            Section("Automatic Metadata & Context") {
                Toggle("Auto-Capture Location (CoreLocation)", isOn: $appState.settings.autoCaptureLocation)
                Toggle("Auto-Capture Local Weather (Open-Meteo)", isOn: $appState.settings.autoCaptureWeather)
                Toggle("Use Fahrenheit (°F)", isOn: $appState.settings.useFahrenheit)
                Toggle("Auto-Capture Now Playing Music (Apple Music / Spotify)", isOn: $appState.settings.autoCaptureMusic)
                Toggle("Show Calendar Events in Context Drawer", isOn: $appState.settings.showCalendarContext)
                HStack {
                    Text("Google Calendars Connected: \(appState.settings.googleCalendarFeeds.count)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Manage Google Calendars…") {
                        showGoogleCalendarSheet = true
                    }
                }
                Toggle("Show Daily Photos in Context Drawer", isOn: $appState.settings.showPhotosContext)
            }
        }
        .formStyle(.grouped)
    }

    private var writingGoalAndRemindersTab: some View {
        Form {
            Section("\(appState.settings.dailyWordGoal)-Word Daily Goal (Primary Journal)") {
                Stepper(
                    "Daily Word Goal: \(appState.settings.dailyWordGoal) words",
                    value: $appState.settings.dailyWordGoal,
                    in: 100...3000,
                    step: 50
                )
                Picker("End-of-Day Late-Night Cutoff", selection: $appState.settings.endOfDayCutoffHour) {
                    Text("Midnight (00:00)").tag(0)
                    Text("01:00 AM").tag(1)
                    Text("02:00 AM").tag(2)
                    Text("03:00 AM (Recommended)").tag(3)
                    Text("04:00 AM").tag(4)
                }
                Stepper(
                    "Forgiving Streak Rest Days / Week: \(appState.settings.forgivingRestDaysPerWeek)",
                    value: $appState.settings.forgivingRestDaysPerWeek,
                    in: 0...2
                )
                Toggle("Play Subtle Chime When Crossing \(appState.settings.dailyWordGoal) Words", isOn: $appState.settings.playMilestoneChime)
            }

            Section("Flow State (Untimed Freewrite)") {
                Picker("End Open Flow After Pause", selection: $appState.settings.openFlowPauseSeconds) {
                    Text("10 seconds").tag(10)
                    Text("15 seconds (Default)").tag(15)
                    Text("30 seconds").tag(30)
                    Text("60 seconds").tag(60)
                }
                Text("Open Flow has no time limit—keep writing to stay in flow; pausing past this limit gently finishes the session.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Smart Evening Nudge Notification") {
                Toggle("Remind me in the evening if under \(appState.settings.dailyWordGoal) words", isOn: $appState.settings.eveningNudgeEnabled)
                if appState.settings.eveningNudgeEnabled {
                    HStack {
                        Picker("Hour", selection: $appState.settings.eveningNudgeHour) {
                            ForEach(17...23, id: \.self) { h in
                                Text(String(format: "%02d:00", h)).tag(h)
                            }
                        }
                        Picker("Minute", selection: $appState.settings.eveningNudgeMinute) {
                            Text("00").tag(0)
                            Text("15").tag(15)
                            Text("30").tag(30)
                            Text("45").tag(45)
                        }
                    }
                    Text("Automatically suppressed as soon as you reach your daily word goal.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section("Guided Weekly Review") {
                Picker("Weekly Review Day", selection: $appState.settings.weeklyReviewWeekday) {
                    Text("Saturday (Sun–Sat Week)").tag(7)
                    Text("Friday").tag(6)
                    Text("Sunday").tag(1)
                }
            }
        }
        .formStyle(.grouped)
    }

    private var privacyAndSecurityTab: some View {
        Form {
            Section("App Lock (Touch ID / Apple Watch / macOS Password)") {
                Toggle("Enable App Lock", isOn: $appState.settings.appLockEnabled)
                Picker("Auto-Lock Timeout", selection: $appState.settings.autoLockTimeout) {
                    ForEach(AutoLockTimeout.allCases, id: \.self) { timeout in
                        Text(timeout.displayName).tag(timeout)
                    }
                }
                .disabled(!appState.settings.appLockEnabled)
                Toggle("Blur Journal in Mission Control & App Switcher", isOn: $appState.settings.blurInAppSwitcher)
                    .disabled(!appState.settings.appLockEnabled)
            }

            Section("Storage Privacy Model") {
                Text("Your entries are stored as plain, human-readable Markdown files inside your chosen vault folder so they remain yours forever. Disk encryption is provided by macOS FileVault, and your BYO AI API keys and calendar links are stored locally in Application Support with private user-only (0600) permissions.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private var byoAITab: some View {
        Form {
            Section("Bring-Your-Own API Key (Stored Locally, User-Only)") {
                Picker("AI Provider", selection: $appState.settings.aiProvider) {
                    ForEach(AIProviderKind.allCases, id: \.self) { provider in
                        Text(provider.displayName).tag(provider)
                    }
                }
                .onChange(of: appState.settings.aiProvider) { _, newProvider in
                    apiKeyDraft = KeychainStore.loadAPIKey(for: newProvider) ?? ""
                    keySavedMessage = nil
                }

                SecureField("Paste \(appState.settings.aiProvider.displayName) API Key…", text: $apiKeyDraft)
                TextField(
                    "Model Override (default: \(appState.settings.aiProvider.defaultModel))",
                    text: Binding(
                        get: { appState.settings.modelOverride(for: appState.settings.aiProvider) },
                        set: { appState.settings.setModelOverride($0, for: appState.settings.aiProvider) }
                    )
                )

                HStack {
                    Button("Save Key") {
                        do {
                            try KeychainStore.saveAPIKey(apiKeyDraft, for: appState.settings.aiProvider)
                            keySavedMessage = apiKeyDraft.isEmpty ? "Key removed." : "Saved locally (user-only permissions)."
                        } catch {
                            keySavedMessage = "Could not save key: \(error.localizedDescription)"
                        }
                    }
                    .buttonStyle(.borderedProminent)

                    if KeychainStore.hasAPIKey(for: appState.settings.aiProvider) {
                        Button("Remove Key", role: .destructive) {
                            KeychainStore.deleteAPIKey(for: appState.settings.aiProvider)
                            apiKeyDraft = ""
                            keySavedMessage = "Key removed."
                        }
                    }

                    if let msg = keySavedMessage {
                        Text(msg).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }

            Section("Per-Journal AI Privacy Controls") {
                ForEach(appState.journals) { journal in
                    Toggle("Allow Opt-In AI on “\(journal.name)”", isOn: Binding(
                        get: { journal.aiAllowed },
                        set: { _ in appState.toggleJournalAIAllowed(journal.id) }
                    ))
                }
            }
        }
        .formStyle(.grouped)
        .onAppear {
            apiKeyDraft = KeychainStore.loadAPIKey(for: appState.settings.aiProvider) ?? ""
        }
    }

    private var updatesTab: some View {
        Form {
            Section("In-App Software Updates") {
                HStack {
                    Text("Installed Version")
                    Spacer()
                    Text("v\(AppUpdaterService.currentVersionString) (build \(AppUpdaterService.currentBuildNumber))")
                        .foregroundStyle(.secondary)
                }
                Toggle("Automatically check for updates on launch", isOn: $appState.settings.autoCheckForUpdates)
                TextField("GitHub Repository (owner/repo)", text: $appState.settings.updateRepoSlug)
                HStack {
                    Button("Check for Updates Now…") {
                        showUpdateSheet = true
                    }
                    .buttonStyle(.borderedProminent)
                    Spacer()
                    if let update = appState.availableUpdate {
                        Text("Available: \(update.tagName)")
                            .font(.caption)
                            .foregroundStyle(.green)
                    }
                }
            }

            Section("Optional GitHub Token (Stored Locally, User-Only)") {
                SecureField("github_pat_… (Contents: Read-only)", text: $githubTokenDraft)
                HStack {
                    Button("Save Token") {
                        do {
                            try KeychainStore.saveGitHubUpdateToken(githubTokenDraft)
                            githubTokenMsg = githubTokenDraft.isEmpty ? "Token removed." : "Saved locally (user-only permissions)."
                        } catch {
                            githubTokenMsg = "Could not save token: \(error.localizedDescription)"
                        }
                    }
                    .buttonStyle(.borderedProminent)

                    if KeychainStore.hasGitHubUpdateToken() {
                        Button("Remove Token", role: .destructive) {
                            KeychainStore.deleteGitHubUpdateToken()
                            githubTokenDraft = ""
                            githubTokenMsg = "Token removed."
                        }
                    }

                    if let msg = githubTokenMsg {
                        Text(msg).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Text("Only needed if \(appState.settings.updateRepoSlug) is private or rate-limited. Create a Fine-Grained PAT on GitHub scoped to Contents: Read-only.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onAppear {
            githubTokenDraft = KeychainStore.loadGitHubUpdateToken() ?? ""
        }
    }

    private func pickVaultFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        if panel.runModal() == .OK, let url = panel.url {
            appState.selectVaultFolder(url)
        }
    }
}
