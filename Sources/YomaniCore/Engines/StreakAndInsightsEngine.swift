import Foundation

/// Computes forgiving dual streaks, annual heatmaps, Habit analytics, and Mood x Habit correlations.
public enum StreakAndInsightsEngine {
    public static func buildSnapshot(
        allEntries: [JournalEntry],
        primaryJournalID: String,
        habits: [HabitDefinition],
        forgivingRestDaysPerWeek: Int = 1,
        flowStats: FlowStats = FlowStats(),
        promptCategoriesByID: [String: PromptCategory] = [:],
        today: LocalDay = LocalDay.logicalToday()
    ) -> InsightsSnapshot {
        let primaryEntries = allEntries.filter { $0.journalID == primaryJournalID }
        let byDay = Dictionary(
            primaryEntries.map { ($0.day, $0) },
            uniquingKeysWith: { first, second in first.updatedAt >= second.updatedAt ? first : second }
        )

        let writtenDays = Set(primaryEntries.filter { $0.wordCount > 0 }.map(\.day))
        let goalDays = Set(primaryEntries.filter { $0.wordGoalMet }.map(\.day))

        let (curWrite, maxWrite) = computeForgivingStreak(
            activeDays: writtenDays,
            today: today,
            restDaysPerWeek: forgivingRestDaysPerWeek
        )
        let (curGoal, maxGoal) = computeForgivingStreak(
            activeDays: goalDays,
            today: today,
            restDaysPerWeek: forgivingRestDaysPerWeek
        )

        let totalPrimaryWords = primaryEntries.reduce(0) { $0 + $1.wordCount }
        let avgWords = primaryEntries.isEmpty ? 0 : totalPrimaryWords / primaryEntries.count

        let streaks = StreakSummary(
            currentWritingStreak: curWrite,
            longestWritingStreak: maxWrite,
            currentGoalStreak: curGoal,
            longestGoalStreak: maxGoal,
            totalEntries: primaryEntries.count,
            totalGoalDays: goalDays.count,
            averageWordCount: avgWords
        )

        let bookMilestones = WordCountEngine.bookMilestoneStatus(entries: allEntries, currentYear: today.year)
        let boundVolumes = WordCountEngine.buildBoundVolumes(entries: allEntries)
        let craftMarks = CraftMarksEngine.evaluateAll(
            allEntries: allEntries,
            primaryJournalID: primaryJournalID,
            habits: habits,
            streaks: streaks,
            boundVolumes: boundVolumes,
            flowStats: flowStats,
            promptCategoriesByID: promptCategoriesByID
        )

        // Build 180-day heatmap cells
        let activeHabits = habits.filter { !$0.isArchived }
        var heatmapCells: [DailyHeatmapCell] = []
        for offset in stride(from: -179, through: 0, by: 1) {
            let day = today.adding(days: offset)
            let entry = byDay[day]
            let scheduled = activeHabits.filter { $0.isScheduled(on: day) }
            let completedCount = scheduled.filter { entry?.habits[$0.id] == true }.count
            let ratio = scheduled.isEmpty ? 0 : Double(completedCount) / Double(scheduled.count)

            heatmapCells.append(DailyHeatmapCell(
                day: day,
                wordCount: entry?.wordCount ?? 0,
                goalMet: entry?.wordGoalMet ?? false,
                moodScore: entry?.mood?.score,
                habitRatio: ratio
            ))
        }

        // Habit insights + Mood x Habit correlations
        let habitInsights: [HabitInsight] = activeHabits.map { habit in
            let completedDays = Set(primaryEntries.filter { $0.habits[habit.id] == true }.map(\.day))
            let (hCur, hMax) = computeHabitStreak(habit: habit, completedDays: completedDays, today: today)

            var scheduled30 = 0
            var done30 = 0
            for offset in stride(from: -29, through: 0, by: 1) {
                let d = today.adding(days: offset)
                if habit.isScheduled(on: d) {
                    scheduled30 += 1
                    if completedDays.contains(d) { done30 += 1 }
                }
            }
            let rate30 = scheduled30 == 0 ? 0 : Double(done30) / Double(scheduled30)

            let moodEntries = primaryEntries.filter { $0.mood != nil && habit.isScheduled(on: $0.day) }
            let moodsDone = moodEntries.filter { $0.habits[habit.id] == true }.compactMap { $0.mood?.score }
            let moodsSkipped = moodEntries.filter { $0.habits[habit.id] != true }.compactMap { $0.mood?.score }

            let avgDone = moodsDone.count >= 2 ? Double(moodsDone.reduce(0, +)) / Double(moodsDone.count) : nil
            let avgSkipped = moodsSkipped.count >= 2 ? Double(moodsSkipped.reduce(0, +)) / Double(moodsSkipped.count) : nil

            return HabitInsight(
                habit: habit,
                currentStreak: hCur,
                longestStreak: hMax,
                completionRate30d: rate30,
                completedDays: completedDays,
                avgMoodWhenDone: avgDone,
                avgMoodWhenSkipped: avgSkipped
            )
        }

        // Mood trend (last 90 days)
        let cutoff90 = today.adding(days: -90)
        let moodSeries = primaryEntries
            .filter { $0.day >= cutoff90 && $0.mood != nil }
            .sorted { $0.day < $1.day }
            .compactMap { entry -> (LocalDay, Int)? in
                guard let score = entry.mood?.score else { return nil }
                return (entry.day, score)
            }

        // Top tags & locations across all entries
        var tagCounts: [String: Int] = [:]
        var locCounts: [String: Int] = [:]
        for entry in allEntries {
            for tag in entry.tags {
                tagCounts[tag, default: 0] += 1
            }
            if let loc = entry.location?.name, !loc.isEmpty {
                locCounts[loc, default: 0] += 1
            }
        }

        let topTags = tagCounts.sorted { $0.value > $1.value }.prefix(12).map { ($0.key, $0.value) }
        let topLocations = locCounts.sorted { $0.value > $1.value }.prefix(8).map { ($0.key, $0.value) }

        return InsightsSnapshot(
            streaks: streaks,
            bookMilestones: bookMilestones,
            boundVolumes: boundVolumes,
            craftMarks: craftMarks,
            habitInsights: habitInsights,
            heatmapCells: heatmapCells,
            moodSeries: moodSeries,
            topTags: Array(topTags),
            topLocations: Array(topLocations)
        )
    }

    /// Forgiving streak calculation: allows up to `restDaysPerWeek` missed days inside any rolling 7-day span.
    public static func computeForgivingStreak(
        activeDays: Set<LocalDay>,
        today: LocalDay,
        restDaysPerWeek: Int
    ) -> (current: Int, longest: Int) {
        guard !activeDays.isEmpty else { return (0, 0) }
        let grace = max(0, min(restDaysPerWeek, 2))

        // Current streak walks backward from today (or yesterday if today isn't done yet).
        let anchor = activeDays.contains(today) ? today : today.adding(days: -1)
        if !activeDays.contains(anchor) && grace == 0 {
            let longest = computeLongestStreak(activeDays: activeDays, grace: grace)
            return (0, longest)
        }

        var currentCount = 0
        var recentWindowMisses: [Bool] = [] // sliding window of up to 7 days
        var windowMissCount = 0
        var cursor = anchor
        let earliest = activeDays.min() ?? today

        while cursor >= earliest {
            let isActive = activeDays.contains(cursor)
            let isMiss = !isActive
            recentWindowMisses.append(isMiss)
            if isMiss { windowMissCount += 1 }
            if recentWindowMisses.count > 7 {
                if recentWindowMisses.removeFirst() {
                    windowMissCount -= 1
                }
            }
            if windowMissCount > grace {
                break
            }
            if isActive {
                currentCount += 1
            }
            cursor = cursor.adding(days: -1)
        }

        let longest = max(currentCount, computeLongestStreak(activeDays: activeDays, grace: grace))
        return (currentCount, longest)
    }

    private static func computeLongestStreak(activeDays: Set<LocalDay>, grace: Int) -> Int {
        guard let first = activeDays.min(), let last = activeDays.max() else { return 0 }
        var best = 0
        var run = 0
        var recentWindowMisses: [Bool] = []
        var windowMissCount = 0
        var cursor = first

        while cursor <= last {
            let isActive = activeDays.contains(cursor)
            let isMiss = !isActive
            recentWindowMisses.append(isMiss)
            if isMiss { windowMissCount += 1 }
            if recentWindowMisses.count > 7 {
                if recentWindowMisses.removeFirst() {
                    windowMissCount -= 1
                }
            }
            if windowMissCount > grace {
                // Streak broke: reset run and keep only the current day in the fresh window
                run = 0
                recentWindowMisses = [isMiss]
                windowMissCount = isMiss ? 1 : 0
            } else if isActive {
                run += 1
                best = max(best, run)
            }
            cursor = cursor.adding(days: 1)
        }
        return best
    }

    private static func computeHabitStreak(
        habit: HabitDefinition,
        completedDays: Set<LocalDay>,
        today: LocalDay
    ) -> (current: Int, longest: Int) {
        guard !completedDays.isEmpty else { return (0, 0) }
        let earliest = completedDays.min() ?? today

        var current = 0
        var cursor = today
        // If today is scheduled but not done yet, start checking from yesterday so streak isn't prematurely 0 mid-day.
        if habit.isScheduled(on: today) && !completedDays.contains(today) {
            cursor = today.adding(days: -1)
        }
        while cursor >= earliest {
            if habit.isScheduled(on: cursor) {
                if completedDays.contains(cursor) {
                    current += 1
                } else {
                    break
                }
            }
            cursor = cursor.adding(days: -1)
        }

        var best = current
        var run = 0
        var walk = earliest
        while walk <= today {
            if habit.isScheduled(on: walk) {
                if completedDays.contains(walk) {
                    run += 1
                    best = max(best, run)
                } else {
                    run = 0
                }
            }
            walk = walk.adding(days: 1)
        }
        return (current, best)
    }
}
