import SwiftUI
import AppKit
import YomaniCore

public struct VaultOnboardingView: View {
    @Bindable var appState: AppState
    let palette: YomaniPalette

    public var body: some View {
        VStack(spacing: 28) {
            Spacer()

            VStack(spacing: 12) {
                Image(systemName: "book.pages.fill")
                    .font(.system(size: 52))
                    .foregroundStyle(palette.accent)

                Text("Welcome to Yomani")
                    .font(.system(size: 32, weight: .semibold, design: .serif))
                    .foregroundStyle(palette.primaryText)

                Text("A calm, private macOS journal stored as plain Markdown files you own forever.")
                    .font(.system(size: 15))
                    .foregroundStyle(palette.secondaryText)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 460)
            }

            VStack(alignment: .leading, spacing: 12) {
                featureRow(icon: "doc.text", text: "One daily Markdown file per journal — readable in any editor")
                featureRow(icon: "icloud", text: "Sync privately via iCloud Drive, Google Drive, or keep 100% local")
                featureRow(icon: "flame", text: "750-word daily stepping stones, Sprint Flow, habits & Saturday Reviews")
                featureRow(icon: "lock.shield", text: "Touch ID lock & strictly opt-in BYO-key AI (zero background tracking)")
            }
            .padding(22)
            .background(palette.surfaceBackground)
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(palette.border, lineWidth: 1))
            .frame(maxWidth: 500)

            HStack(spacing: 14) {
                Button {
                    chooseFolder(startingAt: VaultManager.suggestedDefaultVaultURL())
                } label: {
                    Label("Choose Vault Folder (iCloud / Google Drive / Local)", systemImage: "folder.badge.plus")
                        .font(.system(size: 14, weight: .semibold))
                        .padding(.horizontal, 20)
                        .padding(.vertical, 11)
                }
                .buttonStyle(.borderedProminent)
                .tint(palette.accent)
            }

            Text("Tip: Select an existing folder inside iCloud Drive or Google Drive for Desktop to sync across Macs.")
                .font(.system(size: 12))
                .foregroundStyle(palette.mutedText)

            Spacer()
        }
        .padding(36)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(palette.canvasBackground)
    }

    private func featureRow(icon: String, text: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .frame(width: 22)
                .foregroundStyle(palette.accent)
            Text(text)
                .font(.system(size: 13.5))
                .foregroundStyle(palette.primaryText)
        }
    }

    private func chooseFolder(startingAt defaultURL: URL) {
        let panel = NSOpenPanel()
        panel.title = "Choose Your Yomani Journal Folder"
        panel.message = "Select or create a folder in iCloud Drive, Google Drive, or on your Mac."
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = defaultURL.deletingLastPathComponent()

        if panel.runModal() == .OK, let url = panel.url {
            appState.selectVaultFolder(url)
        }
    }
}
