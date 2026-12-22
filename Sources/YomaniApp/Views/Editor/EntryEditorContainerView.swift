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
        VStack(spacing: 0) {
            if let entry = appState.selectedEntry {
                // External Cloud Sync Conflict Banner (Non-Destructive)
                if let conflict = appState.externalConflict, conflict.entryID == entry.id {
                    conflictBanner
                }

                // Guided Saturday Review Banner (on Saturdays in Primary Journal)
                if appState.shouldShowSaturdayReviewBanner && !appState.isFocusMode {
                    saturdayReviewBanner
                }

                // Top Editorial Toolbar
                topBar(for: entry)
                    .padding(.horizontal, 24)
                    .padding(.top, 12)
                    .padding(.bottom, 8)

                // Centered Paper Column
                VStack(spacing: 0) {
                    if !appState.isFocusMode {
                        if !appState.isLandingStripFolded && entry.day == appState.logicalToday {
                            TodayLandingStripView(appState: appState, entry: entry, palette: palette)
                                .padding(.bottom, 12)
                                .transition(.opacity.combined(with: .move(edge: .top)))
                        } else if entry.day == appState.logicalToday {
                            HStack {
                                Button {
                                    withAnimation(.easeInOut(duration: 0.2)) {
                                        appState.isLandingStripFolded = false
                                    }
                                } label: {
                                    Label("Show Today's Check-In & Prompt", systemImage: "chevron.down")
                                        .font(.system(size: 11, weight: .medium))
                                        .foregroundStyle(palette.mutedText)
                                }
                                .buttonStyle(.plain)
                                Spacer()
                            }
                            .padding(.bottom, 6)
                        }
                    }

                    // Editorial Title Field
                    TextField(
                        "Entry title (optional)…",
                        text: Binding(
                            get: { appState.selectedEntry?.title ?? "" },
                            set: { appState.updateSelectedEntryTitle($0) }
                        )
                    )
                    .textFieldStyle(.plain)
                    .font(.system(size: 24, weight: .semibold, design: .serif))
                    .foregroundStyle(palette.primaryText)
                    .padding(.bottom, 6)

                    // Native AppKit Mixed RTL/LTR Markdown Editor
                    MarkdownTextView(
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
                .frame(maxWidth: CGFloat(appState.settings.maxEditorWidth))
                .padding(.horizontal, 28)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                Divider().overlay(palette.border)

                // Editorial Footer: 3 Stepping-Stone 750w Ring, Sprint Flow, Moment Append, Tags & Opt-In AI
                footerBar(for: entry)
            } else {
                emptyCanvas
            }
        }
        .background(palette.canvasBackground)
    }

    private func topBar(for entry: JournalEntry) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(formattedHeaderDate)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(palette.primaryText)
                    if let journal = appState.selectedEntryJournal {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(Color(hex: journal.colorHex))
                                .frame(width: 7, height: 7)
                            Text(journal.name)
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(palette.secondaryText)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(palette.surfaceBackground)
                        .clipShape(Capsule())
                    }
                }

                // Auto-captured metadata summary strip
                HStack(spacing: 10) {
                    if let loc = entry.location {
                        Label(loc.name, systemImage: "mappin.and.ellipse")
                    }
                    if let weather = entry.weather {
                        Label(
                            "\(weather.condition) \(weather.formattedTemperature(useFahrenheit: appState.settings.useFahrenheit))",
                            systemImage: weather.symbol
                        )
                    }
                    if let music = entry.music {
                        Label("\(music.title) — \(music.artist)", systemImage: "music.note")
                    }
                }
                .font(.system(size: 11))
                .foregroundStyle(palette.mutedText)
                .lineLimit(1)
            }

            Spacer()

            // Quick Actions
            Button {
                appState.toggleStarred()
            } label: {
                Image(systemName: entry.starred ? "star.fill" : "star")
                    .foregroundStyle(entry.starred ? palette.warmGold : palette.mutedText)
            }
            .buttonStyle(.plain)
            .help("Star entry")

            Button {
                appState.togglePinned()
            } label: {
                Image(systemName: entry.pinned ? "pin.fill" : "pin")
                    .foregroundStyle(entry.pinned ? palette.accent : palette.mutedText)
            }
            .buttonStyle(.plain)
            .help("Pin entry to top of timeline")

            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    appState.isFocusMode.toggle()
                }
            } label: {
                Image(systemName: appState.isFocusMode ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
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
                        .foregroundStyle(appState.isInspectorVisible ? palette.accent : palette.mutedText)
                }
                .buttonStyle(.plain)
                .help("Toggle Habits & Context Drawer (⌥⌘I)")
            }
        }
    }

    private func footerBar(for entry: JournalEntry) -> some View {
        let progress = appState.selectedEntryWordProgress
        let stoneColor = Color(hex: progress.steppingStone.accentHex)

        return HStack(spacing: 12) {
            // 3 Stepping-Stone 750-Word Progress Indicator
            if entry.journalID == appState.primaryJournal.id {
                HStack(spacing: 8) {
                    ZStack {
                        Circle()
                            .stroke(palette.border, lineWidth: 3)
                        Circle()
                            .trim(from: 0, to: progress.fraction)
                            .stroke(stoneColor, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                    }
                    .frame(width: 20, height: 20)

                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 5) {
                            Text("\(progress.wordCount) / \(progress.goal) words")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(progress.isComplete ? palette.successGreen : palette.primaryText)
                            Text("• \(progress.steppingStone.label)")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(stoneColor)
                        }
                        // 3-segment stepping-stone mini bar (250 / 500 / 750)
                        HStack(spacing: 3) {
                            steppingSegment(filled: min(1.0, Double(progress.wordCount) / Double(progress.warmUpThreshold)), color: Color(hex: "#D49B3B"))
                            steppingSegment(filled: min(1.0, max(0, Double(progress.wordCount - progress.warmUpThreshold) / Double(max(1, progress.inFlowThreshold - progress.warmUpThreshold)))), color: Color(hex: "#D16A47"))
                            steppingSegment(filled: min(1.0, max(0, Double(progress.wordCount - progress.inFlowThreshold) / Double(max(1, progress.goal - progress.inFlowThreshold)))), color: palette.successGreen)
                        }
                        .frame(width: 120, height: 3.5)
                    }
                }
                .help(progress.steppingStone.subtitle)
            } else {
                Text("\(entry.wordCount) words")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(palette.secondaryText)
            }

            // Sprint Flow Live Timer Pill or Quick Launcher
            if appState.isSprintFlowActive {
                let mins = appState.sprintRemainingSeconds / 60
                let secs = appState.sprintRemainingSeconds % 60
                let added = max(0, entry.wordCount - appState.sprintStartWordCount)
                HStack(spacing: 8) {
                    Image(systemName: "flame.fill")
                        .foregroundStyle(palette.accent)
                    Text(String(format: "%d:%02d  (+%dw)", mins, secs, added))
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        .foregroundStyle(palette.primaryText)
                    Button("Stop") {
                        appState.finishSprintFlow(completedNaturally: false)
                    }
                    .font(.system(size: 11, weight: .semibold))
                    .buttonStyle(.plain)
                    .foregroundStyle(palette.accent)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(palette.accent.opacity(0.14))
                .clipShape(Capsule())
            } else {
                Menu {
                    Button("5-Minute Flow Sprint") { appState.startSprintFlow(minutes: 5) }
                    Button("10-Minute Flow Sprint") { appState.startSprintFlow(minutes: 10) }
                    Button("15-Minute Deep Sprint") { appState.startSprintFlow(minutes: 15) }
                } label: {
                    Label("Sprint", systemImage: "timer")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(palette.secondaryText)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }

            Divider().frame(height: 16)

            // Append Timestamped Moment
            Button {
                appState.appendTimestampedMoment()
            } label: {
                Label("+ Moment", systemImage: "clock.badge.plus")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(palette.secondaryText)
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
                Label("Template", systemImage: "doc.text.magnifyingglass")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(palette.secondaryText)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()

            Spacer()

            // Tags Inline Strip
            if !appState.isFocusMode {
                HStack(spacing: 5) {
                    ForEach(entry.tags.prefix(4), id: \.self) { tag in
                        HStack(spacing: 3) {
                            Text("#\(tag)")
                                .font(.system(size: 11))
                            Button {
                                appState.removeTag(tag)
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 8.5))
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

                // Opt-in BYO AI Reflect Button
                Button {
                    appState.isAIReflectPresented = true
                } label: {
                    Label("Reflect", systemImage: "sparkles")
                        .font(.system(size: 11.5, weight: .medium))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(palette.surfaceBackground)
                        .foregroundStyle(palette.primaryText)
                        .clipShape(Capsule())
                        .overlay(Capsule().stroke(palette.border, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .help("Strictly opt-in BYO-Key AI reflection")
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 9)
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
