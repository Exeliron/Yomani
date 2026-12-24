import Foundation

/// Builds instant, 100% offline Mirror Card data when sealing a journal page:
/// Daily Wins earned, a resonant Vault Echo from an older entry, and a concise craft snapshot.
public enum MirrorInsightEngine {

    public static func buildMirrorCard(
        for entry: JournalEntry,
        allEntries: [JournalEntry],
        bookMilestones: BookMilestoneStatus,
        newlyUnlockedMarks: [CraftMark] = []
    ) -> MirrorCardData {
        let wins = CraftMarksEngine.dailyWins(for: entry)
        let echo = findVaultEcho(for: entry, in: allEntries)
        let snapshot = buildCraftSnapshot(for: entry, bookMilestones: bookMilestones)

        return MirrorCardData(
            entryID: entry.id,
            day: entry.day,
            wordCount: entry.wordCount,
            dailyWins: wins,
            vaultEcho: echo,
            craftSnapshot: snapshot,
            newlyUnlockedMarks: newlyUnlockedMarks
        )
    }

    /// Finds the most meaningful older entry (>= 14 days earlier) to echo back to the writer:
    /// Priority 1: On This Day in a previous year.
    /// Priority 2: Older entry sharing at least one tag.
    /// Priority 3: Older entry with the same mood score.
    public static func findVaultEcho(for entry: JournalEntry, in allEntries: [JournalEntry]) -> VaultEcho? {
        let cutoff = entry.day.adding(days: -14)
        let candidates = allEntries.filter { candidate in
            candidate.id != entry.id &&
            candidate.day <= cutoff &&
            candidate.wordCount >= 30 &&
            !cleanExcerpt(from: candidate.body).isEmpty
        }
        guard !candidates.isEmpty else { return nil }

        // 1. On This Day (same month & day, previous year)
        if let onThisDay = candidates
            .filter({ $0.day.month == entry.day.month && $0.day.day == entry.day.day && $0.day.year < entry.day.year })
            .sorted(by: { $0.day > $1.day })
            .first {
            let years = entry.day.year - onThisDay.day.year
            let reason = years == 1 ? "On this day 1 year ago" : "On this day \(years) years ago"
            return VaultEcho(
                entryID: onThisDay.id,
                day: onThisDay.day,
                title: onThisDay.displayTitle,
                excerpt: cleanExcerpt(from: onThisDay.body),
                reason: reason
            )
        }

        // 2. Shared tag with an older entry
        let currentTags = Set(entry.tags.map { $0.lowercased() })
        if !currentTags.isEmpty {
            let taggedMatches = candidates.compactMap { candidate -> (JournalEntry, String)? in
                let overlap = candidate.tags.first { currentTags.contains($0.lowercased()) }
                return overlap.map { (candidate, $0) }
            }
            if let pick = taggedMatches.sorted(by: { $0.0.day > $1.0.day }).first {
                return VaultEcho(
                    entryID: pick.0.id,
                    day: pick.0.day,
                    title: pick.0.displayTitle,
                    excerpt: cleanExcerpt(from: pick.0.body),
                    reason: "Echo via #\(pick.1)"
                )
            }
        }

        // 3. Same mood score from an older entry
        if let mood = entry.mood {
            if let moodMatch = candidates
                .filter({ $0.mood?.score == mood.score })
                .sorted(by: { $0.day > $1.day })
                .first {
                return VaultEcho(
                    entryID: moodMatch.id,
                    day: moodMatch.day,
                    title: moodMatch.displayTitle,
                    excerpt: cleanExcerpt(from: moodMatch.body),
                    reason: "Another \(mood.title.lowercased()) day"
                )
            }
        }

        // 4. Fallback: most recent older starred or substantial entry
        if let starred = candidates.filter(\.starred).sorted(by: { $0.day > $1.day }).first ?? candidates.first {
            return VaultEcho(
                entryID: starred.id,
                day: starred.day,
                title: starred.displayTitle,
                excerpt: cleanExcerpt(from: starred.body),
                reason: "From your archive"
            )
        }
        return nil
    }

    private static func buildCraftSnapshot(
        for entry: JournalEntry,
        bookMilestones: BookMilestoneStatus
    ) -> String {
        if let next = bookMilestones.nextMilestone {
            let remaining = max(0, next.targetWords - bookMilestones.totalWords)
            if remaining == 0 {
                return "You crossed the \(next.title) milestone (\(next.targetWords.formatted()) words)."
            }
            return "\(entry.wordCount.formatted()) words sealed today · \(remaining.formatted()) words to \(next.title)."
        }
        return "\(entry.wordCount.formatted()) words sealed today · \(bookMilestones.totalWords.formatted()) lifetime words."
    }

    private static func cleanExcerpt(from markdown: String) -> String {
        let lines = markdown
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { line in
                !line.isEmpty &&
                !line.hasPrefix("### ") &&
                !line.hasPrefix("![") &&
                !line.hasPrefix(">") &&
                !line.hasPrefix("---")
            }
        let joined = lines.prefix(2).joined(separator: " ")
        if joined.count <= 200 { return joined }
        let idx = joined.index(joined.startIndex, offsetBy: 197)
        return String(joined[..<idx]).trimmingCharacters(in: .whitespaces) + "…"
    }
}
