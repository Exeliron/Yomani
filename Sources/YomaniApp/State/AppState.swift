import Foundation
import SwiftUI
import AppKit
import Observation
import YomaniCore

public enum NavigationDestination: String, CaseIterable, Identifiable, Hashable, Sendable {
    case timeline = "Timeline"
    case calendar = "Calendar"
    case onThisDay = "On This Day"
    case mediaGallery = "Media Gallery"
    case map = "Map"
    case insights = "Insights"
    case promptBank = "Prompt Bank"

    public var id: String { rawValue }

    public var iconName: String {
        switch self {
        case .timeline: return "list.bullet.below.rectangle"
        case .calendar: return "calendar"
        case .onThisDay: return "clock.arrow.circlepath"
        case .mediaGallery: return "photo.on.rectangle.angled"
        case .map: return "map"
        case .insights: return "chart.xyaxis.line"
        case .promptBank: return "lightbulb"
        }
    }
}

public struct ExternalConflictState: Identifiable, Sendable {
    public let id = UUID()
    public let entryID: String
    public let diskEntry: JournalEntry
}

public struct NewDayTransitionState: Identifiable, Equatable, Sendable {
    public let id = UUID()
    public let fromDay: LocalDay
    public let toDay: LocalDay
}

/// Central @Observable application state coordinating VaultManager, SQLite FTS5 index,
/// editor autosave, 750-word milestones, Sprint Flow timer, Habits, Saturday Review, and BYO AI.
@MainActor
@Observable
public final class AppState {
    private static let settingsDefaultsKey = "com.yomani.appSettings"

    // MARK: - Core Services
    public let vaultManager = VaultManager()
    public let promptEngine = PromptAndTemplateEngine()
    public let locationService = LocationMetadataService()
    public let contextService = ContextDrawerService()
    public let notificationManager = NotificationManager()
    public let lockManager = AppLockManager()
    private var indexStore: SQLiteIndexStore?

    // MARK: - Vault & Data State
    public var hasVault: Bool = false
    public var vaultDisplayPath: String = ""
    public var settings: AppSettings = AppSettings()
    public var journals: [JournalDefinition] = JournalDefinition.defaultJournals
    public var habits: [HabitDefinition] = HabitDefinition.starterHabits
    public var templates: [JournalTemplate] = JournalTemplate.starterTemplates
    public var promptState: PromptUserState = PromptUserState()
    public var entries: [JournalEntry] = []

    // MARK: - Navigation & Selection
    public var selectedDestination: NavigationDestination = .timeline
    public var selectedJournalFilterID: String? = nil // nil = All Journals
    public var selectedEntryID: String? = nil
    public var focusedMapLocationEntryID: String? = nil
    public var searchFilter: SearchFilter = SearchFilter()
    public var searchHits: [SearchHit] = []

    // MARK: - Day Rollover & Fresh Sheet State
    public private(set) var currentLogicalDay: LocalDay = LocalDay.logicalToday()
    public var newDayTransition: NewDayTransitionState? = nil
    public var pendingNewDayBannerDay: LocalDay? = nil

    // MARK: - UI Chrome & Modes
    public var isFocusMode: Bool = false
    public var isInspectorVisible: Bool = false
    public var isLandingStripFolded: Bool = false
    public var isCommandPalettePresented: Bool = false
    public var isPromptBrowserPresented: Bool = false
    public var isSaturdayReviewPresented: Bool = false
    public var isHabitManagerPresented: Bool = false
    public var isAIReflectPresented: Bool = false
    public var isGoogleCalendarSheetPresented: Bool = false
    public var isUpdateSheetPresented: Bool = false
    public var isNewJournalPresented: Bool = false
    public var externalConflict: ExternalConflictState? = nil
    public var toastMessage: String? = nil

    // MARK: - Self-Updater State
    public var availableUpdate: AppReleaseInfo? = nil
    public var isCheckingForUpdates: Bool = false
    public var isInstallingUpdate: Bool = false
    public var updateProgressText: String = ""
    public var updateErrorMessage: String? = nil

    // MARK: - Today's Context Drawer State
    public var contextEvents: [CalendarContextItem] = []
    public var contextPhotos: [PhotoContextItem] = []
    public var isLoadingContext: Bool = false
    public var isLoadingCalendars: Bool = false

    // MARK: - Prompt of the Day
    public var activeDailyPrompt: DiaryPrompt
    public var editorFocusRequestID: Int = 0
    public var isShowingTomorrowOpener: Bool {
        activeDailyPrompt.id.hasPrefix("tomorrow-opener-")
    }

    // MARK: - Sprint Flow Mode (5-min / 10-min Timed Freewrite)
    public var isSprintFlowActive: Bool = false
    public var sprintDurationSeconds: Int = 300
    public var sprintRemainingSeconds: Int = 300
    public var sprintStartWordCount: Int = 0
    public var sprintCompletedSummary: String? = nil
    private var sprintTimer: Timer?

    // MARK: - Autosave, Day Rollover & Active Writing Timer
    private var autosaveTask: Task<Void, Never>?
    private var isSelectedEntryDirty: Bool = false
    private var writingSecondsTimer: Timer?
    private var lastSavedDiskMTime: [String: Date] = [:]
    private var hasPlayedGoalChimeToday: Bool = false
    private var lastEditActivityAt: Date = .distantPast
    private var dayBoundaryTimer: Timer?
    private var dayRolloverObservers: [NSObjectProtocol] = []

    public init() {
        self.activeDailyPrompt = promptEngine.promptOfTheDay(for: LocalDay.logicalToday(), state: PromptUserState())
        loadSettings()
        self.currentLogicalDay = LocalDay.logicalToday(cutoffHour: settings.endOfDayCutoffHour)
        self.activeDailyPrompt = promptEngine.promptOfTheDay(for: currentLogicalDay, state: PromptUserState())
        self.indexStore = try? SQLiteIndexStore()

        notificationManager.onMarkHabitDoneFromNotification = { [weak self] habitID in
            Task { @MainActor in
                self?.toggleHabit(habitID: habitID, on: self?.logicalToday ?? LocalDay.logicalToday(), forceValue: true)
            }
        }
        notificationManager.onOpenTodayFromNotification = { [weak self] in
            Task { @MainActor in
                self?.openOrCreateTodayEntry()
            }
        }

        if let savedURL = vaultManager.restoreSavedVault() {
            finishVaultBootstrap(url: savedURL)
        }

        startDayRolloverMonitoring()
    }

    // MARK: - Computed Helpers

    public var logicalToday: LocalDay {
        currentLogicalDay
    }

    public var primaryJournal: JournalDefinition {
        journals.first(where: \.isPrimary) ?? journals.first ?? JournalDefinition.defaultJournals[0]
    }

    public var selectedEntry: JournalEntry? {
        guard let id = selectedEntryID else { return nil }
        return entries.first(where: { $0.id == id })
    }

    public var selectedEntryJournal: JournalDefinition? {
        guard let entry = selectedEntry else { return nil }
        return journals.first(where: { $0.id == entry.journalID })
    }

    public var isSelectedEntryInPrimaryJournal: Bool {
        selectedEntry?.journalID == primaryJournal.id
    }

    public var todayPrimaryEntry: JournalEntry? {
        entries.first(where: { $0.journalID == primaryJournal.id && $0.day == logicalToday })
    }

    public var todayPrimaryWordProgress: WordGoalProgress {
        let words = todayPrimaryEntry?.wordCount ?? 0
        return WordCountEngine.progress(wordCount: words, goal: settings.dailyWordGoal)
    }

    public var selectedEntryWordProgress: WordGoalProgress {
        let words = selectedEntry?.wordCount ?? 0
        let goal = selectedEntry?.wordGoal ?? settings.dailyWordGoal
        return WordCountEngine.progress(wordCount: words, goal: goal)
    }

    public var shouldShowSaturdayReviewBanner: Bool {
        guard let entry = selectedEntry,
              entry.journalID == primaryJournal.id,
              !entry.saturdayReviewCompleted else { return false }
        return SaturdayReviewEngine.isReviewDay(entry.day, reviewWeekday: settings.weeklyReviewWeekday)
    }

    public var onThisDayEntries: [JournalEntry] {
        let today = logicalToday
        return entries
            .filter { $0.day.monthDayKey == today.monthDayKey && $0.day.year < today.year }
            .sorted { $0.day > $1.day }
    }

    public var allTagCounts: [(String, Int)] {
        var counts: [String: Int] = [:]
        for entry in entries {
            for tag in entry.tags {
                counts[tag, default: 0] += 1
            }
        }
        return counts.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }
    }

    public var filteredEntries: [JournalEntry] {
        let hitIDs: Set<String>? = searchFilter.query.trimmingCharacters(in: .whitespaces).isEmpty
            ? nil
            : Set(searchHits.map(\.id))

        return entries.filter { entry in
            if let jFilter = selectedJournalFilterID, entry.journalID != jFilter {
                return false
            }
            if let hitIDs, !hitIDs.contains(entry.id) {
                // Fallback substring check if index not yet caught up.
                let q = searchFilter.query.lowercased()
                let matchesLocal = entry.displayTitle.lowercased().contains(q) ||
                    entry.body.lowercased().contains(q) ||
                    entry.tags.contains(where: { $0.lowercased().contains(q) })
                if !matchesLocal { return false }
            }
            if let tag = searchFilter.tag, !entry.tags.contains(tag) {
                return false
            }
            if searchFilter.starredOnly && !entry.starred { return false }
            if searchFilter.goalMetOnly && !entry.wordGoalMet { return false }
            if searchFilter.hasMediaOnly && entry.referencedMediaRelativePaths.isEmpty { return false }
            if let minMood = searchFilter.minimumMood, (entry.mood?.score ?? 0) < minMood { return false }
            if let weather = searchFilter.weatherCondition, entry.weather?.condition != weather { return false }
            if let start = searchFilter.startDay, entry.day < start { return false }
            if let end = searchFilter.endDay, entry.day > end { return false }
            return true
        }.sorted { lhs, rhs in
            if lhs.pinned != rhs.pinned { return lhs.pinned }
            if lhs.day != rhs.day { return lhs.day > rhs.day }
            return lhs.updatedAt > rhs.updatedAt
        }
    }

    public var allMediaItems: [EntryMediaItem] {
        var items: [EntryMediaItem] = []
        for entry in entries {
            if let jFilter = selectedJournalFilterID, entry.journalID != jFilter { continue }
            for rel in entry.referencedMediaRelativePaths {
                if let url = vaultManager.resolveMediaURL(relativePath: rel, fromEntryRelativePath: entry.relativePath) {
                    items.append(EntryMediaItem(
                        entryID: entry.id,
                        journalID: entry.journalID,
                        day: entry.day,
                        fileURL: url,
                        relativePath: rel
                    ))
                }
            }
        }
        return items
    }

    public var insightsSnapshot: InsightsSnapshot {
        StreakAndInsightsEngine.buildSnapshot(
            allEntries: entries,
            primaryJournalID: primaryJournal.id,
            habits: habits,
            forgivingRestDaysPerWeek: settings.forgivingRestDaysPerWeek,
            today: logicalToday
        )
    }

    // MARK: - Vault Setup & Reloading

    public func selectVaultFolder(_ url: URL) {
        do {
            try vaultManager.setVaultURL(url, persistBookmark: true)
            finishVaultBootstrap(url: url)
        } catch {
            showToast("Could not open vault: \(error.localizedDescription)")
        }
    }

    private func finishVaultBootstrap(url: URL) {
        self.hasVault = true
        self.vaultDisplayPath = url.path
        self.journals = vaultManager.loadJournals()
        self.habits = vaultManager.loadHabits()
        self.templates = vaultManager.loadTemplates()
        self.promptState = vaultManager.loadPromptState()

        reloadEntriesFromVault()
        refreshActiveDailyPrompt()
        openOrCreateTodayEntry(focusPrimary: true)

        lockManager.configure(settings: settings)
        if settings.appLockEnabled {
            lockManager.lockImmediately()
        }

        Task {
            _ = await notificationManager.requestPermission()
            notificationManager.syncHabitReminders(habits: habits)
            refreshEveningNudge()
            if settings.autoCheckForUpdates {
                await checkForUpdates(silent: true)
            }
        }

        vaultManager.startWatching { [weak self] in
            Task { @MainActor in
                self?.handleExternalVaultChange()
            }
        }
    }

    public func reloadEntriesFromVault() {
        let scanned = vaultManager.scanAllEntries(journals: journals, defaultWordGoal: settings.dailyWordGoal)
        self.entries = scanned
        for entry in scanned {
            if let mtime = vaultManager.fileModificationDate(for: entry.relativePath) {
                lastSavedDiskMTime[entry.id] = mtime
            }
        }
        indexStore?.rebuild(from: scanned)
        runSearch()
    }

    private func handleExternalVaultChange() {
        guard hasVault else { return }
        if isSelectedEntryDirty {
            return
        }
        if let active = selectedEntry,
           let journal = journals.first(where: { $0.id == active.journalID }),
           let diskMTime = vaultManager.fileModificationDate(for: active.relativePath),
           let knownMTime = lastSavedDiskMTime[active.id],
           diskMTime.timeIntervalSince(knownMTime) > 1.5,
           let fileURL = try? vaultManager.entryURL(journal: journal, day: active.day),
           let diskEntry = try? vaultManager.loadEntry(at: fileURL, journal: journal, defaultWordGoal: settings.dailyWordGoal),
           diskEntry.body != active.body {
            externalConflict = ExternalConflictState(entryID: active.id, diskEntry: diskEntry)
            return
        }
        reloadEntriesFromVault()
    }

    public func resolveConflictReload() {
        guard let conflict = externalConflict else { return }
        autosaveTask?.cancel()
        autosaveTask = nil
        isSelectedEntryDirty = false
        replaceEntryInMemory(conflict.diskEntry)
        if let mtime = vaultManager.fileModificationDate(for: conflict.diskEntry.relativePath) {
            lastSavedDiskMTime[conflict.diskEntry.id] = mtime
        }
        externalConflict = nil
    }

    public func resolveConflictKeepMine() {
        externalConflict = nil
        isSelectedEntryDirty = true
        saveSelectedEntryNow()
    }

    public func resolveConflictAppendDiskVersion() {
        guard let conflict = externalConflict, var active = selectedEntry else { return }
        let divider = "\n\n### Synced External Edit\n"
        active.body += divider + conflict.diskEntry.body
        replaceEntryInMemory(active)
        externalConflict = nil
        isSelectedEntryDirty = true
        saveSelectedEntryNow()
    }

    // MARK: - Day Rollover & Fresh Sheet Transition

    private func startDayRolloverMonitoring() {
        let defaultCenter = NotificationCenter.default
        let workspaceCenter = NSWorkspace.shared.notificationCenter

        dayRolloverObservers.append(
            defaultCenter.addObserver(
                forName: NSApplication.didBecomeActiveNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    self?.checkForDayRollover()
                }
            }
        )

        dayRolloverObservers.append(
            defaultCenter.addObserver(
                forName: .NSCalendarDayChanged,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    self?.checkForDayRollover()
                }
            }
        )

        dayRolloverObservers.append(
            workspaceCenter.addObserver(
                forName: NSWorkspace.didWakeNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    self?.checkForDayRollover()
                }
            }
        )

        scheduleNextDayBoundaryTimer()
    }

    private func scheduleNextDayBoundaryTimer() {
        dayBoundaryTimer?.invalidate()
        let nextBoundary = LocalDay.nextLogicalDayBoundary(cutoffHour: settings.endOfDayCutoffHour)
        let interval = max(1.0, nextBoundary.timeIntervalSinceNow)
        dayBoundaryTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: false) { [weak self] _ in
            Task { @MainActor in
                self?.checkForDayRollover()
            }
        }
    }

    /// Checks whether the logical journal day has advanced (respecting `endOfDayCutoffHour`).
    /// If the app is currently hidden or locked, defers the rollover so the user actually sees
    /// the Fresh Sheet + Calendar Flip transition when they return to Yomani.
    public func checkForDayRollover() {
        scheduleNextDayBoundaryTimer()

        let computedToday = LocalDay.logicalToday(cutoffHour: settings.endOfDayCutoffHour)
        guard computedToday != currentLogicalDay else { return }

        guard hasVault else {
            currentLogicalDay = computedToday
            return
        }

        // Wait until Yomani is visible and unlocked so the page-turn transition happens in front of the user.
        if !NSApplication.shared.isActive || lockManager.isLocked {
            return
        }

        let previousDay = currentLogicalDay
        currentLogicalDay = computedToday
        hasPlayedGoalChimeToday = false

        refreshActiveDailyPrompt()
        refreshEveningNudge()

        let wasOnPreviousDay = selectedEntry?.day == previousDay
        let isActivelyTyping = Date().timeIntervalSince(lastEditActivityAt) < 45
        let shouldAutoTurn =
            selectedDestination == .timeline &&
            !isSprintFlowActive &&
            !isActivelyTyping &&
            (wasOnPreviousDay || selectedEntry == nil)

        if shouldAutoTurn {
            transitionToNewDay(from: previousDay, to: computedToday)
        } else if selectedEntry?.day != computedToday {
            pendingNewDayBannerDay = computedToday
        }
    }

    public func transitionToNewDay(from fromDay: LocalDay, to toDay: LocalDay) {
        pendingNewDayBannerDay = nil
        openOrCreateEntry(on: toDay, in: primaryJournal)
        if selectedEntry?.wordCount == 0 {
            isLandingStripFolded = false
        }
        newDayTransition = NewDayTransitionState(fromDay: fromDay, toDay: toDay)
    }

    public func acceptNewDayBanner() {
        guard let targetDay = pendingNewDayBannerDay else { return }
        let fromDay = selectedEntry?.day ?? targetDay.adding(days: -1)
        transitionToNewDay(from: fromDay, to: targetDay)
    }

    public func dismissNewDayBanner() {
        pendingNewDayBannerDay = nil
    }

    public func completeNewDayTransition() {
        newDayTransition = nil
        editorFocusRequestID += 1
    }

    // MARK: - Entry Navigation & Creation

    public func openOrCreateTodayEntry(focusPrimary: Bool = false) {
        let computedToday = LocalDay.logicalToday(cutoffHour: settings.endOfDayCutoffHour)
        if computedToday != currentLogicalDay {
            currentLogicalDay = computedToday
            hasPlayedGoalChimeToday = false
            refreshActiveDailyPrompt()
            refreshEveningNudge()
        }
        pendingNewDayBannerDay = nil

        let targetJournal: JournalDefinition
        if focusPrimary {
            targetJournal = primaryJournal
        } else if let filterID = selectedJournalFilterID,
                  let found = journals.first(where: { $0.id == filterID }) {
            targetJournal = found
        } else {
            targetJournal = primaryJournal
        }
        openOrCreateEntry(on: logicalToday, in: targetJournal)
    }

    public func openOrCreateEntry(on day: LocalDay, in journal: JournalDefinition) {
        saveSelectedEntryNow()
        if let existing = entries.first(where: { $0.day == day && $0.journalID == journal.id }) {
            selectedEntryID = existing.id
            isLandingStripFolded = existing.wordCount > 0
            selectedDestination = .timeline
            refreshContextForSelectedEntry()
            editorFocusRequestID += 1
            return
        }

        var initialBody = ""
        let weekday = day.weekday()
        if let tplID = journal.weekdayTemplates[weekday],
           let tpl = templates.first(where: { $0.id == tplID }) {
            let ctx = TemplateContext(
                day: day,
                useFahrenheit: settings.useFahrenheit,
                calendarEvents: contextEvents.map(\.markdownLine),
                randomPrompt: activeDailyPrompt.text
            )
            initialBody = promptEngine.renderTemplate(tpl, context: ctx)
        }

        let newEntry = JournalEntry(
            day: day,
            journalID: journal.id,
            body: initialBody,
            wordCount: WordCountEngine.countWords(in: initialBody),
            wordGoal: settings.dailyWordGoal,
            relativePath: vaultManager.entryRelativePath(journal: journal, day: day)
        )
        entries.insert(newEntry, at: 0)
        selectedEntryID = newEntry.id
        isLandingStripFolded = !initialBody.isEmpty
        selectedDestination = .timeline
        saveEntry(newEntry)
        refreshContextForSelectedEntry()
        editorFocusRequestID += 1

        // Auto-capture metadata on today's fresh entry.
        if day == logicalToday {
            Task {
                await captureMetadataForEntry(entryID: newEntry.id)
            }
        }
    }

    public func selectEntry(_ entry: JournalEntry) {
        saveSelectedEntryNow()
        selectedEntryID = entry.id
        isLandingStripFolded = entry.wordCount > 0
        refreshContextForSelectedEntry()
    }

    // MARK: - Editing, Autosave, Timestamped Append & Metadata

    public func updateSelectedEntryBody(_ newBody: String) {
        guard var entry = selectedEntry else { return }
        let oldGoalMet = entry.wordGoalMet
        entry.body = newBody
        entry.wordCount = WordCountEngine.countWords(in: newBody)
        entry.wordGoalMet = entry.wordCount >= entry.wordGoal
        isSelectedEntryDirty = true
        lastEditActivityAt = Date()
        replaceEntryInMemory(entry)

        if !newBody.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isLandingStripFolded {
            withAnimation(.easeInOut(duration: 0.25)) {
                isLandingStripFolded = true
            }
        }

        // Tactile chime when crossing 750 words for the first time today on Primary Journal.
        if entry.journalID == primaryJournal.id && entry.day == logicalToday && entry.wordGoalMet && !oldGoalMet {
            if settings.playMilestoneChime && !hasPlayedGoalChimeToday {
                hasPlayedGoalChimeToday = true
                NSSound(named: "Glass")?.play()
            }
            showToast("750 words complete — full page sealed!")
        }

        lockManager.registerUserActivity()
        scheduleDebouncedAutosave()
    }

    public func updateSelectedEntryTitle(_ newTitle: String) {
        guard var entry = selectedEntry else { return }
        entry.title = newTitle
        isSelectedEntryDirty = true
        lastEditActivityAt = Date()
        replaceEntryInMemory(entry)
        scheduleDebouncedAutosave()
    }

    public func appendTimestampedMoment() {
        guard var entry = selectedEntry else {
            openOrCreateTodayEntry()
            return
        }
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        let stamp = formatter.string(from: Date())
        let prefix = entry.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "" : "\n\n"
        entry.body += "\(prefix)### \(stamp)\n"
        replaceEntryInMemory(entry)
        isLandingStripFolded = true
        saveEntry(entry)
    }

    public func appendTextToSelectedEntry(_ snippet: String) {
        guard var entry = selectedEntry else { return }
        let prefix = entry.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "" : "\n\n"
        entry.body += prefix + snippet
        entry.wordCount = WordCountEngine.countWords(in: entry.body)
        entry.wordGoalMet = entry.wordCount >= entry.wordGoal
        replaceEntryInMemory(entry)
        isLandingStripFolded = true
        saveEntry(entry)
    }

    public func toggleStarred() {
        guard var entry = selectedEntry else { return }
        entry.starred.toggle()
        replaceEntryInMemory(entry)
        saveEntry(entry)
    }

    public func togglePinned() {
        guard var entry = selectedEntry else { return }
        entry.pinned.toggle()
        replaceEntryInMemory(entry)
        saveEntry(entry)
    }

    public func addTag(_ rawTag: String) {
        guard var entry = selectedEntry else { return }
        let cleaned = rawTag.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "# \n\t"))
        guard !cleaned.isEmpty, !entry.tags.contains(cleaned) else { return }
        entry.tags.append(cleaned)
        replaceEntryInMemory(entry)
        saveEntry(entry)
    }

    public func removeTag(_ tag: String) {
        guard var entry = selectedEntry else { return }
        entry.tags.removeAll { $0 == tag }
        replaceEntryInMemory(entry)
        saveEntry(entry)
    }

    public func setMood(score: Int, labels: [String]? = nil) {
        guard var entry = selectedEntry else { return }
        let existingLabels = labels ?? entry.mood?.labels ?? []
        entry.mood = MoodCheckIn(score: score, labels: existingLabels)
        replaceEntryInMemory(entry)
        saveEntry(entry)

        // Quietly soften today's prompt if the user hasn't started writing yet and landed low.
        if entry.day == logicalToday,
           entry.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           !isShowingTomorrowOpener,
           score <= 2 {
            refreshActiveDailyPrompt(forMood: score)
        }
    }

    public func toggleMoodLabel(_ label: String) {
        guard var entry = selectedEntry else { return }
        var mood = entry.mood ?? MoodCheckIn(score: 3, labels: [])
        if mood.labels.contains(label) {
            mood.labels.removeAll { $0 == label }
        } else {
            mood.labels.append(label)
        }
        entry.mood = mood
        replaceEntryInMemory(entry)
        saveEntry(entry)
    }

    public func setDailyProperty(key: String, value: Double?) {
        guard var entry = selectedEntry else { return }
        if let value {
            entry.properties[key] = value
        } else {
            entry.properties.removeValue(forKey: key)
        }
        replaceEntryInMemory(entry)
        saveEntry(entry)
    }

    public func importMediaFile(from sourceURL: URL) -> String? {
        guard let entry = selectedEntry else { return nil }
        do {
            let relPath = try vaultManager.importMedia(from: sourceURL, for: entry.day)
            return relPath
        } catch {
            showToast(error.localizedDescription)
            return nil
        }
    }

    public func insertContextPhoto(_ item: PhotoContextItem) {
        guard let entry = selectedEntry else { return }
        Task {
            guard let data = await contextService.exportPhotoData(for: item.asset) else {
                showToast("Could not export photo from Photos Library.")
                return
            }
            if let relPath = try? vaultManager.importMediaData(data, fileExtension: "jpg", for: entry.day) {
                appendTextToSelectedEntry("![](\(relPath))")
                showToast("Photo added to entry")
            }
        }
    }

    public func captureMetadataForEntry(entryID: String) async {
        guard let idx = entries.firstIndex(where: { $0.id == entryID }) else { return }
        var entry = entries[idx]
        var changed = false

        if settings.autoCaptureLocation && entry.location == nil {
            if let loc = await locationService.captureCurrentLocation() {
                entry.location = loc
                changed = true
                if settings.autoCaptureWeather && entry.weather == nil {
                    if let weather = await WeatherService.fetchCurrentWeather(latitude: loc.latitude, longitude: loc.longitude) {
                        entry.weather = weather
                    }
                }
            }
        }

        if settings.autoCaptureMusic && entry.music == nil {
            if let music = locationService.captureCurrentlyPlayingMusic() {
                entry.music = music
                changed = true
            }
        }

        if changed {
            replaceEntryInMemory(entry)
            saveEntry(entry)
        }
    }

    public func captureNowPlayingManually() {
        guard var entry = selectedEntry else { return }
        if let music = locationService.captureCurrentlyPlayingMusic() {
            entry.music = music
            replaceEntryInMemory(entry)
            saveEntry(entry)
            showToast("Attached \(music.title) — \(music.artist)")
        } else {
            showToast("No track currently playing in Apple Music or Spotify")
        }
    }

    public func setSelectedEntryLocation(_ location: EntryLocation?) {
        guard var entry = selectedEntry else { return }
        entry.location = location
        replaceEntryInMemory(entry)
        saveEntry(entry)

        if let location, settings.autoCaptureWeather {
            let entryID = entry.id
            Task {
                if let weather = await WeatherService.fetchCurrentWeather(
                    latitude: location.latitude,
                    longitude: location.longitude
                ), let idx = self.entries.firstIndex(where: { $0.id == entryID }) {
                    var latest = self.entries[idx]
                    latest.weather = weather
                    self.replaceEntryInMemory(latest)
                    self.saveEntry(latest)
                }
            }
        }
    }

    public func openLocationOnMap(entryID: String) {
        focusedMapLocationEntryID = entryID
        selectedDestination = .map
    }

    private func scheduleDebouncedAutosave() {
        autosaveTask?.cancel()
        autosaveTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(1500))
            guard !Task.isCancelled else { return }
            self.saveSelectedEntryNow()
        }
    }

    public func saveSelectedEntryNow() {
        autosaveTask?.cancel()
        autosaveTask = nil
        guard isSelectedEntryDirty, let entry = selectedEntry else { return }
        saveEntry(entry)
    }

    private func saveEntry(_ entry: JournalEntry) {
        guard let journal = journals.first(where: { $0.id == entry.journalID }) else { return }
        if let saved = try? vaultManager.saveEntry(entry, journal: journal) {
            if saved.id == selectedEntryID {
                isSelectedEntryDirty = false
            }
            replaceEntryInMemory(saved)
            indexStore?.upsert(saved)
            if let mtime = vaultManager.fileModificationDate(for: saved.relativePath) {
                lastSavedDiskMTime[saved.id] = mtime
            }
            if saved.journalID == primaryJournal.id && saved.day == logicalToday {
                refreshEveningNudge()
            }
        }
    }

    private func replaceEntryInMemory(_ updated: JournalEntry) {
        if let idx = entries.firstIndex(where: { $0.id == updated.id }) {
            entries[idx] = updated
        } else {
            entries.insert(updated, at: 0)
        }
    }

    // MARK: - Habits & Notifications (Primary Journal Scoped)

    public func toggleHabit(habitID: String, on day: LocalDay, forceValue: Bool? = nil) {
        let pJournal = primaryJournal
        var entry: JournalEntry
        if let existing = entries.first(where: { $0.journalID == pJournal.id && $0.day == day }) {
            entry = existing
        } else {
            entry = JournalEntry(
                day: day,
                journalID: pJournal.id,
                wordGoal: settings.dailyWordGoal,
                relativePath: vaultManager.entryRelativePath(journal: pJournal, day: day)
            )
            entries.insert(entry, at: 0)
        }

        let newValue = forceValue ?? !(entry.habits[habitID] ?? false)
        entry.habits[habitID] = newValue
        replaceEntryInMemory(entry)
        saveEntry(entry)
    }

    public func saveHabitsList(_ updated: [HabitDefinition]) {
        self.habits = updated
        try? vaultManager.saveHabits(updated)
        notificationManager.syncHabitReminders(habits: updated)
    }

    public func refreshEveningNudge() {
        let words = todayPrimaryEntry?.wordCount ?? 0
        let streak = insightsSnapshot.streaks.currentGoalStreak
        notificationManager.updateSmartEveningNudge(
            settings: settings,
            todayWordCount: words,
            currentGoalStreak: streak
        )
    }

    // MARK: - Prompts & Templates

    public func refreshActiveDailyPrompt(forMood moodScore: Int? = nil) {
        if moodScore == nil {
            let yesterday = logicalToday.adding(days: -1)
            if let prev = entries.first(where: { $0.journalID == primaryJournal.id && $0.day == yesterday }),
               let opener = PromptAndTemplateEngine.extractTomorrowOpener(from: prev.body) {
                activeDailyPrompt = DiaryPrompt(
                    id: "tomorrow-opener-\(yesterday.isoString)",
                    category: .dailyCheckIn,
                    text: opener,
                    effort: .low,
                    format: .question
                )
                return
            }
        }
        activeDailyPrompt = promptEngine.promptOfTheDay(
            for: logicalToday,
            state: promptState,
            moodScore: moodScore ?? todayPrimaryEntry?.mood?.score
        )
    }

    public func shuffleDailyPrompt(category: PromptCategory? = nil) {
        let next = promptEngine.randomPrompt(
            in: category,
            moodScore: selectedEntry?.mood?.score,
            state: promptState,
            excludingID: activeDailyPrompt.id
        )
        activeDailyPrompt = next
        promptState.recentShownIDs.append(next.id)
        if promptState.recentShownIDs.count > 40 {
            promptState.recentShownIDs.removeFirst(promptState.recentShownIDs.count - 40)
        }
        try? vaultManager.savePromptState(promptState)
    }

    /// One-click escape hatch: immediately drops to a low-energy list, sentence stem, or quick on-ramp.
    public func lighterDailyPrompt() {
        let next = promptEngine.randomPrompt(
            effort: .low,
            moodScore: selectedEntry?.mood?.score,
            state: promptState,
            excludingID: activeDailyPrompt.id
        )
        activeDailyPrompt = next
        promptState.recentShownIDs.append(next.id)
        if promptState.recentShownIDs.count > 40 {
            promptState.recentShownIDs.removeFirst(promptState.recentShownIDs.count - 40)
        }
        try? vaultManager.savePromptState(promptState)
    }

    public func insertPrompt(_ prompt: DiaryPrompt) {
        if selectedEntry == nil {
            openOrCreateTodayEntry()
        }
        guard var entry = selectedEntry else { return }
        entry.promptUsed = EntryPromptUsed(id: prompt.id, text: prompt.text)
        let prefix = entry.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "" : "\n\n"
        entry.body += "\(prefix)\(prompt.renderedInsertionMarkdown())"
        entry.wordCount = WordCountEngine.countWords(in: entry.body)
        entry.wordGoalMet = entry.wordCount >= entry.wordGoal
        replaceEntryInMemory(entry)
        isLandingStripFolded = true
        editorFocusRequestID += 1
        saveEntry(entry)

        var list = promptState.answeredByEntry[prompt.id] ?? []
        if !list.contains(entry.id) {
            list.append(entry.id)
            promptState.answeredByEntry[prompt.id] = list
            try? vaultManager.savePromptState(promptState)
        }
    }

    public func toggleFavoritePrompt(_ promptID: String) {
        if promptState.favoriteIDs.contains(promptID) {
            promptState.favoriteIDs.remove(promptID)
        } else {
            promptState.favoriteIDs.insert(promptID)
        }
        try? vaultManager.savePromptState(promptState)
    }

    public func hidePrompt(_ promptID: String) {
        promptState.hiddenIDs.insert(promptID)
        try? vaultManager.savePromptState(promptState)
        if activeDailyPrompt.id == promptID {
            shuffleDailyPrompt()
        }
    }

    public func unhidePrompt(_ promptID: String) {
        promptState.hiddenIDs.remove(promptID)
        try? vaultManager.savePromptState(promptState)
    }

    public func unhideAllPrompts() {
        promptState.hiddenIDs.removeAll()
        try? vaultManager.savePromptState(promptState)
    }

    public func addCustomPrompt(category: PromptCategory, text: String) {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        let prompt = DiaryPrompt(
            id: "custom-\(UUID().uuidString.prefix(8).lowercased())",
            category: category,
            text: cleaned,
            isCustom: true
        )
        promptState.customPrompts.insert(prompt, at: 0)
        try? vaultManager.savePromptState(promptState)
    }

    public func applyTemplate(_ template: JournalTemplate) {
        if selectedEntry == nil { openOrCreateTodayEntry() }
        guard let entry = selectedEntry else { return }
        let ctx = TemplateContext(
            day: entry.day,
            weather: entry.weather,
            useFahrenheit: settings.useFahrenheit,
            location: entry.location,
            music: entry.music,
            calendarEvents: contextEvents.map(\.markdownLine),
            randomPrompt: activeDailyPrompt.text
        )
        let rendered = promptEngine.renderTemplate(template, context: ctx)
        appendTextToSelectedEntry(rendered)
    }

    // MARK: - Sprint Flow Mode (5-Min / 10-Min Timed Freewrite)

    public func startSprintFlow(minutes: Int = 5) {
        if selectedEntry == nil {
            openOrCreateTodayEntry()
        }
        sprintTimer?.invalidate()
        sprintDurationSeconds = minutes * 60
        sprintRemainingSeconds = minutes * 60
        sprintStartWordCount = selectedEntry?.wordCount ?? 0
        sprintCompletedSummary = nil
        isSprintFlowActive = true
        isFocusMode = true
        isLandingStripFolded = true

        sprintTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isSprintFlowActive else { return }
                if self.sprintRemainingSeconds > 1 {
                    self.sprintRemainingSeconds -= 1
                } else {
                    self.finishSprintFlow(completedNaturally: true)
                }
            }
        }
    }

    public func finishSprintFlow(completedNaturally: Bool) {
        sprintTimer?.invalidate()
        sprintTimer = nil
        let elapsed = max(1, sprintDurationSeconds - sprintRemainingSeconds)
        let added = max(0, (selectedEntry?.wordCount ?? 0) - sprintStartWordCount)
        isSprintFlowActive = false

        if completedNaturally {
            let mins = sprintDurationSeconds / 60
            let summary = "+\(added) words in \(mins):00 Sprint Flow"
            sprintCompletedSummary = summary
            NSSound(named: "Purr")?.play()
            showToast(summary)
        } else if added > 0 {
            let mins = elapsed / 60
            let secs = elapsed % 60
            showToast(String(format: "Sprint ended: +%d words in %d:%02d", added, mins, secs))
        }
        saveSelectedEntryNow()
    }

    // MARK: - Guided Saturday Review

    public func buildSaturdayReviewDigest(for reviewDay: LocalDay? = nil) -> SaturdayReviewDigest {
        let anchorDay = reviewDay ?? selectedEntry?.day ?? logicalToday
        let primaryEntries = entries.filter { $0.journalID == primaryJournal.id }
        return SaturdayReviewEngine.buildDigest(
            reviewDay: anchorDay,
            primaryEntries: primaryEntries,
            habits: habits
        ) { entry, rel in
            self.vaultManager.resolveMediaURL(relativePath: rel, fromEntryRelativePath: entry.relativePath)
        }
    }

    public func commitSaturdayReview(
        digest: SaturdayReviewDigest,
        biggestWin: String,
        hardestMoment: String,
        nextWeekFocus: String,
        aiSummary: String?
    ) {
        openOrCreateEntry(on: digest.weekEnd, in: primaryJournal)
        guard var entry = selectedEntry else { return }
        let section = SaturdayReviewEngine.formatMarkdownSection(
            digest: digest,
            biggestWin: biggestWin,
            hardestMoment: hardestMoment,
            nextWeekFocus: nextWeekFocus,
            aiSummary: aiSummary
        )
        let prefix = entry.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "" : "\n\n"
        entry.body += prefix + section
        entry.saturdayReviewCompleted = true
        entry.wordCount = WordCountEngine.countWords(in: entry.body)
        entry.wordGoalMet = entry.wordCount >= entry.wordGoal
        replaceEntryInMemory(entry)
        saveEntry(entry)
        isSaturdayReviewPresented = false
        showToast("Saturday Review saved into \(digest.weekEnd.isoString)")
    }

    // MARK: - Today's Context Drawer

    public func refreshContextForSelectedEntry(forceRefreshGoogle: Bool = false) {
        let targetDay = selectedEntry?.day ?? logicalToday

        if settings.showCalendarContext {
            // Immediately show synchronous Apple Calendar events, then merge async Google Calendar events.
            contextEvents = contextService.fetchAppleEvents(for: targetDay)
            let feeds = settings.googleCalendarFeeds
            if !feeds.filter(\.isEnabled).isEmpty {
                isLoadingCalendars = true
                Task {
                    let combined = await contextService.fetchAllCalendarEvents(
                        for: targetDay,
                        googleFeeds: feeds,
                        forceRefreshGoogle: forceRefreshGoogle
                    )
                    if (self.selectedEntry?.day ?? self.logicalToday) == targetDay {
                        self.contextEvents = combined
                    }
                    self.isLoadingCalendars = false
                }
            } else {
                isLoadingCalendars = false
            }
        } else {
            contextEvents = []
            isLoadingCalendars = false
        }

        if settings.showPhotosContext {
            isLoadingContext = true
            Task {
                let photos = await contextService.fetchPhotos(for: targetDay)
                if (self.selectedEntry?.day ?? self.logicalToday) == targetDay {
                    self.contextPhotos = photos
                }
                self.isLoadingContext = false
            }
        } else {
            contextPhotos = []
            isLoadingContext = false
        }
    }

    public func addGoogleCalendarFeed(name: String, urlString: String, colorHex: String) throws {
        let feed = GoogleCalendarFeed(name: name, colorHex: colorHex, isEnabled: true)
        try KeychainStore.saveCalendarFeedURL(urlString, forFeedID: feed.id)
        settings.googleCalendarFeeds.append(feed)
        persistSettings()
        refreshContextForSelectedEntry(forceRefreshGoogle: true)
    }

    public func setGoogleCalendarFeedEnabled(_ id: String, enabled: Bool) {
        guard let idx = settings.googleCalendarFeeds.firstIndex(where: { $0.id == id }) else { return }
        settings.googleCalendarFeeds[idx].isEnabled = enabled
        persistSettings()
        refreshContextForSelectedEntry()
    }

    public func removeGoogleCalendarFeed(_ id: String) {
        KeychainStore.deleteCalendarFeedURL(forFeedID: id)
        settings.googleCalendarFeeds.removeAll { $0.id == id }
        persistSettings()
        Task { await contextService.googleCalendarService.invalidateCache() }
        refreshContextForSelectedEntry()
    }

    // MARK: - Journals Management & Search

    public func addJournal(name: String, colorHex: String, iconName: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let newJournal = JournalDefinition(
            id: HabitDefinition.slugify(trimmed),
            name: trimmed,
            colorHex: colorHex,
            iconName: iconName,
            isPrimary: false,
            aiAllowed: false,
            sortOrder: journals.count
        )
        journals.append(newJournal)
        try? vaultManager.saveJournals(journals)
    }

    public func toggleJournalAIAllowed(_ journalID: String) {
        guard let idx = journals.firstIndex(where: { $0.id == journalID }) else { return }
        journals[idx].aiAllowed.toggle()
        try? vaultManager.saveJournals(journals)
    }

    public func runSearch() {
        let q = searchFilter.query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else {
            searchHits = []
            return
        }
        searchHits = indexStore?.search(query: q, journalID: selectedJournalFilterID) ?? []
    }

    // MARK: - Settings Persistence

    public func persistSettings() {
        if let data = try? JSONEncoder().encode(settings) {
            UserDefaults.standard.set(data, forKey: Self.settingsDefaultsKey)
        }
        lockManager.configure(settings: settings)
        refreshEveningNudge()
        checkForDayRollover()
    }

    private func loadSettings() {
        if let data = UserDefaults.standard.data(forKey: Self.settingsDefaultsKey),
           let decoded = try? JSONDecoder().decode(AppSettings.self, from: data) {
            self.settings = decoded
        }
    }

    // MARK: - In-App Self-Updater

    public func checkForUpdates(silent: Bool) async {
        isCheckingForUpdates = true
        if !silent { updateErrorMessage = nil }
        do {
            let latest = try await AppUpdaterService.checkLatestRelease(repoSlug: settings.updateRepoSlug)
            let localVersion = AppUpdaterService.currentVersionString
            if AppUpdaterService.isVersion(latest.versionString, newerThan: localVersion) {
                self.availableUpdate = latest
                self.updateErrorMessage = nil
                if !silent {
                    showToast("Update available: \(latest.title)")
                }
            } else {
                self.availableUpdate = nil
                self.updateErrorMessage = nil
            }
        } catch {
            if !silent {
                self.updateErrorMessage = error.localizedDescription
            }
        }
        isCheckingForUpdates = false
    }

    public func installAvailableUpdate() async {
        guard let release = availableUpdate else { return }
        isInstallingUpdate = true
        updateErrorMessage = nil
        updateProgressText = "Starting download…"
        saveSelectedEntryNow()

        do {
            let stagedApp = try await AppUpdaterService.downloadAndStageUpdate(release: release) { stage in
                Task { @MainActor in
                    self.updateProgressText = stage
                }
            }
            let targetApp = AppUpdaterService.resolvedInstallDestinationURL()
            try AppUpdaterService.launchSwapAndRelaunchHelper(
                stagedAppURL: stagedApp,
                destinationAppURL: targetApp
            )
            // Dismiss modal sheet, flush defaults, and exit cleanly so the swap helper runs immediately.
            isUpdateSheetPresented = false
            UserDefaults.standard.synchronize()
            try? await Task.sleep(for: .milliseconds(150))
            Foundation.exit(0)
        } catch {
            self.updateErrorMessage = error.localizedDescription
            self.updateProgressText = ""
            self.isInstallingUpdate = false
        }
    }

    // MARK: - Toast Helper

    public func showToast(_ message: String) {
        toastMessage = message
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(3.0))
            if self.toastMessage == message {
                self.toastMessage = nil
            }
        }
    }
}
