import SwiftUI
import YomaniCore

/// Calm editorial closing ritual ("Seal Today's Page") with a wax-seal press animation
/// that reveals the Mirror Card: automatic BYO-Key AI editorial marginalia + instant offline Vault Echo & Daily Wins.
public struct SealPageOverlayView: View {
    @Bindable var appState: AppState
    let card: MirrorCardData
    let palette: YomaniPalette

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var sealPressed: Bool = false
    @State private var showCard: Bool = false
    @State private var savedNoteConfirmation: Bool = false

    public init(appState: AppState, card: MirrorCardData, palette: YomaniPalette) {
        self.appState = appState
        self.card = card
        self.palette = palette
    }

    private var formattedDate: String {
        card.day.toDate().formatted(.dateTime.weekday(.wide).month(.wide).day().year())
    }

    public var body: some View {
        ZStack {
            // Soft editorial backdrop
            palette.canvasBackground.opacity(0.94)
                .ignoresSafeArea()
                .onTapGesture {
                    appState.closeSealPageOverlay()
                }

            if !showCard {
                waxSealBeat
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            } else {
                mirrorCardView
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
        }
        .task(id: card.entryID) {
            await runSealChoreography()
        }
    }

    // MARK: - Beat 1: Wax Seal Stamp

    private var waxSealBeat: some View {
        VStack(spacing: 18) {
            ZStack {
                Circle()
                    .fill(palette.accent)
                    .frame(width: 82, height: 82)
                    .shadow(color: palette.accent.opacity(0.32), radius: 18, y: 6)

                Circle()
                    .stroke(.white.opacity(0.35), lineWidth: 1.5)
                    .frame(width: 68, height: 68)

                Image(systemName: "seal.fill")
                    .font(.system(size: 32, weight: .regular))
                    .foregroundStyle(.white.opacity(0.95))
            }
            .scaleEffect(sealPressed ? 1.0 : 1.18)
            .opacity(sealPressed ? 1.0 : 0.2)

            VStack(spacing: 4) {
                Text("Page Sealed")
                    .font(.system(size: 20, weight: .semibold, design: .serif))
                    .foregroundStyle(palette.primaryText)
                Text(formattedDate)
                    .font(.system(size: 12.5))
                    .foregroundStyle(palette.mutedText)
            }
            .opacity(sealPressed ? 1.0 : 0.0)
        }
    }

    // MARK: - Beat 2: Mirror Card

    private var mirrorCardView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                // Header
                HStack(alignment: .center, spacing: 12) {
                    ZStack {
                        Circle()
                            .fill(palette.accent.opacity(0.14))
                            .frame(width: 38, height: 38)
                        Image(systemName: "seal.fill")
                            .font(.system(size: 16))
                            .foregroundStyle(palette.accent)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Page Sealed")
                            .font(.system(size: 19, weight: .semibold, design: .serif))
                            .foregroundStyle(palette.primaryText)
                        Text(formattedDate)
                            .font(.system(size: 12))
                            .foregroundStyle(palette.mutedText)
                    }

                    Spacer()

                    Button {
                        appState.closeSealPageOverlay()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(palette.mutedText)
                            .padding(7)
                            .background(palette.canvasBackground)
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .help("Close Mirror Card (Esc)")
                }

                // Daily Wins Row
                if !card.dailyWins.isEmpty {
                    HStack(spacing: 8) {
                        ForEach(card.dailyWins) { win in
                            HStack(spacing: 5) {
                                Image(systemName: win.iconName)
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(palette.successGreen)
                                Text(win.title)
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(palette.primaryText)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(palette.successGreen.opacity(0.12))
                            .clipShape(Capsule())
                            .help(win.subtitle)
                        }
                    }
                }

                // Newly Unlocked Craft Marks
                if !card.newlyUnlockedMarks.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("NEW CRAFT MARK UNLOCKED")
                            .font(.system(size: 10, weight: .bold))
                            .tracking(1.0)
                            .foregroundStyle(palette.warmGold)

                        ForEach(card.newlyUnlockedMarks) { mark in
                            HStack(spacing: 10) {
                                Image(systemName: mark.iconName)
                                    .font(.system(size: 14))
                                    .foregroundStyle(palette.warmGold)
                                    .frame(width: 28, height: 28)
                                    .background(palette.warmGold.opacity(0.14))
                                    .clipShape(Circle())
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(mark.title)
                                        .font(.system(size: 13, weight: .semibold, design: .serif))
                                        .foregroundStyle(palette.primaryText)
                                    Text(mark.detail)
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(palette.secondaryText)
                                }
                            }
                        }
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(palette.warmGold.opacity(0.08))
                    .clipShape(RoundedRectangle(cornerRadius: 11))
                    .overlay(RoundedRectangle(cornerRadius: 11).stroke(palette.warmGold.opacity(0.3), lineWidth: 1))
                }

                // Layer 1: AI Editorial Marginalia (auto-fetched when BYO-Key AI is configured & allowed)
                aiMarginaliaSection

                // Layer 2: Instant Offline Vault Echo
                if let echo = card.vaultEcho {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("VAULT ECHO · \(echo.reason.uppercased())")
                                .font(.system(size: 10, weight: .semibold))
                                .tracking(0.9)
                                .foregroundStyle(palette.mutedText)
                            Spacer()
                            Button {
                                if let target = appState.entries.first(where: { $0.id == echo.entryID }) {
                                    appState.closeSealPageOverlay()
                                    appState.selectEntry(target)
                                    appState.selectedDestination = .timeline
                                }
                            } label: {
                                Text(echo.day.isoString)
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(palette.accent)
                            }
                            .buttonStyle(.plain)
                        }

                        Text("“\(echo.excerpt)”")
                            .font(.system(size: 13.5, design: .serif))
                            .foregroundStyle(palette.secondaryText)
                            .lineSpacing(3)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(palette.canvasBackground)
                    .clipShape(RoundedRectangle(cornerRadius: 11))
                    .overlay(RoundedRectangle(cornerRadius: 11).stroke(palette.border, lineWidth: 1))
                }

                // Footer Craft Snapshot + Done button
                HStack(alignment: .center, spacing: 12) {
                    Text(card.craftSnapshot)
                        .font(.system(size: 12))
                        .foregroundStyle(palette.mutedText)
                    Spacer()
                    Button("Done") {
                        appState.closeSealPageOverlay()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(palette.accent)
                    .keyboardShortcut(.cancelAction)
                }
                .padding(.top, 4)
            }
            .padding(26)
            .frame(maxWidth: 560, alignment: .leading)
            .background(palette.surfaceBackground)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(palette.border, lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.14), radius: 26, y: 10)
            .padding(32)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private var aiMarginaliaSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("EDITORIAL MARGINALIA", systemImage: "sparkles")
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(0.9)
                    .foregroundStyle(palette.accent)
                Spacer()
                if appState.canAutoFetchMirrorAI && !appState.isLoadingMirrorAI {
                    Button {
                        savedNoteConfirmation = false
                        appState.fetchMirrorAIMarginalia()
                    } label: {
                        Label("Regenerate", systemImage: "arrow.clockwise")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(palette.mutedText)
                    }
                    .buttonStyle(.plain)
                }
            }

            if appState.isLoadingMirrorAI {
                HStack(spacing: 10) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Reading today's page…")
                        .font(.system(size: 13, design: .serif))
                        .foregroundStyle(palette.secondaryText)
                }
                .padding(.vertical, 6)
            } else if let note = appState.mirrorAIMarginalia, !note.isEmpty {
                HStack(alignment: .top, spacing: 12) {
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(palette.accent.opacity(0.7))
                        .frame(width: 2.5)
                    Text(note)
                        .font(.system(size: 14.5, design: .serif))
                        .foregroundStyle(palette.primaryText)
                        .lineSpacing(4)
                        .fixedSize(horizontal: false, vertical: true)
                }

                let alreadySaved = appState.selectedEntry?.mirrorNote == note || savedNoteConfirmation
                HStack {
                    Spacer()
                    if alreadySaved {
                        Label("Saved to page metadata", systemImage: "checkmark.circle.fill")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(palette.successGreen)
                    } else {
                        Button {
                            appState.saveMirrorNoteToCurrentPage(note)
                            savedNoteConfirmation = true
                        } label: {
                            Label("Save Note to Page", systemImage: "bookmark")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(palette.accent)
                        }
                        .buttonStyle(.plain)
                    }
                }
            } else if let err = appState.mirrorAIError {
                Text(err)
                    .font(.system(size: 12))
                    .foregroundStyle(palette.mutedText)
            } else if appState.canAutoFetchMirrorAI {
                Text("Write at least 10 words on this page to generate an editorial margin note.")
                    .font(.system(size: 12.5))
                    .foregroundStyle(palette.mutedText)
                    .lineSpacing(2)
            } else {
                Text("Add a BYO-Key AI provider in Settings → Opt-In AI and enable AI on this journal to receive an automatic editorial margin note when you seal a page.")
                    .font(.system(size: 12.5))
                    .foregroundStyle(palette.mutedText)
                    .lineSpacing(2)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.canvasBackground)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(palette.accent.opacity(0.24), lineWidth: 1))
    }

    @MainActor
    private func runSealChoreography() async {
        if reduceMotion {
            sealPressed = true
            showCard = true
            return
        }
        withAnimation(.spring(response: 0.34, dampingFraction: 0.72)) {
            sealPressed = true
        }
        try? await Task.sleep(for: .milliseconds(620))
        guard !Task.isCancelled else { return }
        withAnimation(.easeInOut(duration: 0.28)) {
            showCard = true
        }
    }
}
