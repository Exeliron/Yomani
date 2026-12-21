import Foundation

/// The 3 warm stepping-stone checkpoints inside the 750-word daily goal.
public enum WordSteppingStone: Int, CaseIterable, Sendable {
    case starting = 0
    case warmUp = 1      // 250+ words (33%)
    case inFlow = 2      // 500+ words (66%)
    case complete = 3    // 750+ words (100%)

    public var label: String {
        switch self {
        case .starting: return "Getting Started"
        case .warmUp: return "Warm-Up"
        case .inFlow: return "In Flow"
        case .complete: return "Full Page Complete"
        }
    }

    public var subtitle: String {
        switch self {
        case .starting: return "Clear the blank page — aim for 250 words first"
        case .warmUp: return "Surface noise cleared — push toward 500 words"
        case .inFlow: return "Deep honesty starts here — final stretch to goal"
        case .complete: return "Daily goal reached — keep going if you're in flow"
        }
    }

    public var accentHex: String {
        switch self {
        case .starting: return "#9A8F84"
        case .warmUp: return "#D49B3B"
        case .inFlow: return "#D16A47"
        case .complete: return "#4B8B6F"
        }
    }
}

public struct WordGoalProgress: Hashable, Sendable {
    public let wordCount: Int
    public let goal: Int
    public let fraction: Double
    public let steppingStone: WordSteppingStone
    public let warmUpThreshold: Int
    public let inFlowThreshold: Int

    public var remainingWords: Int {
        max(0, goal - wordCount)
    }

    public var isComplete: Bool {
        wordCount >= goal
    }
}

/// Real-world book-length cumulative word milestones.
public struct BookMilestone: Identifiable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let targetWords: Int
    public let iconName: String
    public let tagline: String

    public static let all: [BookMilestone] = [
        BookMilestone(id: "short_story", title: "Short Story", targetWords: 10_000, iconName: "doc.text.fill", tagline: "Your first literary chapter"),
        BookMilestone(id: "novella", title: "Novella", targetWords: 50_000, iconName: "book.closed.fill", tagline: "NaNoWriMo-length reflection"),
        BookMilestone(id: "full_novel", title: "Full Novel", targetWords: 80_000, iconName: "books.vertical.fill", tagline: "A full-length book of your life"),
        BookMilestone(id: "memoir", title: "Memoir", targetWords: 150_000, iconName: "text.book.closed.fill", tagline: "An enduring personal chronicle"),
        BookMilestone(id: "collected_works", title: "Collected Works", targetWords: 300_000, iconName: "crown.fill", tagline: "A multi-volume legacy in words")
    ]
}

public struct BookMilestoneStatus: Hashable, Sendable {
    public let totalWords: Int
    public let thisYearWords: Int
    public let unlocked: [BookMilestone]
    public let nextMilestone: BookMilestone?
    public let progressToNext: Double
    public let novelEquivalents: Double
}

public struct StreakSummary: Hashable, Sendable {
    public let currentWritingStreak: Int
    public let longestWritingStreak: Int
    public let currentGoalStreak: Int
    public let longestGoalStreak: Int
    public let totalEntries: Int
    public let totalGoalDays: Int
    public let averageWordCount: Int
}

public struct HabitInsight: Identifiable, Hashable, Sendable {
    public var id: String { habit.id }
    public let habit: HabitDefinition
    public let currentStreak: Int
    public let longestStreak: Int
    public let completionRate30d: Double
    public let completedDays: Set<LocalDay>
    public let avgMoodWhenDone: Double?
    public let avgMoodWhenSkipped: Double?

    public var moodDelta: Double? {
        guard let done = avgMoodWhenDone, let skipped = avgMoodWhenSkipped else { return nil }
        return done - skipped
    }
}

public struct DailyHeatmapCell: Identifiable, Hashable, Sendable {
    public var id: String { day.isoString }
    public let day: LocalDay
    public let wordCount: Int
    public let goalMet: Bool
    public let moodScore: Int?
    public let habitRatio: Double
}

public struct InsightsSnapshot: Hashable, Sendable {
    public let streaks: StreakSummary
    public let bookMilestones: BookMilestoneStatus
    public let habitInsights: [HabitInsight]
    public let heatmapCells: [DailyHeatmapCell]
    public let moodSeries: [(LocalDay, Int)]
    public let topTags: [(String, Int)]
    public let topLocations: [(String, Int)]

    public static func == (lhs: InsightsSnapshot, rhs: InsightsSnapshot) -> Bool {
        lhs.streaks == rhs.streaks &&
        lhs.bookMilestones == rhs.bookMilestones &&
        lhs.habitInsights == rhs.habitInsights &&
        lhs.heatmapCells == rhs.heatmapCells
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(streaks)
        hasher.combine(bookMilestones)
        hasher.combine(habitInsights)
        hasher.combine(heatmapCells)
    }
}

/// Auto-assembled digest for the Guided Saturday Review (Sunday–Saturday week).
public struct SaturdayReviewDigest: Hashable, Sendable {
    public let weekStart: LocalDay
    public let weekEnd: LocalDay
    public let entries: [JournalEntry]
    public let totalWords: Int
    public let daysWritten: Int
    public let goalDaysHit: Int
    public let averageMood: Double?
    public let moodByDay: [(LocalDay, Int?)]
    public let habitCompletionSummary: [(HabitDefinition, Int, Int)] // (habit, completed, scheduled)
    public let mediaItems: [EntryMediaItem]
    public let starredHighlights: [JournalEntry]

    public static func == (lhs: SaturdayReviewDigest, rhs: SaturdayReviewDigest) -> Bool {
        lhs.weekStart == rhs.weekStart &&
        lhs.weekEnd == rhs.weekEnd &&
        lhs.totalWords == rhs.totalWords &&
        lhs.daysWritten == rhs.daysWritten &&
        lhs.goalDaysHit == rhs.goalDaysHit
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(weekStart)
        hasher.combine(weekEnd)
        hasher.combine(totalWords)
        hasher.combine(daysWritten)
    }
}
