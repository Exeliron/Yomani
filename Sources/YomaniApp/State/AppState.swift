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
    public var isCommandPalettePresented: Bool = false
    public var isPromptBrowserPresented: Bool = false
    public var isSaturdayReviewPresented: Bool = false
    public var saturdayReviewAnchorDay: LocalDay? = nil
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
    private var calendarContextTask: Task<Void, Never>?
    private var photoContextTask: Task<Void, Never>?

    // MARK: - Prompt of the Day
    public var activeDailyPrompt: DiaryPrompt
    public var editorFocusRequestID: Int = 0
    public var isShowingTomorrowOpener: Bool {
        activeDailyPrompt.id.hasPrefix("tomorrow-opener-")
    }

    // MARK: - Dual-Mode Flow Engine (5-Min Sprint + Pause-Ended Open Flow)
    public var isSprintFlowActive: Bool = false
    public var activeFlowMode: FlowMode = .sprint5Min
    public var sprintDurationSeconds: Int = 300
    public var sprintRemainingSeconds: Int = 300
    public var flowElapsedSeconds: Int = 0
    public var openFlowHasStartedTyping: Bool = false
    public var openFlowSecondsSinceLastKeystroke: Int = 0
    public var sprintStartWordCount: Int = 0
    public var sprintCompletedSummary: String? = nil
    public var lastFlowSessionBanner: String? = nil
    private var flowTotalKeystrokes: Int = 0
    private var flowBackspaceKeystrokes: Int = 0
    private var sprintTimer: Timer?

    // MARK: - Seal Today's Page & Mirror Card
    public var isSealPagePresented: Bool = false
    public var activeMirrorCard: MirrorCardData? = nil
    public var mirrorAIMarginalia: String? = nil
    public var isLoadingMirrorAI: Bool = false
    public var mirrorAIError: String? = nil
    private var mirrorAITask: Task<Void, Never>?

    // MARK: - Autosave, Day Rollover, Insights Cache & Active Writing Timer
    private var autosaveTask: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?
    private var isSelectedEntryDirty: Bool = false
    private var writingSecondsTimer: Timer?
    private var lastSavedDiskMTime: [String: Date] = [:]
    private var hasPlayedGoalChimeToday: Bool = false
    private var lastEditActivityAt: Date = .distantPast
    private var dayBoundaryTimer: Timer?
    private var dayRolloverObservers: [NSObjectProtocol] = []
    @ObservationIgnored private var cachedInsightsSnapshot: InsightsSnapshot?
    @ObservationIgnored private var cachedInsightsRevision: Int = -1
    private var insightsRevision: Int = 0
    private var lastPersistedSettingsSnapshot: AppSettings = AppSettings()

    public init() {
        self.activeDailyPrompt = promptEngine.promptOfTheDay(for: LocalDay.logicalToday(), state: PromptUserState())
        loadSettings()
        self.lastPersistedSettingsSnapshot = settings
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
        startWritingSecondsTracking()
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
        let rev = insightsRevision
        if let cached = cachedInsightsSnapshot, cachedInsightsRevision == rev {
            return cached
        }
        let allPrompts = promptEngine.builtInPrompts + promptState.customPrompts
        let promptCategoriesByID = Dictionary(
            allPrompts.map { ($0.id, $0.category) },
            uniquingKeysWith: { first, _ in first }
        )
        let built = StreakAndInsightsEngine.buildSnapshot(
            allEntries: entries,
            primaryJournalID: primaryJournal.id,
            habits: habits,
            forgivingRestDaysPerWeek: settings.forgivingRestDaysPerWeek,
            flowStats: settings.flowStats,
            promptCategoriesByID: promptCategoriesByID,
            today: logicalToday
        )
        cachedInsightsSnapshot = built
        cachedInsightsRevision = rev
        return built
    }

    private func invalidateInsightsCache() {
        cachedInsightsSnapshot = nil
        cachedInsightsRevision = -1
        insightsRevision += 1
    }

    private func startWritingSecondsTracking() {
        writingSecondsTimer?.invalidate()
        writingSecondsTimer = Timer.scheduledTimer(withTimeInterval: 10.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self,
                      self.hasVault,
                      !self.lockManager.isLocked,
                      NSApplication.shared.isActive,
                      Date().timeIntervalSince(self.lastEditActivityAt) <= 15.0,
                      var entry = self.selectedEntry else { return }
                entry.writingSeconds += 10
                self.replaceEntryInMemory(entry)
                self.isSelectedEntryDirty = true
                self.scheduleDebouncedAutosave()
            }
        }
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
        invalidateInsightsCache()
        for entry in scanned {
            if let mtime = vaultManager.fileModificationDate(for: entry.relativePath) {
                lastSavedDiskMTime[entry.id] = mtime
            }
        }
        if let activeID = selectedEntryID, !scanned.contains(where: { $0.id == activeID }) {
            selectedEntryID = scanned.first?.id
        }
        indexStore?.rebuild(from: scanned)
        runSearch()
    }

    private func handleExternalVaultChange() {
        guard hasVault else { return }
        if let active = selectedEntry,
           let journal = journals.first(where: { $0.id == active.journalID }),
           let diskMTime = vaultManager.fileModificationDate(for: active.relativePath),
           let knownMTime = lastSavedDiskMTime[active.id],
           diskMTime.timeIntervalSince(knownMTime) > 1.5,
           let fileURL = try? vaultManager.entryURL(journal: journal, day: active.day),
           let diskEntry = try? vaultManager.loadEntry(at: fileURL, journal: journal, defaultWordGoal: settings.dailyWordGoal),
           diskEntry.body != active.body {
            // Pause pending autosave so we never silently overwrite an external cloud edit before the user decides.
            autosaveTask?.cancel()
            autosaveTask = nil
            externalConflict = ExternalConflictState(entryID: active.id, diskEntry: diskEntry)
            return
        }
        if isSelectedEntryDirty {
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
        invalidateInsightsCache()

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
            invalidateInsightsCache()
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

        // Tactile chime when crossing the daily word goal for the first time today on Primary Journal.
        if entry.journalID == primaryJournal.id && entry.day == logicalToday && entry.wordGoalMet && !oldGoalMet {
            if settings.playMilestoneChime && !hasPlayedGoalChimeToday {
                hasPlayedGoalChimeToday = true
                NSSound(named: "Glass")?.play()
            }
            showToast("\(entry.wordGoal) words complete — daily goal reached!")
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
        lockManager.registerUserActivity()
        scheduleDebouncedAutosave()
    }

    public func appendTimestampedMoment() {
        if selectedEntry == nil {
            openOrCreateTodayEntry()
        }
        guard var entry = selectedEntry else { return }
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        let stamp = formatter.string(from: Date())
        let prefix = entry.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "" : "\n\n"
        entry.body += "\(prefix)### \(stamp)\n"
        replaceEntryInMemory(entry)
        editorFocusRequestID += 1
        saveEntry(entry)
    }

    public func appendTextToSelectedEntry(_ snippet: String) {
        guard let id = selectedEntryID else { return }
        appendText(snippet, toEntryID: id, focusEditor: true)
    }

    private func appendText(_ snippet: String, toEntryID entryID: String, focusEditor: Bool) {
        guard let idx = entries.firstIndex(where: { $0.id == entryID }) else { return }
        var entry = entries[idx]
        let prefix = entry.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "" : "\n\n"
        entry.body += prefix + snippet
        entry.wordCount = WordCountEngine.countWords(in: entry.body)
        entry.wordGoalMet = entry.wordCount >= entry.wordGoal
        replaceEntryInMemory(entry)
        if focusEditor && selectedEntryID == entryID {
            editorFocusRequestID += 1
        }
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

    public func applySuggestedTitleAndTags(title: String, tags: [String]) {
        guard var entry = selectedEntry else { return }
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedTitle.isEmpty {
            entry.title = trimmedTitle
        }
        for rawTag in tags {
            let cleaned = rawTag.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "# \n\t"))
            if !cleaned.isEmpty && !entry.tags.contains(cleaned) {
                entry.tags.append(cleaned)
            }
        }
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
        guard let targetEntry = selectedEntry else { return }
        let targetEntryID = targetEntry.id
        let targetDay = targetEntry.day
        Task {
            guard let payload = await contextService.exportPhotoData(for: item.asset) else {
                showToast("Could not export photo from Photos Library.")
                return
            }
            if let relPath = try? vaultManager.importMediaData(payload.data, fileExtension: payload.fileExtension, for: targetDay) {
                appendText("![](\(relPath))", toEntryID: targetEntryID, focusEditor: true)
                showToast("Photo added to entry")
            }
        }
    }

    /// Captures location, weather, and optional music metadata without ever clobbering concurrent user edits.
    public func captureMetadataForEntry(entryID: String, forceRefresh: Bool = false) async {
        guard let initial = entries.first(where: { $0.id == entryID }) else { return }
        let shouldCaptureLocation = forceRefresh || (settings.autoCaptureLocation && initial.location == nil)
        let shouldCaptureWeather = forceRefresh || (settings.autoCaptureWeather && initial.weather == nil)
        let shouldCaptureMusic = settings.autoCaptureMusic && initial.music == nil

        var fetchedLocation: EntryLocation?
        var fetchedWeather: EntryWeather?
        var fetchedMusic: EntryMusic?

        if shouldCaptureLocation {
            fetchedLocation = await locationService.captureCurrentLocation()
        }

        let effectiveLocation = fetchedLocation ?? entries.first(where: { $0.id == entryID })?.location
        if shouldCaptureWeather, let loc = effectiveLocation {
            fetchedWeather = await WeatherService.fetchCurrentWeather(latitude: loc.latitude, longitude: loc.longitude)
        }

        if shouldCaptureMusic {
            fetchedMusic = await locationService.captureCurrentlyPlayingMusic()
        }

        // Re-fetch the latest in-memory entry AFTER all awaits so user typing is never overwritten.
        guard let idx = entries.firstIndex(where: { $0.id == entryID }) else { return }
        var latest = entries[idx]
        var changed = false

        if let fetchedLocation {
            latest.location = fetchedLocation
            changed = true
        }
        if let fetchedWeather {
            latest.weather = fetchedWeather
            changed = true
        }
        if let fetchedMusic, latest.music == nil {
            latest.music = fetchedMusic
            changed = true
        }

        if changed {
            replaceEntryInMemory(latest)
            saveEntry(latest)
        } else if forceRefresh {
            showToast("Could not refresh location or weather.")
        }
    }

    public func captureNowPlayingManually() {
        guard let targetID = selectedEntryID else { return }
        Task {
            if let music = await locationService.captureCurrentlyPlayingMusic(),
               let idx = entries.firstIndex(where: { $0.id == targetID }) {
                var latest = entries[idx]
                latest.music = music
                replaceEntryInMemory(latest)
                saveEntry(latest)
                showToast("Attached \(music.title) — \(music.artist)")
            } else {
                showToast("No track currently playing in Apple Music or Spotify")
            }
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
        if let entry = entries.first(where: { $0.id == entryID }),
           let filter = selectedJournalFilterID,
           entry.journalID != filter {
            selectedJournalFilterID = nil
        }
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
        if entry.id == selectedEntryID {
            autosaveTask?.cancel()
            autosaveTask = nil
        }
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
        invalidateInsightsCache()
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
        invalidateInsightsCache()
        try? vaultManager.saveHabits(updated)
        notificationManager.syncHabitReminders(habits: updated)
    }

    public func refreshEveningNudge() {
        let words = todayPrimaryEntry?.wordCount ?? 0
        let streak = insightsSnapshot.streaks.currentGoalStreak
        notificationManager.updateSmartEveningNudge(
            settings: settings,
            today: logicalToday,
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
        guard !promptID.hasPrefix("tomorrow-opener-") else { return }
        if promptState.favoriteIDs.contains(promptID) {
            promptState.favoriteIDs.remove(promptID)
        } else {
            promptState.favoriteIDs.insert(promptID)
        }
        try? vaultManager.savePromptState(promptState)
    }

    public func hidePrompt(_ promptID: String) {
        guard !promptID.hasPrefix("tomorrow-opener-") else { return }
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
        invalidateInsightsCache()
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

    // MARK: - Dual-Mode Flow Engine (5-Min Sprint & Pause-Ended Open Flow)

    public var effectiveOpenFlowPauseSeconds: Int {
        max(5, settings.openFlowPauseSeconds)
    }

    public var openFlowPauseRemainingSeconds: Int {
        guard isSprintFlowActive, activeFlowMode == .openFlow, openFlowHasStartedTyping else {
            return effectiveOpenFlowPauseSeconds
        }
        return max(0, effectiveOpenFlowPauseSeconds - openFlowSecondsSinceLastKeystroke)
    }

    public func startSprintFlow(minutes: Int = 5) {
        beginFlowSession(mode: .sprint5Min, durationSeconds: minutes * 60)
    }

    public func startOpenFlow() {
        beginFlowSession(mode: .openFlow, durationSeconds: 0)
    }

    private func beginFlowSession(mode: FlowMode, durationSeconds: Int) {
        if selectedEntry == nil {
            openOrCreateTodayEntry()
        }
        sprintTimer?.invalidate()
        activeFlowMode = mode
        sprintDurationSeconds = durationSeconds
        sprintRemainingSeconds = durationSeconds
        flowElapsedSeconds = 0
        openFlowHasStartedTyping = false
        openFlowSecondsSinceLastKeystroke = 0
        flowTotalKeystrokes = 0
        flowBackspaceKeystrokes = 0
        sprintStartWordCount = selectedEntry?.wordCount ?? 0
        sprintCompletedSummary = nil
        lastFlowSessionBanner = nil
        isSprintFlowActive = true
        isFocusMode = true
        editorFocusRequestID += 1

        sprintTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isSprintFlowActive else { return }
                switch self.activeFlowMode {
                case .sprint5Min:
                    self.flowElapsedSeconds += 1
                    if self.sprintRemainingSeconds > 1 {
                        self.sprintRemainingSeconds -= 1
                    } else {
                        self.sprintRemainingSeconds = 0
                        self.finishSprintFlow(completedNaturally: true)
                    }
                case .openFlow:
                    if self.openFlowHasStartedTyping {
                        self.flowElapsedSeconds += 1
                        self.openFlowSecondsSinceLastKeystroke += 1
                        if self.openFlowSecondsSinceLastKeystroke >= self.effectiveOpenFlowPauseSeconds {
                            self.finishSprintFlow(completedNaturally: true)
                        }
                    }
                }
            }
        }
    }

    public func recordEditorKeystroke(isBackspace: Bool) {
        guard isSprintFlowActive else { return }
        flowTotalKeystrokes += 1
        if isBackspace {
            flowBackspaceKeystrokes += 1
        }
        if activeFlowMode == .openFlow {
            openFlowHasStartedTyping = true
            openFlowSecondsSinceLastKeystroke = 0
        }
    }

    public func finishSprintFlow(completedNaturally: Bool) {
        sprintTimer?.invalidate()
        sprintTimer = nil

        let mode = activeFlowMode
        let pauseTrim = (mode == .openFlow && completedNaturally) ? effectiveOpenFlowPauseSeconds : 0
        let rawElapsed = mode == .sprint5Min
            ? max(1, sprintDurationSeconds - sprintRemainingSeconds)
            : max(0, flowElapsedSeconds - pauseTrim)
        let elapsed = max(1, rawElapsed)
        let added = max(0, (selectedEntry?.wordCount ?? 0) - sprintStartWordCount)
        let hadTyping = (mode == .sprint5Min) || openFlowHasStartedTyping

        isSprintFlowActive = false
        openFlowHasStartedTyping = false
        openFlowSecondsSinceLastKeystroke = 0

        // Capture unlocked Craft Marks before updating FlowStats
        let beforeMarks = Set(insightsSnapshot.craftMarks.filter(\.isUnlocked).map(\.id))

        var isNewBest = false
        if hadTyping && added > 0 {
            var stats = settings.flowStats
            switch mode {
            case .sprint5Min:
                if completedNaturally || elapsed >= 240 {
                    stats.totalSprintSessions += 1
                }
                if added > stats.bestSprint5MinWords {
                    stats.bestSprint5MinWords = added
                    isNewBest = true
                }
            case .openFlow:
                stats.totalOpenFlowSessions += 1
                if elapsed >= 300 {
                    stats.openFlow5MinCount += 1
                }
                if elapsed >= 600 {
                    stats.openFlow10MinCount += 1
                }
                if elapsed > stats.longestOpenFlowSeconds {
                    stats.longestOpenFlowSeconds = elapsed
                    isNewBest = true
                }
                if added > stats.bestOpenFlowWords {
                    stats.bestOpenFlowWords = added
                    isNewBest = true
                }
            }

            if added >= 150 && flowTotalKeystrokes > 0 {
                let backspaceRatio = Double(flowBackspaceKeystrokes) / Double(flowTotalKeystrokes)
                if backspaceRatio < 0.10 {
                    stats.unfilteredSessionsCount += 1
                }
            }

            settings.flowStats = stats
            invalidateInsightsCache()
            persistSettings()
        }

        let newlyUnlocked = insightsSnapshot.craftMarks.filter { $0.isUnlocked && !beforeMarks.contains($0.id) }
        recordUnlockedCraftMarks(newlyUnlocked)

        if hadTyping && (completedNaturally || added > 0) {
            let mins = elapsed / 60
            let secs = elapsed % 60
            let modeLabel = mode == .openFlow ? "Open Flow" : "Sprint Flow"
            var summary = String(format: "+%d words in %d:%02d %@", added, mins, secs, modeLabel)
            if isNewBest && added >= 25 {
                summary += " · Personal Best"
            }
            if let firstMark = newlyUnlocked.first {
                summary += " · Unlocked \(firstMark.title)"
            }
            sprintCompletedSummary = summary
            lastFlowSessionBanner = summary
            if completedNaturally {
                NSSound(named: "Purr")?.play()
            }
            showToast(summary)
        }
        saveSelectedEntryNow()
    }

    // MARK: - Seal Today's Page & Mirror Card

    public var canAutoFetchMirrorAI: Bool {
        guard let journal = selectedEntryJournal, journal.aiAllowed else { return false }
        return KeychainStore.hasAPIKey(for: settings.aiProvider)
    }

    public func sealCurrentPage() {
        if isSprintFlowActive {
            finishSprintFlow(completedNaturally: false)
        }
        saveSelectedEntryNow()
        guard var entry = selectedEntry else { return }

        let beforeMarks = Set(insightsSnapshot.craftMarks.filter(\.isUnlocked).map(\.id))
        let wasAlreadySealed = entry.sealedAt != nil
        if entry.sealedAt == nil {
            entry.sealedAt = Date()
            replaceEntryInMemory(entry)
            saveEntry(entry)
        }

        let snap = insightsSnapshot
        let newlyUnlocked = wasAlreadySealed
            ? []
            : snap.craftMarks.filter { $0.isUnlocked && !beforeMarks.contains($0.id) }
        recordUnlockedCraftMarks(snap.craftMarks.filter(\.isUnlocked))

        activeMirrorCard = MirrorInsightEngine.buildMirrorCard(
            for: entry,
            allEntries: entries,
            bookMilestones: snap.bookMilestones,
            newlyUnlockedMarks: newlyUnlocked
        )
        mirrorAIError = nil
        lastFlowSessionBanner = nil
        isSealPagePresented = true

        // If a saved mirror note already exists, display it immediately; otherwise auto-fetch AI marginalia when allowed.
        if let savedNote = entry.mirrorNote, !savedNote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            mirrorAIMarginalia = savedNote
            isLoadingMirrorAI = false
        } else {
            mirrorAIMarginalia = nil
            if canAutoFetchMirrorAI && entry.wordCount >= 10 {
                fetchMirrorAIMarginalia(for: entry)
            }
        }
    }

    private func recordUnlockedCraftMarks(_ unlockedMarks: [CraftMark]) {
        guard !unlockedMarks.isEmpty else { return }
        var stats = settings.flowStats
        var changed = false
        for mark in unlockedMarks {
            if stats.unlockedCraftMarkDates[mark.id] == nil {
                stats.unlockedCraftMarkDates[mark.id] = (mark.unlockedDay ?? logicalToday).isoString
                changed = true
            }
        }
        if changed {
            settings.flowStats = stats
            persistSettings()
        }
    }

    public func fetchMirrorAIMarginalia(for entryOverride: JournalEntry? = nil) {
        guard let entry = entryOverride ?? selectedEntry else { return }
        guard canAutoFetchMirrorAI else { return }

        mirrorAITask?.cancel()
        isLoadingMirrorAI = true
        mirrorAIError = nil

        let recent = entries.filter { $0.journalID == entry.journalID && $0.id != entry.id }
        let provider = settings.aiProvider
        let modelOverride = settings.modelOverride(for: provider)

        mirrorAITask = Task { [weak self] in
            do {
                let note = try await BYOAIService.mirrorMarginalia(
                    entry: entry,
                    recentEntries: recent,
                    provider: provider,
                    modelOverride: modelOverride
                )
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    self?.mirrorAIMarginalia = note
                    self?.isLoadingMirrorAI = false
                }
            } catch {
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    self?.mirrorAIError = error.localizedDescription
                    self?.isLoadingMirrorAI = false
                }
            }
        }
    }

    public func saveMirrorNoteToCurrentPage(_ note: String) {
        let cleaned = note.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty, var entry = selectedEntry else { return }
        entry.mirrorNote = cleaned
        replaceEntryInMemory(entry)
        saveEntry(entry)
        showToast("Margin note saved to page metadata.")
    }

    public func closeSealPageOverlay() {
        mirrorAITask?.cancel()
        isSealPagePresented = false
    }

    public func recordOnThisDayVisit() {
        let todayKey = logicalToday.isoString
        if !settings.flowStats.revisitedOnThisDayDates.contains(todayKey) {
            var stats = settings.flowStats
            stats.revisitedOnThisDayDates.append(todayKey)
            settings.flowStats = stats
            invalidateInsightsCache()
            persistSettings()
        }
    }

    public func openVolumeInTimeline(_ volume: BoundVolume) {
        selectedJournalFilterID = nil
        searchFilter.startDay = volume.firstDay
        searchFilter.endDay = volume.lastDay
        selectedDestination = .timeline
        if let firstEntry = entries
            .filter({ $0.day >= volume.firstDay && $0.day <= volume.lastDay })
            .sorted(by: { $0.day > $1.day })
            .first {
            selectEntry(firstEntry)
        }
    }

    // MARK: - Guided Weekly Review

    public var weeklyReviewWeekdayName: String {
        switch settings.weeklyReviewWeekday {
        case 1: return "Sunday"
        case 2: return "Monday"
        case 3: return "Tuesday"
        case 4: return "Wednesday"
        case 5: return "Thursday"
        case 6: return "Friday"
        default: return "Saturday"
        }
    }

    public func openWeeklyReview(anchorDay: LocalDay? = nil) {
        saturdayReviewAnchorDay = anchorDay
        isSaturdayReviewPresented = true
    }

    public func buildSaturdayReviewDigest(for reviewDay: LocalDay? = nil) -> SaturdayReviewDigest {
        let anchorDay = reviewDay ?? saturdayReviewAnchorDay ?? logicalToday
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
        let reviewTitle = "\(weeklyReviewWeekdayName) Review"
        let section = SaturdayReviewEngine.formatMarkdownSection(
            digest: digest,
            biggestWin: biggestWin,
            hardestMoment: hardestMoment,
            nextWeekFocus: nextWeekFocus,
            aiSummary: aiSummary,
            wordGoal: settings.dailyWordGoal,
            reviewTitle: reviewTitle
        )
        let prefix = entry.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "" : "\n\n"
        entry.body += prefix + section
        entry.saturdayReviewCompleted = true
        entry.wordCount = WordCountEngine.countWords(in: entry.body)
        entry.wordGoalMet = entry.wordCount >= entry.wordGoal
        replaceEntryInMemory(entry)
        saveEntry(entry)
        isSaturdayReviewPresented = false
        saturdayReviewAnchorDay = nil
        showToast("\(reviewTitle) saved into \(digest.weekEnd.isoString)")
    }

    // MARK: - Today's Context Drawer

    public func refreshContextForSelectedEntry(forceRefreshGoogle: Bool = false) {
        calendarContextTask?.cancel()
        photoContextTask?.cancel()

        let targetDay = selectedEntry?.day ?? logicalToday

        if settings.showCalendarContext {
            // Immediately show synchronous Apple Calendar events, then merge async Google Calendar events.
            contextEvents = contextService.fetchAppleEvents(for: targetDay)
            let feeds = settings.googleCalendarFeeds
            if !feeds.filter(\.isEnabled).isEmpty {
                isLoadingCalendars = true
                calendarContextTask = Task { @MainActor [weak self] in
                    guard let self else { return }
                    let combined = await self.contextService.fetchAllCalendarEvents(
                        for: targetDay,
                        googleFeeds: feeds,
                        forceRefreshGoogle: forceRefreshGoogle
                    )
                    guard !Task.isCancelled else { return }
                    if (self.selectedEntry?.day ?? self.logicalToday) == targetDay {
                        self.contextEvents = combined
                        self.isLoadingCalendars = false
                    }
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
            photoContextTask = Task { @MainActor [weak self] in
                guard let self else { return }
                let photos = await self.contextService.fetchPhotos(for: targetDay)
                guard !Task.isCancelled else { return }
                if (self.selectedEntry?.day ?? self.logicalToday) == targetDay {
                    self.contextPhotos = photos
                    self.isLoadingContext = false
                }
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
        Task {
            await contextService.googleCalendarService.invalidateCache()
            refreshContextForSelectedEntry()
        }
    }

    // MARK: - Journals Management & Search

    public func addJournal(name: String, colorHex: String, iconName: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        let existingIDs = Set(journals.map { $0.id.lowercased() })
        let existingFolders = Set(journals.map { $0.folderName.lowercased() })

        let baseID = HabitDefinition.slugify(trimmed)
        var uniqueID = baseID
        var idSuffix = 2
        while existingIDs.contains(uniqueID.lowercased()) {
            uniqueID = "\(baseID)_\(idSuffix)"
            idSuffix += 1
        }

        let baseFolder = JournalDefinition.sanitizeFolderName(trimmed)
        var uniqueFolder = baseFolder
        var folderSuffix = 2
        while existingFolders.contains(uniqueFolder.lowercased()) {
            uniqueFolder = "\(baseFolder)-\(folderSuffix)"
            folderSuffix += 1
        }

        let newJournal = JournalDefinition(
            id: uniqueID,
            name: trimmed,
            folderName: uniqueFolder,
            colorHex: colorHex,
            iconName: iconName,
            isPrimary: false,
            aiAllowed: false,
            sortOrder: journals.count
        )
        journals.append(newJournal)
        invalidateInsightsCache()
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
        let previous = lastPersistedSettingsSnapshot
        lastPersistedSettingsSnapshot = settings

        if let data = try? JSONEncoder().encode(settings) {
            UserDefaults.standard.set(data, forKey: Self.settingsDefaultsKey)
        }

        if previous.appLockEnabled != settings.appLockEnabled ||
           previous.autoLockTimeout != settings.autoLockTimeout ||
           previous.blurInAppSwitcher != settings.blurInAppSwitcher {
            lockManager.configure(settings: settings)
        }

        if previous.dailyWordGoal != settings.dailyWordGoal {
            invalidateInsightsCache()
            if var todayEntry = todayPrimaryEntry, todayEntry.wordGoal != settings.dailyWordGoal {
                todayEntry.wordGoal = settings.dailyWordGoal
                todayEntry.wordGoalMet = todayEntry.wordCount >= todayEntry.wordGoal
                replaceEntryInMemory(todayEntry)
                saveEntry(todayEntry)
            }
        }

        if previous.forgivingRestDaysPerWeek != settings.forgivingRestDaysPerWeek ||
           previous.flowStats != settings.flowStats {
            invalidateInsightsCache()
        }

        if previous.eveningNudgeEnabled != settings.eveningNudgeEnabled ||
           previous.eveningNudgeHour != settings.eveningNudgeHour ||
           previous.eveningNudgeMinute != settings.eveningNudgeMinute ||
           previous.dailyWordGoal != settings.dailyWordGoal {
            refreshEveningNudge()
        }

        if previous.endOfDayCutoffHour != settings.endOfDayCutoffHour {
            checkForDayRollover()
        }

        if previous.showCalendarContext != settings.showCalendarContext ||
           previous.showPhotosContext != settings.showPhotosContext {
            refreshContextForSelectedEntry()
        }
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
        toastTask?.cancel()
        toastMessage = message
        toastTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(3.0))
            guard !Task.isCancelled, let self else { return }
            if self.toastMessage == message {
                self.toastMessage = nil
            }
        }
    }
}
