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

            if appState.isPromptBrowserPresented {
                Color.black.opacity(0.28)
                    .ignoresSafeArea()
                    .onTapGesture { appState.isPromptBrowserPresented = false }
                PromptSpreadOverlayView(appState: appState, palette: palette)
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
        .animation(.easeInOut(duration: 0.2), value: appState.isFocusMode)
        .animation(.easeInOut(duration: 0.2), value: appState.isCommandPalettePresented)
        .animation(.easeInOut(duration: 0.2), value: appState.isPromptBrowserPresented)
        .animation(.easeInOut(duration: 0.2), value: appState.toastMessage)
        .onChange(of: appState.lockManager.isLocked) { _, isLocked in
            if isLocked {
                appState.isCommandPalettePresented = false
                appState.isPromptBrowserPresented = false
                appState.isSaturdayReviewPresented = false
                appState.isHabitManagerPresented = false
                appState.isAIReflectPresented = false
                appState.isGoogleCalendarSheetPresented = false
                appState.isUpdateSheetPresented = false
                appState.isNewJournalPresented = false
                appState.closeSealPageOverlay()
            } else {
                appState.checkForDayRollover()
            }
        }
        .onChange(of: appState.isCommandPalettePresented) { _, presented in
            if presented { appState.isPromptBrowserPresented = false }
        }
        .onChange(of: appState.isPromptBrowserPresented) { _, presented in
            if presented { appState.isCommandPalettePresented = false }
        }
    }

    @ViewBuilder
    private var mainWorkspace: some View {
        HStack(spacing: 0) {
            if !appState.isFocusMode {
                SidebarView(appState: appState, palette: palette)
                    .frame(width: 212)
                Divider().overlay(palette.border.opacity(0.75))
            }

            if appState.isFocusMode {
                EntryEditorContainerView(appState: appState, palette: palette)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                switch appState.selectedDestination {
                case .timeline:
                    MiddleColumnView(appState: appState, palette: palette)
                        .frame(width: 272)
                    Divider().overlay(palette.border.opacity(0.75))
                    EntryEditorContainerView(appState: appState, palette: palette)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    if appState.isInspectorVisible {
                        Divider().overlay(palette.border.opacity(0.75))
                        RightDrawerView(appState: appState, palette: palette)
                            .frame(width: 272)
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
