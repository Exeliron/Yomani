import SwiftUI
import AppKit
import YomaniCore

/// Editorial modal for checking, downloading, and installing Yomani updates in-place from GitHub Releases.
public struct UpdateSheetView: View {
    @Bindable var appState: AppState
    let palette: YomaniPalette
    @Environment(\.dismiss) private var dismiss

    @State private var tokenDraft: String = ""
    @State private var tokenSavedMsg: String?

    public var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Yomani Software Update")
                        .font(.system(size: 20, weight: .semibold, design: .serif))
                        .foregroundStyle(palette.primaryText)
                    Text("Installed version: v\(AppUpdaterService.currentVersionString) (build \(AppUpdaterService.currentBuildNumber))")
                        .font(.caption)
                        .foregroundStyle(palette.secondaryText)
                }
                Spacer()
                Button("Close") {
                    appState.isUpdateSheetPresented = false
                    dismiss()
                }
                .disabled(appState.isInstallingUpdate)
            }
            .padding(18)

            Divider().overlay(palette.border)

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if appState.isCheckingForUpdates {
                        HStack(spacing: 10) {
                            ProgressView().scaleEffect(0.8)
                            Text("Checking GitHub Releases for \(appState.settings.updateRepoSlug)…")
                                .font(.system(size: 13.5))
                                .foregroundStyle(palette.secondaryText)
                        }
                        .padding(16)
                    } else if let release = appState.availableUpdate {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Image(systemName: "arrow.down.circle.fill")
                                    .font(.system(size: 24))
                                    .foregroundStyle(palette.accent)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("\(release.title) is available")
                                        .font(.system(size: 16, weight: .semibold, design: .serif))
                                        .foregroundStyle(palette.primaryText)
                                    Text("Tag \(release.tagName) • \(release.formattedSize) • Installs to \(AppUpdaterService.resolvedInstallDestinationURL().path)")
                                        .font(.caption)
                                        .foregroundStyle(palette.secondaryText)
                                }
                                Spacer()
                            }

                            if !release.releaseNotes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                Text(release.releaseNotes)
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(palette.secondaryText)
                                    .padding(10)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(palette.canvasBackground)
                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                            }

                            HStack(spacing: 10) {
                                Button {
                                    Task { await appState.installAvailableUpdate() }
                                } label: {
                                    Label(
                                        appState.isInstallingUpdate
                                            ? (appState.updateProgressText.isEmpty ? "Downloading & Installing…" : appState.updateProgressText)
                                            : "Download, Install & Relaunch",
                                        systemImage: "arrow.triangle.2.circlepath"
                                    )
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(palette.accent)
                                .disabled(appState.isInstallingUpdate)

                                if appState.isInstallingUpdate {
                                    ProgressView().scaleEffect(0.7)
                                }
                            }

                            if let err = appState.updateErrorMessage {
                                Label(err, systemImage: "exclamationmark.triangle.fill")
                                    .font(.system(size: 12))
                                    .foregroundStyle(.red)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .padding(14)
                        .background(palette.surfaceBackground)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(palette.border, lineWidth: 1))
                    } else if let err = appState.updateErrorMessage {
                        VStack(alignment: .leading, spacing: 10) {
                            Label("Could Not Check for Updates", systemImage: "exclamationmark.triangle.fill")
                                .font(.headline)
                                .foregroundStyle(palette.warmGold)
                            Text(err)
                                .font(.system(size: 12.5))
                                .foregroundStyle(palette.secondaryText)
                        }
                        .padding(14)
                        .background(palette.surfaceBackground)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                    } else {
                        HStack(spacing: 12) {
                            Image(systemName: "checkmark.seal.fill")
                                .font(.system(size: 24))
                                .foregroundStyle(palette.successGreen)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Yomani is up to date")
                                    .font(.system(size: 15, weight: .semibold, design: .serif))
                                    .foregroundStyle(palette.primaryText)
                                Text("You are running the latest version (v\(AppUpdaterService.currentVersionString)).")
                                    .font(.caption)
                                    .foregroundStyle(palette.secondaryText)
                            }
                            Spacer()
                            Button("Check Again") {
                                Task { await appState.checkForUpdates(silent: false) }
                            }
                            .buttonStyle(.bordered)
                        }
                        .padding(14)
                        .background(palette.surfaceBackground)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                    }

                    // Optional Token DisclosureGroup (only needed for private or rate-limited repos)
                    DisclosureGroup("Optional: GitHub Token (only needed for private repos)") {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Public repositories do not require a token. Add a read-only token only if \(appState.settings.updateRepoSlug) is private or rate-limited.")
                                .font(.system(size: 11.5))
                                .foregroundStyle(palette.secondaryText)
                            HStack(spacing: 8) {
                                SecureField("Optional github_pat_…", text: $tokenDraft)
                                    .textFieldStyle(.roundedBorder)
                                Button("Save & Check") {
                                    do {
                                        try KeychainStore.saveGitHubUpdateToken(tokenDraft)
                                        tokenSavedMsg = tokenDraft.isEmpty ? "Token cleared." : "Saved locally (user-only permissions)."
                                        Task { await appState.checkForUpdates(silent: false) }
                                    } catch {
                                        tokenSavedMsg = "Could not save token: \(error.localizedDescription)"
                                    }
                                }
                                .buttonStyle(.bordered)
                                if KeychainStore.hasGitHubUpdateToken() {
                                    Button("Clear", role: .destructive) {
                                        KeychainStore.deleteGitHubUpdateToken()
                                        tokenDraft = ""
                                        tokenSavedMsg = "Token cleared."
                                        Task { await appState.checkForUpdates(silent: false) }
                                    }
                                    .buttonStyle(.bordered)
                                }
                            }
                            if let tokenSavedMsg {
                                Text(tokenSavedMsg)
                                    .font(.caption2)
                                    .foregroundStyle(palette.secondaryText)
                            }
                        }
                        .padding(.top, 6)
                    }
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(palette.mutedText)
                    .padding(12)
                    .background(palette.surfaceBackground)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                }
                .padding(18)
            }
        }
        .frame(width: 560, height: 420)
        .background(palette.canvasBackground)
        .onAppear {
            tokenDraft = KeychainStore.loadGitHubUpdateToken() ?? ""
            if appState.availableUpdate == nil && !appState.isCheckingForUpdates {
                Task { await appState.checkForUpdates(silent: false) }
            }
        }
    }
}
