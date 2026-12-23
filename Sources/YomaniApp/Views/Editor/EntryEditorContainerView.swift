import SwiftUI
import YomaniCore

public struct EntryEditorContainerView: View {
    @Bindable var appState: AppState
    let palette: YomaniPalette

    @State private var newTagInput: String = ""
    @State private var isAddingTag: Bool = false

    private var formattedHeaderDate: String {
        guard let entry = appState.selectedEntry else { return "" }
        let f = DateFormatter()
        f.dateFormat = "EEEE, MMMM d, yyyy"
        return f.string(from: entry.day.toDate())
    }

    public var body: some View {
        ZStack {
            VStack(spacing: 0) {
                if let entry = appState.selectedEntry {
                    // External Cloud Sync Conflict Banner (Non-Destructive)
                    if let conflict = appState.externalConflict, conflict.entryID == entry.id {
                        conflictBanner
                    }

                    // New Day Ready Banner (when user was reading an older entry or actively typing at rollover)
                    if let newDay = appState.pendingNewDayBannerDay, !appState.isFocusMode {
                        newDayBanner(for: newDay)
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }

                    // Guided Saturday Review Banner (on Saturdays in Primary Journal)
                    if appState.shouldShowSaturdayReviewBanner && !appState.isFocusMode {
                        saturdayReviewBanner
                    }

                    // Top Editorial Toolbar
                    topBar(for: entry)
                        .padding(.horizontal, 32)
                        .padding(.top, 16)
                        .padding(.bottom, 10)

                    // Centered Paper Column
                    VStack(alignment: .leading, spacing: 0) {
                        if !appState.isFocusMode && !appState.isLandingStripFolded && entry.day == appState.logicalToday {
                            TodayLandingStripView(appState: appState, entry: entry, palette: palette)
                                .padding(.top, 6)
                                .padding(.bottom, 18)
                                .transition(.opacity.combined(with: .move(edge: .top)))
                        }

                        // Editorial Title Field
                        TextField(
                            "Untitled entry…",
                            text: Binding(
                                get: { appState.selectedEntry?.title ?? "" },
                                set: { appState.updateSelectedEntryTitle($0) }
                            )
                        )
                        .textFieldStyle(.plain)
                        .font(.system(size: 28, weight: .semibold, design: .serif))
                        .foregroundStyle(palette.primaryText)
                        .padding(.top, appState.isLandingStripFolded || entry.day != appState.logicalToday ? 14 : 4)
                        .padding(.bottom, 10)

                        // Native AppKit Mixed RTL/LTR Markdown Editor
                        MarkdownTextView(
                            entryID: entry.id,
                            text: Binding(
                                get: { appState.selectedEntry?.body ?? "" },
                                set: { appState.updateSelectedEntryBody($0) }
                            ),
                            palette: palette,
                            fontFamily: appState.settings.fontFamily,
                            fontSize: appState.settings.fontSize,
                            lineSpacing: appState.settings.lineSpacing,
                            isSprintFlowActive: appState.isSprintFlowActive,
                            typewriterScrolling: appState.settings.typewriterScrolling,
                            placeholder: entry.day == appState.logicalToday
                                ? "Just start — or press Tab to write on today’s prompt…"
                                : "Start writing…",
                            focusRequestID: appState.editorFocusRequestID,
                            onAcceptPromptTab: entry.day == appState.logicalToday
                                ? { appState.insertPrompt(appState.activeDailyPrompt) }
                                : nil,
                            onImportMediaFile: { url in
                                appState.importMediaFile(from: url)
                            },
                            onPasteImageData: { data in
                                guard let current = appState.selectedEntry else { return nil }
                                return try? appState.vaultManager.importMediaData(data, fileExtension: "jpg", for: current.day)
                            }
                        )
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    .frame(maxWidth: effectiveEditorMaxWidth)
                    .padding(.horizontal, appState.settings.useFullWidthEditor ? 48 : 40)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        appState.editorFocusRequestID += 1
                    }

                    Divider().overlay(palette.border.opacity(0.75))

                    // Editorial Footer: Stepping-Stone 750w Progress, Sprint Flow, Moment Append, Tags & Opt-In AI
                    footerBar(for: entry)
                } else {
                    emptyCanvas
                }
            }
            .background(palette.canvasBackground)

            if let transition = appState.newDayTransition {
                NewDayPageTurnOverlay(transition: transition, palette: palette) {
                    appState.completeNewDayTransition()
                }
                .zIndex(10)
            }
        }
        .animation(.easeInOut(duration: 0.22), value: appState.pendingNewDayBannerDay)
    }

    private var effectiveEditorMaxWidth: CGFloat {
        if appState.settings.useFullWidthEditor {
            return .infinity
        }
        let configured = CGFloat(appState.settings.maxEditorWidth)
        return appState.isFocusMode ? max(configured, 880) : configured
    }

    private func topBar(for entry: JournalEntry) -> some View {
        let hasMetadata = entry.location != nil || entry.weather != nil || entry.music != nil

        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(formattedHeaderDate)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(palette.secondaryText)
                        .contentTransition(.numericText())
                    if let journal = appState.selectedEntryJournal {
                        HStack(spacing: 5) {
                            Circle()
                                .fill(Color(hex: journal.colorHex))
                                .frame(width: 6, height: 6)
                            Text(journal.name)
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(palette.mutedText)
                        }
                    }
                }

                // Auto-captured metadata summary strip (only rendered when metadata exists)
                if hasMetadata {
                    HStack(spacing: 8) {
                        if let loc = entry.location {
                            Text(loc.name)
                        }
                        if let weather = entry.weather {
                            if entry.location != nil { Text("·") }
                            Text("\(weather.condition) \(weather.formattedTemperature(useFahrenheit: appState.settings.useFahrenheit))")
                        }
                        if let music = entry.music {
                            if entry.location != nil || entry.weather != nil { Text("·") }
                            Text("\(music.title) — \(music.artist)")
                        }
                    }
                    .font(.system(size: 11))
                    .foregroundStyle(palette.mutedText)
                    .lineLimit(1)
                }
            }

            Spacer()

            // Quiet trigger to restore today's prompt when folded
            if !appState.isFocusMode && appState.isLandingStripFolded && entry.day == appState.logicalToday {
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        appState.isLandingStripFolded = false
                    }
                } label: {
                    Image(systemName: "text.quote")
                        .font(.system(size: 12.5))
                        .foregroundStyle(palette.mutedText)
                }
                .buttonStyle(.plain)
                .help("Show today's greeting & prompt")
            }

            // Quick Actions
            Button {
                appState.toggleStarred()
            } label: {
                Image(systemName: entry.starred ? "star.fill" : "star")
                    .font(.system(size: 13))
                    .foregroundStyle(entry.starred ? palette.warmGold : palette.mutedText)
            }
            .buttonStyle(.plain)
            .help("Star entry")

            Button {
                appState.togglePinned()
            } label: {
                Image(systemName: entry.pinned ? "pin.fill" : "pin")
                    .font(.system(size: 13))
                    .foregroundStyle(entry.pinned ? palette.accent : palette.mutedText)
            }
            .buttonStyle(.plain)
            .help("Pin entry to top of timeline")

            if appState.isFocusMode {
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        appState.settings.useFullWidthEditor.toggle()
                        appState.persistSettings()
                    }
                } label: {
                    Image(systemName: appState.settings.useFullWidthEditor ? "arrow.right.and.line.vertical.and.arrow.left" : "arrow.left.and.line.vertical.and.arrow.right")
                        .font(.system(size: 13))
                        .foregroundStyle(appState.settings.useFullWidthEditor ? palette.accent : palette.mutedText)
                }
                .buttonStyle(.plain)
                .help(appState.settings.useFullWidthEditor ? "Switch to Centered Paper Width" : "Expand to Full-Width Paper")
            }

            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    appState.isFocusMode.toggle()
                }
            } label: {
                Image(systemName: appState.isFocusMode ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                    .font(.system(size: 13))
                    .foregroundStyle(appState.isFocusMode ? palette.accent : palette.mutedText)
            }
            .buttonStyle(.plain)
            .help("Toggle Focus Mode (⇧⌘F)")

            if !appState.isFocusMode {
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        appState.isInspectorVisible.toggle()
                    }
                } label: {
                    Image(systemName: "sidebar.right")
                        .font(.system(size: 13.5))
                        .foregroundStyle(appState.isInspectorVisible ? palette.accent : palette.mutedText)
                }
                .buttonStyle(.plain)
                .help("Toggle Habits & Context Drawer (⌥⌘I)")
            }
        }
    }

    private func footerBar(for entry: JournalEntry) -> some View {
        let progress = appState.selectedEntryWordProgress

        return HStack(spacing: 16) {
            // Single clean 3-segment Stepping-Stone 750-Word Progress Indicator
            if entry.journalID == appState.primaryJournal.id {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 5) {
                        Text("\(progress.wordCount) / \(progress.goal)")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(progress.isComplete ? palette.successGreen : palette.secondaryText)
                        if progress.isComplete {
                            Image(systemName: "checkmark")
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(palette.successGreen)
                        }
                    }
                    HStack(spacing: 3) {
                        steppingSegment(filled: min(1.0, Double(progress.wordCount) / Double(progress.warmUpThreshold)), color: Color(hex: "#D49B3B"))
                        steppingSegment(filled: min(1.0, max(0, Double(progress.wordCount - progress.warmUpThreshold) / Double(max(1, progress.inFlowThreshold - progress.warmUpThreshold)))), color: Color(hex: "#D16A47"))
                        steppingSegment(filled: min(1.0, max(0, Double(progress.wordCount - progress.inFlowThreshold) / Double(max(1, progress.goal - progress.inFlowThreshold)))), color: palette.successGreen)
                    }
                    .frame(width: 96, height: 3)
                }
                .help("\(progress.steppingStone.label) — \(progress.steppingStone.subtitle)")
            } else {
                Text("\(entry.wordCount) words")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(palette.mutedText)
            }

            // Sprint Flow Live Timer Pill or Quick Launcher
            if appState.isSprintFlowActive {
                SprintFlowStatusPill(appState: appState, entryWordCount: entry.wordCount, palette: palette)
            } else {
                Menu {
                    Button("5-Minute Flow Sprint") { appState.startSprintFlow(minutes: 5) }
                    Button("10-Minute Flow Sprint") { appState.startSprintFlow(minutes: 10) }
                    Button("15-Minute Deep Sprint") { appState.startSprintFlow(minutes: 15) }
                } label: {
                    Label("Sprint", systemImage: "timer")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(palette.mutedText)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }

            // Append Timestamped Moment
            Button {
                appState.appendTimestampedMoment()
            } label: {
                Label("Moment", systemImage: "clock.badge.plus")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(palette.mutedText)
            }
            .buttonStyle(.plain)
            .help("Append timestamped section (⌘T)")

            // Templates Menu
            Menu {
                ForEach(appState.templates) { tpl in
                    Button(tpl.name) {
                        appState.applyTemplate(tpl)
                    }
                }
            } label: {
                Label("Template", systemImage: "doc.text")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(palette.mutedText)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()

            Spacer()

            // Tags Inline Strip + Quiet Reflect Trigger
            if !appState.isFocusMode {
                HStack(spacing: 6) {
                    ForEach(entry.tags.prefix(3), id: \.self) { tag in
                        HStack(spacing: 3) {
                            Text("#\(tag)")
                                .font(.system(size: 11))
                            Button {
                                appState.removeTag(tag)
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 8))
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(palette.surfaceBackground)
                        .foregroundStyle(palette.secondaryText)
                        .clipShape(Capsule())
                    }

                    if isAddingTag {
                        TextField("tag", text: $newTagInput)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 80)
                            .onSubmit {
                                appState.addTag(newTagInput)
                                newTagInput = ""
                                isAddingTag = false
                            }
                    } else {
                        Button {
                            isAddingTag = true
                        } label: {
                            Image(systemName: "tag")
                                .font(.system(size: 11.5))
                                .foregroundStyle(palette.mutedText)
                        }
                        .buttonStyle(.plain)
                        .help("Add tag")
                    }
                }

                // Opt-in BYO AI Reflect Button (quiet, borderless)
                Button {
                    appState.isAIReflectPresented = true
                } label: {
                    Label("Reflect", systemImage: "sparkles")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(palette.secondaryText)
                }
                .buttonStyle(.plain)
                .help("Strictly opt-in BYO-Key AI reflection")
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 10)
        .background(palette.canvasBackground)
    }

    private func steppingSegment(filled: Double, color: Color) -> some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(palette.border)
                if filled > 0 {
                    Capsule().fill(color).frame(width: geo.size.width * filled)
                }
            }
        }
    }

    private func newDayBanner(for day: LocalDay) -> some View {
        let formatted = day.toDate().formatted(.dateTime.weekday(.wide).month(.wide).day())
        return HStack(spacing: 10) {
            Image(systemName: "calendar")
                .foregroundStyle(palette.accent)
            Text("It’s \(formatted) — a fresh page is ready.")
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(palette.primaryText)
            Spacer()
            Button("Turn to Today") {
                appState.acceptNewDayBanner()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            .tint(palette.accent)

            Button {
                appState.dismissNewDayBanner()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(palette.mutedText)
                    .padding(4)
            }
            .buttonStyle(.plain)
            .help("Dismiss")
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 9)
        .background(palette.accent.opacity(0.10))
    }

    private var saturdayReviewBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "sparkles.rectangle.stack.fill")
                .foregroundStyle(palette.warmGold)
            Text("It's Saturday — take 3 minutes for your Guided Saturday Review.")
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(palette.primaryText)
            Spacer()
            Button("Start Saturday Review") {
                appState.isSaturdayReviewPresented = true
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            .tint(palette.accent)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 9)
        .background(palette.warmGold.opacity(0.14))
    }

    private var conflictBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(palette.warmGold)
            Text("This Markdown file changed on disk (iCloud / Google Drive / external editor).")
                .font(.system(size: 12, weight: .medium))
            Spacer()
            Button("Reload Disk") { appState.resolveConflictReload() }.controlSize(.small)
            Button("Append External") { appState.resolveConflictAppendDiskVersion() }.controlSize(.small)
            Button("Keep Mine") { appState.resolveConflictKeepMine() }.controlSize(.small)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(palette.warmGold.opacity(0.18))
    }

    private var emptyCanvas: some View {
        VStack(spacing: 14) {
            Spacer()
            Image(systemName: "book.pages")
                .font(.system(size: 38))
                .foregroundStyle(palette.mutedText)
            Text("Select a day or open today's page")
                .font(.system(size: 16, weight: .medium, design: .serif))
                .foregroundStyle(palette.secondaryText)
            Button("Write Today") {
                appState.openOrCreateTodayEntry()
            }
            .buttonStyle(.borderedProminent)
            .tint(palette.accent)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct SprintFlowStatusPill: View {
    @Bindable var appState: AppState
    let entryWordCount: Int
    let palette: YomaniPalette

    var body: some View {
        let mins = appState.sprintRemainingSeconds / 60
        let secs = appState.sprintRemainingSeconds % 60
        let added = max(0, entryWordCount - appState.sprintStartWordCount)
        HStack(spacing: 8) {
            Image(systemName: "flame.fill")
                .font(.system(size: 11))
                .foregroundStyle(palette.accent)
            Text(String(format: "%d:%02d (+%dw)", mins, secs, added))
                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(palette.primaryText)
            Button("Stop") {
                appState.finishSprintFlow(completedNaturally: false)
            }
            .font(.system(size: 11, weight: .semibold))
            .buttonStyle(.plain)
            .foregroundStyle(palette.accent)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 3)
        .background(palette.accent.opacity(0.14))
        .clipShape(Capsule())
    }
}
