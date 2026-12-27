import Foundation

/// Evaluates multiple valid Daily Wins and 26 editorial Craft Marks (achievements)
/// deterministically from the local vault and local FlowStats.
public enum CraftMarksEngine {

    /// Computes all Daily Wins earned by a single journal entry.
    public static func dailyWins(for entry: JournalEntry) -> [DailyWin] {
        var wins: [DailyWin] = []
        if entry.wordGoalMet || entry.wordCount >= max(1, entry.wordGoal) {
            wins.append(.fullPage)
        }
        if entry.mood != nil && entry.wordCount >= 100 {
            wins.append(.honestCheckIn)
        }
        if !entry.referencedMediaRelativePaths.isEmpty && entry.wordCount >= 25 {
            wins.append(.memoryAnchor)
        }
        if entry.saturdayReviewCompleted {
            wins.append(.weeklySynthesis)
        }
        return wins
    }

    /// Evaluates all 26 Craft Marks across 5 categories.
    public static func evaluateAll(
        allEntries: [JournalEntry],
        primaryJournalID: String,
        habits: [HabitDefinition],
        streaks: StreakSummary,
        boundVolumes: [BoundVolume],
        flowStats: FlowStats,
        promptCategoriesByID: [String: PromptCategory] = [:],
        calendar: Calendar = .current
    ) -> [CraftMark] {
        let nonEmptyEntries = allEntries.filter { $0.wordCount > 0 }.sorted { $0.day < $1.day }
        let primaryEntries = allEntries.filter { $0.journalID == primaryJournalID }.sorted { $0.day < $1.day }
        let activeHabits = habits.filter { !$0.isArchived }

        var marks: [CraftMark] = []

        // MARK: I. Flow & Rhythm (10 marks)

        // 1. First Page
        marks.append(CraftMark(
            id: "first_page",
            title: "First Page",
            detail: "Write your very first journal entry.",
            category: .flowAndRhythm,
            iconName: "leaf.fill",
            isUnlocked: !nonEmptyEntries.isEmpty,
            progressFraction: nonEmptyEntries.isEmpty ? 0 : 1,
            progressLabel: nonEmptyEntries.isEmpty ? "0 / 1" : "Unlocked",
            unlockedDay: nonEmptyEntries.first?.day
        ))

        // 2. Flow 5 Minutes (Unbroken Current)
        let flow5mUnlocked = flowStats.longestOpenFlowSeconds >= 300 || flowStats.openFlow5MinCount >= 1
        marks.append(CraftMark(
            id: "flow_5m",
            title: "Unbroken Current",
            detail: "Stay in Open Flow for 5+ minutes without pausing out.",
            category: .flowAndRhythm,
            iconName: "wind",
            isUnlocked: flow5mUnlocked,
            progressFraction: Double(min(flowStats.longestOpenFlowSeconds, 300)) / 300.0,
            progressLabel: flow5mUnlocked ? "5m+ reached" : "\(flowStats.longestOpenFlowSeconds / 60)m / 5m"
        ))

        // 3. Flow 10 Minutes (Deep Current)
        let flow10mUnlocked = flowStats.longestOpenFlowSeconds >= 600 || flowStats.openFlow10MinCount >= 1
        marks.append(CraftMark(
            id: "flow_10m",
            title: "Deep Current",
            detail: "Stay in Open Flow for 10+ unbroken minutes.",
            category: .flowAndRhythm,
            iconName: "water.waves",
            isUnlocked: flow10mUnlocked,
            progressFraction: Double(min(flowStats.longestOpenFlowSeconds, 600)) / 600.0,
            progressLabel: flow10mUnlocked ? "10m+ reached" : "\(flowStats.longestOpenFlowSeconds / 60)m / 10m"
        ))

        // 4. Flow 20 Minutes (Timeless State)
        let flow20mUnlocked = flowStats.longestOpenFlowSeconds >= 1200
        marks.append(CraftMark(
            id: "flow_20m",
            title: "Timeless State",
            detail: "Stay in Open Flow for 20+ unbroken minutes.",
            category: .flowAndRhythm,
            iconName: "infinity",
            isUnlocked: flow20mUnlocked,
            progressFraction: Double(min(flowStats.longestOpenFlowSeconds, 1200)) / 1200.0,
            progressLabel: flow20mUnlocked ? "20m+ reached" : "\(flowStats.longestOpenFlowSeconds / 60)m / 20m"
        ))

        // 5. 5x Five-Minute Flows (Rhythm Keeper)
        let flow5xCount = flowStats.openFlow5MinCount
        marks.append(CraftMark(
            id: "flow_5m_x5",
            title: "Rhythm Keeper",
            detail: "Complete 5 Open Flow sessions of 5+ minutes.",
            category: .flowAndRhythm,
            iconName: "waveform.path.ecg",
            isUnlocked: flow5xCount >= 5,
            progressFraction: Double(min(flow5xCount, 5)) / 5.0,
            progressLabel: "\(min(flow5xCount, 5)) / 5"
        ))

        // 6. 10x Five-Minute Flows (Flow Master)
        marks.append(CraftMark(
            id: "flow_5m_x10",
            title: "Flow Master",
            detail: "Complete 10 Open Flow sessions of 5+ minutes.",
            category: .flowAndRhythm,
            iconName: "sparkles",
            isUnlocked: flow5xCount >= 10,
            progressFraction: Double(min(flow5xCount, 10)) / 10.0,
            progressLabel: "\(min(flow5xCount, 10)) / 10"
        ))

        // 7. 500-Word Flow
        let bestFlowWords = max(flowStats.bestOpenFlowWords, flowStats.bestSprint5MinWords)
        marks.append(CraftMark(
            id: "flow_500w",
            title: "Torrent of Ink",
            detail: "Write 500+ words in a single Flow or Sprint session.",
            category: .flowAndRhythm,
            iconName: "drop.halffull",
            isUnlocked: bestFlowWords >= 500,
            progressFraction: Double(min(bestFlowWords, 500)) / 500.0,
            progressLabel: "\(min(bestFlowWords, 500)) / 500w"
        ))

        // 8. Sprint Habit (5 sprints)
        let sprintCount = flowStats.totalSprintSessions
        marks.append(CraftMark(
            id: "sprint_x5",
            title: "Sprint Habit",
            detail: "Complete 5 five-minute Sprint sessions.",
            category: .flowAndRhythm,
            iconName: "timer",
            isUnlocked: sprintCount >= 5,
            progressFraction: Double(min(sprintCount, 5)) / 5.0,
            progressLabel: "\(min(sprintCount, 5)) / 5"
        ))

        // 9. Sprint Veteran (15 sprints)
        marks.append(CraftMark(
            id: "sprint_x15",
            title: "Sprint Veteran",
            detail: "Complete 15 five-minute Sprint sessions.",
            category: .flowAndRhythm,
            iconName: "flame.fill",
            isUnlocked: sprintCount >= 15,
            progressFraction: Double(min(sprintCount, 15)) / 15.0,
            progressLabel: "\(min(sprintCount, 15)) / 15"
        ))

        // 10. Deep Dive (1,500+ words in one day)
        let maxSingleDayEntry = nonEmptyEntries.max { $0.wordCount < $1.wordCount }
        let maxDayWords = maxSingleDayEntry?.wordCount ?? 0
        marks.append(CraftMark(
            id: "deep_dive",
            title: "Deep Dive",
            detail: "Write 1,500+ words in a single day.",
            category: .flowAndRhythm,
            iconName: "text.justify.leading",
            isUnlocked: maxDayWords >= 1500,
            progressFraction: Double(min(maxDayWords, 1500)) / 1500.0,
            progressLabel: "\(min(maxDayWords, 1500)) / 1,500w",
            unlockedDay: maxDayWords >= 1500 ? nonEmptyEntries.first(where: { $0.wordCount >= 1500 })?.day : nil
        ))

        // MARK: II. Honesty & Depth (4 marks)

        // 11. Weathering the Storm
        let stormEntry = nonEmptyEntries.first { entry in
            guard let score = entry.mood?.score else { return false }
            return score <= 2 && entry.wordCount >= 250
        }
        marks.append(CraftMark(
            id: "weathering_storm",
            title: "Weathering the Storm",
            detail: "Write 250+ honest words on a Rough or Low mood day.",
            category: .honestyAndDepth,
            iconName: "cloud.rain.fill",
            isUnlocked: stormEntry != nil,
            progressFraction: stormEntry != nil ? 1.0 : 0.0,
            progressLabel: stormEntry != nil ? "Unlocked" : "0 / 1",
            unlockedDay: stormEntry?.day
        ))

        // 12. Full Spectrum (all 5 mood levels logged)
        let loggedMoods = Set(allEntries.compactMap { $0.mood?.score })
        marks.append(CraftMark(
            id: "full_spectrum",
            title: "Full Spectrum",
            detail: "Log all 5 mood levels across your journal.",
            category: .honestyAndDepth,
            iconName: "sun.haze.fill",
            isUnlocked: loggedMoods.count >= 5,
            progressFraction: Double(loggedMoods.count) / 5.0,
            progressLabel: "\(loggedMoods.count) / 5 moods"
        ))

        // 13. Unfiltered (low backspace flow session)
        marks.append(CraftMark(
            id: "unfiltered",
            title: "Unfiltered",
            detail: "Finish a 150+ word Flow or Sprint with under 10% backspacing.",
            category: .honestyAndDepth,
            iconName: "pencil.and.outline",
            isUnlocked: flowStats.unfilteredSessionsCount >= 1,
            progressFraction: flowStats.unfilteredSessionsCount >= 1 ? 1.0 : 0.0,
            progressLabel: flowStats.unfilteredSessionsCount >= 1 ? "\(flowStats.unfilteredSessionsCount)x" : "0 / 1"
        ))

        // 14. Prompt Explorer (5 distinct prompt categories)
        var promptCategories = Set<String>()
        for entry in allEntries {
            if let used = entry.promptUsed {
                if let cat = promptCategoriesByID[used.id] {
                    promptCategories.insert(cat.rawValue)
                } else {
                    // Fallback: infer category prefix from prompt ID (e.g. "stoic-001" -> "stoic")
                    let prefix = used.id.split(separator: "-").first.map(String.init) ?? used.id
                    promptCategories.insert(prefix)
                }
            }
        }
        marks.append(CraftMark(
            id: "prompt_explorer",
            title: "Prompt Explorer",
            detail: "Answer prompts from 5 different categories.",
            category: .honestyAndDepth,
            iconName: "lightbulb.max.fill",
            isUnlocked: promptCategories.count >= 5,
            progressFraction: Double(min(promptCategories.count, 5)) / 5.0,
            progressLabel: "\(min(promptCategories.count, 5)) / 5"
        ))

        // MARK: III. Ritual & Reflection (5 marks)

        // 15. Wax & Paper (seal first page)
        let firstSealed = allEntries.filter { $0.sealedAt != nil }.sorted { $0.day < $1.day }.first
        marks.append(CraftMark(
            id: "wax_and_paper",
            title: "Wax & Paper",
            detail: "Seal your first page with the closing ritual.",
            category: .ritualAndReflection,
            iconName: "seal.fill",
            isUnlocked: firstSealed != nil,
            progressFraction: firstSealed != nil ? 1.0 : 0.0,
            progressLabel: firstSealed != nil ? "Unlocked" : "0 / 1",
            unlockedDay: firstSealed?.day
        ))

        // 16. Saturday Archivist (4 Saturday Reviews)
        let satReviews = allEntries.filter { $0.saturdayReviewCompleted }.sorted { $0.day < $1.day }
        marks.append(CraftMark(
            id: "saturday_archivist",
            title: "Saturday Archivist",
            detail: "Complete 4 Guided Saturday Reviews.",
            category: .ritualAndReflection,
            iconName: "sparkles.rectangle.stack.fill",
            isUnlocked: satReviews.count >= 4,
            progressFraction: Double(min(satReviews.count, 4)) / 4.0,
            progressLabel: "\(min(satReviews.count, 4)) / 4",
            unlockedDay: satReviews.count >= 4 ? satReviews[3].day : nil
        ))

        // 17. Full Circle (revisit On This Day & write on same day)
        let writtenDayStrings = Set(nonEmptyEntries.map { $0.day.isoString })
        let fullCircleDays = flowStats.revisitedOnThisDayDates.filter { writtenDayStrings.contains($0) }
        marks.append(CraftMark(
            id: "full_circle",
            title: "Full Circle",
            detail: "Revisit an On This Day memory and write on the same day.",
            category: .ritualAndReflection,
            iconName: "clock.arrow.circlepath",
            isUnlocked: !fullCircleDays.isEmpty,
            progressFraction: fullCircleDays.isEmpty ? 0.0 : 1.0,
            progressLabel: fullCircleDays.isEmpty ? "0 / 1" : "Unlocked",
            unlockedDay: fullCircleDays.first.flatMap { LocalDay(isoString: $0) }
        ))

        // 18. Dawn Chorus (write before 8:00 AM)
        let dawnEntry = nonEmptyEntries.first { entry in
            let hour = calendar.component(.hour, from: entry.createdAt)
            return hour >= 4 && hour < 8
        }
        marks.append(CraftMark(
            id: "dawn_chorus",
            title: "Dawn Chorus",
            detail: "Start a journal page before 8:00 AM.",
            category: .ritualAndReflection,
            iconName: "sunrise.fill",
            isUnlocked: dawnEntry != nil,
            progressFraction: dawnEntry != nil ? 1.0 : 0.0,
            progressLabel: dawnEntry != nil ? "Unlocked" : "0 / 1",
            unlockedDay: dawnEntry?.day
        ))

        // 19. Midnight Oil (write after 11:00 PM)
        let nightEntry = nonEmptyEntries.first { entry in
            let createdHour = calendar.component(.hour, from: entry.createdAt)
            let updatedHour = calendar.component(.hour, from: entry.updatedAt)
            return createdHour >= 23 || createdHour < 4 || updatedHour >= 23 || updatedHour < 4
        }
        marks.append(CraftMark(
            id: "midnight_oil",
            title: "Midnight Oil",
            detail: "Write a quiet reflection after 11:00 PM.",
            category: .ritualAndReflection,
            iconName: "moon.stars.fill",
            isUnlocked: nightEntry != nil,
            progressFraction: nightEntry != nil ? 1.0 : 0.0,
            progressLabel: nightEntry != nil ? "Unlocked" : "0 / 1",
            unlockedDay: nightEntry?.day
        ))

        // MARK: IV. Craft & Identity (4 marks)

        // 20. Bilingual Weaver (Hebrew + English in one entry)
        let bilingualEntry = nonEmptyEntries.first { containsBothHebrewAndLatin($0.body + " " + $0.title) }
        marks.append(CraftMark(
            id: "bilingual_weaver",
            title: "Bilingual Weaver",
            detail: "Weave both Hebrew (RTL) and English (LTR) in a single entry.",
            category: .craftAndIdentity,
            iconName: "character.book.closed.fill",
            isUnlocked: bilingualEntry != nil,
            progressFraction: bilingualEntry != nil ? 1.0 : 0.0,
            progressLabel: bilingualEntry != nil ? "Unlocked" : "0 / 1",
            unlockedDay: bilingualEntry?.day
        ))

        // 21. Moment Keeper (3+ timestamped moments in a single day)
        let momentEntry = nonEmptyEntries.first { countTimestampedMoments(in: $0.body) >= 3 }
        marks.append(CraftMark(
            id: "moment_keeper",
            title: "Moment Keeper",
            detail: "Capture 3+ timestamped moments in a single day.",
            category: .craftAndIdentity,
            iconName: "clock.badge.checkmark",
            isUnlocked: momentEntry != nil,
            progressFraction: momentEntry != nil ? 1.0 : 0.0,
            progressLabel: momentEntry != nil ? "Unlocked" : "0 / 1",
            unlockedDay: momentEntry?.day
        ))

        // 22. Visual Storyteller (photos across 10 different days)
        let mediaDays = Set(allEntries.filter { !$0.referencedMediaRelativePaths.isEmpty }.map(\.day))
        marks.append(CraftMark(
            id: "visual_storyteller",
            title: "Visual Storyteller",
            detail: "Attach photos across 10 different days.",
            category: .craftAndIdentity,
            iconName: "photo.stack.fill",
            isUnlocked: mediaDays.count >= 10,
            progressFraction: Double(min(mediaDays.count, 10)) / 10.0,
            progressLabel: "\(min(mediaDays.count, 10)) / 10 days"
        ))

        // 23. Cartographer (5 distinct locations)
        let distinctLocations = Set(
            allEntries.compactMap { $0.location?.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
                .filter { !$0.isEmpty }
        )
        marks.append(CraftMark(
            id: "cartographer",
            title: "Cartographer",
            detail: "Journal from 5 different locations.",
            category: .craftAndIdentity,
            iconName: "map.fill",
            isUnlocked: distinctLocations.count >= 5,
            progressFraction: Double(min(distinctLocations.count, 5)) / 5.0,
            progressLabel: "\(min(distinctLocations.count, 5)) / 5 places"
        ))

        // MARK: V. Consistency & Legacy (3 marks)

        // 24. Habit Alchemist (all scheduled habits done on a Full Page day)
        let alchemistEntry = primaryEntries.first { entry in
            guard entry.wordGoalMet else { return false }
            let scheduled = activeHabits.filter { $0.isScheduled(on: entry.day, calendar: calendar) }
            guard !scheduled.isEmpty else { return false }
            return scheduled.allSatisfy { entry.habits[$0.id] == true }
        }
        marks.append(CraftMark(
            id: "habit_alchemist",
            title: "Habit Alchemist",
            detail: "Complete all scheduled habits on the same day as a Full Page.",
            category: .consistencyAndLegacy,
            iconName: "checkmark.seal.fill",
            isUnlocked: alchemistEntry != nil,
            progressFraction: alchemistEntry != nil ? 1.0 : 0.0,
            progressLabel: alchemistEntry != nil ? "Unlocked" : "0 / 1",
            unlockedDay: alchemistEntry?.day
        ))

        // 25. Seven-Day Cadence
        let bestStreak = max(streaks.currentWritingStreak, streaks.longestWritingStreak)
        marks.append(CraftMark(
            id: "seven_day_cadence",
            title: "Seven-Day Cadence",
            detail: "Reach a 7-day writing streak.",
            category: .consistencyAndLegacy,
            iconName: "calendar.badge.checkmark",
            isUnlocked: bestStreak >= 7,
            progressFraction: Double(min(bestStreak, 7)) / 7.0,
            progressLabel: "\(min(bestStreak, 7)) / 7 days"
        ))

        // 26. First Bound Volume (15+ days or 10,000+ words in one calendar month)
        let qualifyingVolume = boundVolumes.first { $0.entryCount >= 15 || $0.totalWords >= 10_000 }
        let bestVolumeProgress = boundVolumes.map { vol in
            max(Double(vol.entryCount) / 15.0, Double(vol.totalWords) / 10_000.0)
        }.max() ?? 0.0
        marks.append(CraftMark(
            id: "first_bound_volume",
            title: "First Bound Volume",
            detail: "Write 15+ days or 10,000+ words in a single calendar month.",
            category: .consistencyAndLegacy,
            iconName: "books.vertical.fill",
            isUnlocked: qualifyingVolume != nil,
            progressFraction: min(1.0, bestVolumeProgress),
            progressLabel: qualifyingVolume != nil ? qualifyingVolume!.monthLabel : "\(Int((min(1.0, bestVolumeProgress) * 100).rounded()))%",
            unlockedDay: qualifyingVolume?.lastDay
        ))

        // Preserve any previously unlocked Craft Marks so later edits or newly added habits never revoke earned stamps.
        guard !flowStats.unlockedCraftMarkDates.isEmpty else { return marks }
        return marks.map { mark in
            if !mark.isUnlocked, let savedISO = flowStats.unlockedCraftMarkDates[mark.id] {
                return CraftMark(
                    id: mark.id,
                    title: mark.title,
                    detail: mark.detail,
                    category: mark.category,
                    iconName: mark.iconName,
                    isUnlocked: true,
                    progressFraction: 1.0,
                    progressLabel: "Unlocked",
                    unlockedDay: LocalDay(isoString: savedISO)
                )
            }
            return mark
        }
    }

    // MARK: - Helpers

    public static func containsBothHebrewAndLatin(_ text: String) -> Bool {
        var hasHebrew = false
        var hasLatin = false
        for scalar in text.unicodeScalars {
            if (0x0590...0x05FF).contains(scalar.value) {
                hasHebrew = true
            } else if (0x0041...0x005A).contains(scalar.value) || (0x0061...0x007A).contains(scalar.value) {
                hasLatin = true
            }
            if hasHebrew && hasLatin { return true }
        }
        return false
    }

    public static func countTimestampedMoments(in markdown: String) -> Int {
        guard let regex = try? NSRegularExpression(pattern: #"(?m)^###\s+\d{1,2}:\d{2}\s*$"#) else {
            return 0
        }
        let range = NSRange(markdown.startIndex..<markdown.endIndex, in: markdown)
        return regex.numberOfMatches(in: markdown, range: range)
    }
}
