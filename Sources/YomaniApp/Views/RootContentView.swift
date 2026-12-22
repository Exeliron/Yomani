import SwiftUI
import YomaniCore

public struct RootContentView: View {
    @Bindable var appState: AppState
    @Environment(\.colorScheme) private var systemScheme

    public init(appState: AppState) {
        self.appState = appState
    }

    private var palette: YomaniPalette {
        YomaniPalette.forMode(appState.settings.themeMode, systemScheme: systemScheme)
    }

    public var body: some View {
        ZStack {
            if !appState.hasVault {
                VaultOnboardingView(appState: appState, palette: palette)
            } else {
                mainWorkspace
            }

            if appState.isCommandPalettePresented {
                Color.black.opacity(0.28)
                    .ignoresSafeArea()
                    .onTapGesture { appState.isCommandPalettePresented = false }
                CommandPaletteView(appState: appState, palette: palette)
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }

            if let toast = appState.toastMessage {
                VStack {
                    Spacer()
                    Text(toast)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(palette.primaryText)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 9)
                        .background(palette.surfaceBackground.opacity(0.96))
                        .clipShape(Capsule())
                        .overlay(Capsule().stroke(palette.border, lineWidth: 1))
                        .shadow(color: .black.opacity(0.14), radius: 10, y: 4)
                        .padding(.bottom, 22)
                }
                .allowsHitTesting(false)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            if appState.lockManager.isLocked || appState.lockManager.isPrivacyBlurred {
                LockScreenOverlayView(
                    lockManager: appState.lockManager,
                    palette: palette,
                    isBlurredOnly: !appState.lockManager.isLocked && appState.lockManager.isPrivacyBlurred
                )
                .transition(.opacity)
            }
        }
        .preferredColorScheme(palette.preferredColorScheme)
        .sheet(isPresented: $appState.isSaturdayReviewPresented) {
            SaturdayReviewSheet(appState: appState, palette: palette)
        }
        .sheet(isPresented: $appState.isHabitManagerPresented) {
            HabitManagerSheet(appState: appState, palette: palette)
        }
        .sheet(isPresented: $appState.isAIReflectPresented) {
            AIReflectSheet(appState: appState, palette: palette)
        }
        .sheet(isPresented: $appState.isGoogleCalendarSheetPresented) {
            GoogleCalendarSheet(appState: appState, palette: palette)
        }
        .sheet(isPresented: $appState.isUpdateSheetPresented) {
            UpdateSheetView(appState: appState, palette: palette)
        }
        .overlay(alignment: .bottomTrailing) {
            if let update = appState.availableUpdate, !appState.isFocusMode, appState.hasVault {
                Button {
                    appState.isUpdateSheetPresented = true
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.down.circle.fill")
                            .foregroundStyle(.white)
                        Text("Update to \(update.tagName)")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(palette.accent)
                    .clipShape(Capsule())
                    .shadow(color: .black.opacity(0.18), radius: 8, y: 3)
                }
                .buttonStyle(.plain)
                .padding(.trailing, 18)
                .padding(.bottom, 16)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: appState.isFocusMode)
        .animation(.easeInOut(duration: 0.2), value: appState.isCommandPalettePresented)
        .animation(.easeInOut(duration: 0.2), value: appState.toastMessage)
    }

    @ViewBuilder
    private var mainWorkspace: some View {
        HStack(spacing: 0) {
            if !appState.isFocusMode {
                SidebarView(appState: appState, palette: palette)
                    .frame(width: 224)
                Divider().overlay(palette.border)
            }

            if appState.isFocusMode {
                EntryEditorContainerView(appState: appState, palette: palette)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                switch appState.selectedDestination {
                case .timeline:
                    MiddleColumnView(appState: appState, palette: palette)
                        .frame(width: 295)
                    Divider().overlay(palette.border)
                    EntryEditorContainerView(appState: appState, palette: palette)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    if appState.isInspectorVisible {
                        Divider().overlay(palette.border)
                        RightDrawerView(appState: appState, palette: palette)
                            .frame(width: 276)
                    }

                case .calendar:
                    CalendarGridView(appState: appState, palette: palette)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                case .onThisDay:
                    OnThisDayView(appState: appState, palette: palette)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                case .mediaGallery:
                    MediaGalleryView(appState: appState, palette: palette)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                case .map:
                    JournalMapView(appState: appState, palette: palette)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                case .insights:
                    InsightsDashboardView(appState: appState, palette: palette)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                case .promptBank:
                    PromptBankView(appState: appState, palette: palette)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .background(palette.canvasBackground)
    }
}
