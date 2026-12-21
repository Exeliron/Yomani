import Foundation
import NaturalLanguage

/// Handles Unicode-accurate Hebrew + English word counting, 3 stepping-stone checkpoints,
/// and Book-Length Lifetime Milestones.
public enum WordCountEngine {
    /// Counts real words in Markdown body using NLTokenizer (accurate for English, Hebrew, and mixed RTL/LTR),
    /// excluding image/link URLs and raw Markdown punctuation markers.
    public static func countWords(in markdown: String) -> Int {
        guard !markdown.isEmpty else { return 0 }
        let cleaned = stripMarkdownNoise(markdown)
        let tokenizer = NLTokenizer(unit: .word)
        tokenizer.string = cleaned
        var count = 0
        tokenizer.enumerateTokens(in: cleaned.startIndex..<cleaned.endIndex) { range, _ in
            let token = cleaned[range]
            if token.contains(where: { $0.isLetter || $0.isNumber }) {
                count += 1
            }
            return true
        }
        return count
    }

    public static func progress(wordCount: Int, goal: Int = 750) -> WordGoalProgress {
        let safeGoal = max(goal, 1)
        let warmUp = max(1, Int((Double(safeGoal) / 3.0).rounded()))       // 250 for 750 goal
        let inFlow = max(warmUp + 1, Int((Double(safeGoal) * 2.0 / 3.0).rounded())) // 500 for 750 goal
        let fraction = min(1.0, Double(wordCount) / Double(safeGoal))

        let stone: WordSteppingStone
        if wordCount >= safeGoal {
            stone = .complete
        } else if wordCount >= inFlow {
            stone = .inFlow
        } else if wordCount >= warmUp {
            stone = .warmUp
        } else {
            stone = .starting
        }

        return WordGoalProgress(
            wordCount: wordCount,
            goal: safeGoal,
            fraction: fraction,
            steppingStone: stone,
            warmUpThreshold: warmUp,
            inFlowThreshold: inFlow
        )
    }

    public static func bookMilestoneStatus(entries: [JournalEntry], currentYear: Int? = nil) -> BookMilestoneStatus {
        let year = currentYear ?? Calendar.current.component(.year, from: Date())
        let totalWords = entries.reduce(0) { $0 + $1.wordCount }
        let thisYearWords = entries
            .filter { $0.day.year == year }
            .reduce(0) { $0 + $1.wordCount }

        let unlocked = BookMilestone.all.filter { totalWords >= $0.targetWords }
        let nextMilestone = BookMilestone.all.first { totalWords < $0.targetWords }

        let progressToNext: Double
        if let next = nextMilestone {
            let prevTarget = unlocked.last?.targetWords ?? 0
            let span = max(1, next.targetWords - prevTarget)
            progressToNext = min(1.0, max(0.0, Double(totalWords - prevTarget) / Double(span)))
        } else {
            progressToNext = 1.0
        }

        return BookMilestoneStatus(
            totalWords: totalWords,
            thisYearWords: thisYearWords,
            unlocked: unlocked,
            nextMilestone: nextMilestone,
            progressToNext: progressToNext,
            novelEquivalents: Double(totalWords) / 80_000.0
        )
    }

    private static func stripMarkdownNoise(_ input: String) -> String {
        var text = input
        // Remove Markdown images `![alt](url)` completely.
        if let imgRegex = try? NSRegularExpression(pattern: #"!\[[^\]]*\]\([^)]+\)"#) {
            let range = NSRange(text.startIndex..<text.endIndex, in: text)
            text = imgRegex.stringByReplacingMatches(in: text, range: range, withTemplate: " ")
        }
        // Replace links `[label](url)` with just `label`.
        if let linkRegex = try? NSRegularExpression(pattern: #"\[([^\]]+)\]\([^)]+\)"#) {
            let range = NSRange(text.startIndex..<text.endIndex, in: text)
            text = linkRegex.stringByReplacingMatches(in: text, range: range, withTemplate: "$1")
        }
        // Strip timestamp subheadings like `### 07:42` so timestamps don't inflate word count.
        if let tsRegex = try? NSRegularExpression(pattern: #"(?m)^###\s+\d{1,2}:\d{2}\s*$"#) {
            let range = NSRange(text.startIndex..<text.endIndex, in: text)
            text = tsRegex.stringByReplacingMatches(in: text, range: range, withTemplate: " ")
        }
        return text
    }
}
