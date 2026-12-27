import Foundation

/// Aggregates a Sunday–Saturday week (or configurable review weekday) for the Guided Saturday Review ritual.
public enum SaturdayReviewEngine {
    /// Returns the 7-day range ending on `reviewDay` (e.g., Sunday through Saturday when `reviewDay` is Saturday).
    public static func weekRange(endingOn reviewDay: LocalDay) -> (start: LocalDay, end: LocalDay) {
        (reviewDay.adding(days: -6), reviewDay)
    }

    public static func isReviewDay(_ day: LocalDay, reviewWeekday: Int = 7, calendar: Calendar = .current) -> Bool {
        day.weekday(calendar: calendar) == reviewWeekday
    }

    public static func buildDigest(
        reviewDay: LocalDay,
        primaryEntries: [JournalEntry],
        habits: [HabitDefinition],
        mediaResolver: (JournalEntry, String) -> URL?
    ) -> SaturdayReviewDigest {
        let (start, end) = weekRange(endingOn: reviewDay)
        let weekEntries = primaryEntries
            .filter { $0.day >= start && $0.day <= end }
            .sorted { $0.day < $1.day }
        let byDay = Dictionary(
            weekEntries.map { ($0.day, $0) },
            uniquingKeysWith: { first, second in first.updatedAt >= second.updatedAt ? first : second }
        )
        let dedupedEntries = byDay.values.sorted { $0.day < $1.day }

        let totalWords = dedupedEntries.reduce(0) { $0 + $1.wordCount }
        let daysWritten = dedupedEntries.filter { $0.wordCount > 0 }.count
        let goalDaysHit = dedupedEntries.filter { $0.wordGoalMet }.count

        var moodByDay: [(LocalDay, Int?)] = []
        var moodScores: [Int] = []
        for offset in 0...6 {
            let d = start.adding(days: offset)
            let score = byDay[d]?.mood?.score
            moodByDay.append((d, score))
            if let score { moodScores.append(score) }
        }
        let averageMood: Double? = moodScores.isEmpty
            ? nil
            : Double(moodScores.reduce(0, +)) / Double(moodScores.count)

        let activeHabits = habits.filter { !$0.isArchived }
        let habitSummary: [(HabitDefinition, Int, Int)] = activeHabits.map { habit in
            var scheduled = 0
            var completed = 0
            for offset in 0...6 {
                let d = start.adding(days: offset)
                if habit.isScheduled(on: d) {
                    scheduled += 1
                    if byDay[d]?.habits[habit.id] == true {
                        completed += 1
                    }
                }
            }
            return (habit, completed, scheduled)
        }

        var mediaItems: [EntryMediaItem] = []
        for entry in dedupedEntries {
            for rel in entry.referencedMediaRelativePaths {
                if let resolved = mediaResolver(entry, rel) {
                    mediaItems.append(EntryMediaItem(
                        entryID: entry.id,
                        journalID: entry.journalID,
                        day: entry.day,
                        fileURL: resolved,
                        relativePath: rel
                    ))
                }
            }
        }

        let starred = dedupedEntries.filter { $0.starred }

        return SaturdayReviewDigest(
            weekStart: start,
            weekEnd: end,
            entries: dedupedEntries,
            totalWords: totalWords,
            daysWritten: daysWritten,
            goalDaysHit: goalDaysHit,
            averageMood: averageMood,
            moodByDay: moodByDay,
            habitCompletionSummary: habitSummary,
            mediaItems: mediaItems,
            starredHighlights: starred
        )
    }

    public static func formatMarkdownSection(
        digest: SaturdayReviewDigest,
        biggestWin: String,
        hardestMoment: String,
        nextWeekFocus: String,
        aiSummary: String? = nil,
        wordGoal: Int = 750,
        reviewTitle: String = "Saturday Review"
    ) -> String {
        var lines: [String] = []
        lines.append("## \(reviewTitle) (\(digest.weekStart.isoString) – \(digest.weekEnd.isoString))")
        var stats = "**Week Snapshot:** \(digest.totalWords) words across \(digest.daysWritten)/7 days • \(digest.goalDaysHit) full \(wordGoal)-word days"
        if let avg = digest.averageMood {
            stats += String(format: " • Avg mood %.1f/5", avg)
        }
        lines.append(stats)

        if !digest.habitCompletionSummary.isEmpty {
            let habitStr = digest.habitCompletionSummary
                .filter { $0.2 > 0 }
                .map { "\($0.0.title): \($0.1)/\($0.2)" }
                .joined(separator: " · ")
            if !habitStr.isEmpty {
                lines.append("**Habits:** \(habitStr)")
            }
        }

        lines.append("")
        lines.append("**Biggest Win / Brightest Moment:**")
        lines.append(biggestWin.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "—" : biggestWin.trimmingCharacters(in: .whitespacesAndNewlines))
        lines.append("")
        lines.append("**What Felt Hardest or Drained Energy:**")
        lines.append(hardestMoment.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "—" : hardestMoment.trimmingCharacters(in: .whitespacesAndNewlines))
        lines.append("")
        lines.append("**One Clear Focus for Next Week:**")
        lines.append(nextWeekFocus.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "—" : nextWeekFocus.trimmingCharacters(in: .whitespacesAndNewlines))

        if let aiSummary, !aiSummary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            lines.append("")
            lines.append("**Weekly Themes (Opt-In AI):**")
            lines.append(aiSummary.trimmingCharacters(in: .whitespacesAndNewlines))
        }

        return lines.joined(separator: "\n")
    }
}
