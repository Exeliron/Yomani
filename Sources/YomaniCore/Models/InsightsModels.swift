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
        BookMilestone(id: "essay", title: "Essay", targetWords: 1_000, iconName: "doc.plaintext.fill", tagline: "Your first collected thoughts"),
        BookMilestone(id: "letter", title: "Letter", targetWords: 2_500, iconName: "envelope.open.fill", tagline: "A long letter to yourself"),
        BookMilestone(id: "chapbook", title: "Chapbook", targetWords: 5_000, iconName: "book.pages.fill", tagline: "A pocket-sized chapter"),
        BookMilestone(id: "short_story", title: "Short Story", targetWords: 10_000, iconName: "doc.text.fill", tagline: "Your first literary chapter"),
        BookMilestone(id: "novelette", title: "Novelette", targetWords: 25_000, iconName: "book.fill", tagline: "A substantial personal arc"),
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

/// A monthly bound volume rendered as a physical book spine on the Living Bookshelf.
public struct BoundVolume: Identifiable, Hashable, Sendable {
    /// Format: `YYYY-MM`
    public let id: String
    public let year: Int
    public let month: Int
    public let monthLabel: String
    public let shortMonthLabel: String
    public let totalWords: Int
    public let entryCount: Int
    public let goalDaysCount: Int
    public let averageMood: Double?
    public let topTags: [String]
    public let spineColorHex: String
    public let hasGoldBand: Bool
    public let firstDay: LocalDay
    public let lastDay: LocalDay

    public init(
        id: String,
        year: Int,
        month: Int,
        monthLabel: String,
        shortMonthLabel: String,
        totalWords: Int,
        entryCount: Int,
        goalDaysCount: Int,
        averageMood: Double?,
        topTags: [String],
        spineColorHex: String,
        hasGoldBand: Bool,
        firstDay: LocalDay,
        lastDay: LocalDay
    ) {
        self.id = id
        self.year = year
        self.month = month
        self.monthLabel = monthLabel
        self.shortMonthLabel = shortMonthLabel
        self.totalWords = totalWords
        self.entryCount = entryCount
        self.goalDaysCount = goalDaysCount
        self.averageMood = averageMood
        self.topTags = topTags
        self.spineColorHex = spineColorHex
        self.hasGoldBand = hasGoldBand
        self.firstDay = firstDay
        self.lastDay = lastDay
    }
}

/// Multiple valid daily wins (beyond just word count) to avoid Goodhart's Law.
public enum DailyWin: String, CaseIterable, Identifiable, Hashable, Sendable {
    case fullPage
    case honestCheckIn
    case memoryAnchor
    case weeklySynthesis

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .fullPage: return "Full Page"
        case .honestCheckIn: return "Honest Check-In"
        case .memoryAnchor: return "Memory Anchor"
        case .weeklySynthesis: return "Weekly Synthesis"
        }
    }

    public var subtitle: String {
        switch self {
        case .fullPage: return "Reached your daily word goal"
        case .honestCheckIn: return "Logged mood + 100+ honest words"
        case .memoryAnchor: return "Captured a photo memory with words"
        case .weeklySynthesis: return "Completed Guided Saturday Review"
        }
    }

    public var iconName: String {
        switch self {
        case .fullPage: return "doc.text.fill"
        case .honestCheckIn: return "heart.text.square.fill"
        case .memoryAnchor: return "photo.on.rectangle.angled"
        case .weeklySynthesis: return "sparkles.rectangle.stack.fill"
        }
    }
}

public enum CraftMarkCategory: String, CaseIterable, Identifiable, Hashable, Sendable {
    case flowAndRhythm = "Flow & Rhythm"
    case honestyAndDepth = "Honesty & Depth"
    case ritualAndReflection = "Ritual & Reflection"
    case craftAndIdentity = "Craft & Identity"
    case consistencyAndLegacy = "Consistency & Legacy"

    public var id: String { rawValue }
}

/// A quiet, editorial ink-stamp achievement computed deterministically from the local vault & flow stats.
public struct CraftMark: Identifiable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let detail: String
    public let category: CraftMarkCategory
    public let iconName: String
    public let isUnlocked: Bool
    public let progressFraction: Double
    public let progressLabel: String
    public let unlockedDay: LocalDay?

    public init(
        id: String,
        title: String,
        detail: String,
        category: CraftMarkCategory,
        iconName: String,
        isUnlocked: Bool,
        progressFraction: Double,
        progressLabel: String,
        unlockedDay: LocalDay? = nil
    ) {
        self.id = id
        self.title = title
        self.detail = detail
        self.category = category
        self.iconName = iconName
        self.isUnlocked = isUnlocked
        self.progressFraction = min(1.0, max(0.0, progressFraction))
        self.progressLabel = progressLabel
        self.unlockedDay = unlockedDay
    }
}

/// Dual-Mode Flow Engine mode selection.
public enum FlowMode: String, Codable, CaseIterable, Hashable, Sendable {
    case sprint5Min
    case openFlow

    public var displayName: String {
        switch self {
        case .sprint5Min: return "5-Minute Sprint"
        case .openFlow: return "Open Flow (Pause to End)"
        }
    }
}

/// Local-only personal flow records and session telemetry (stored in AppSettings).
public struct FlowStats: Codable, Hashable, Sendable {
    public var totalSprintSessions: Int = 0
    public var totalOpenFlowSessions: Int = 0
    public var openFlow5MinCount: Int = 0
    public var openFlow10MinCount: Int = 0
    public var longestOpenFlowSeconds: Int = 0
    public var bestOpenFlowWords: Int = 0
    public var bestSprint5MinWords: Int = 0
    public var unfilteredSessionsCount: Int = 0
    public var revisitedOnThisDayDates: [String] = []
    /// Persists earned Craft Mark IDs -> unlocked ISO date so edits or new habits never revoke unlocked marks.
    public var unlockedCraftMarkDates: [String: String] = [:]

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.totalSprintSessions = try c.decodeIfPresent(Int.self, forKey: .totalSprintSessions) ?? 0
        self.totalOpenFlowSessions = try c.decodeIfPresent(Int.self, forKey: .totalOpenFlowSessions) ?? 0
        self.openFlow5MinCount = try c.decodeIfPresent(Int.self, forKey: .openFlow5MinCount) ?? 0
        self.openFlow10MinCount = try c.decodeIfPresent(Int.self, forKey: .openFlow10MinCount) ?? 0
        self.longestOpenFlowSeconds = try c.decodeIfPresent(Int.self, forKey: .longestOpenFlowSeconds) ?? 0
        self.bestOpenFlowWords = try c.decodeIfPresent(Int.self, forKey: .bestOpenFlowWords) ?? 0
        self.bestSprint5MinWords = try c.decodeIfPresent(Int.self, forKey: .bestSprint5MinWords) ?? 0
        self.unfilteredSessionsCount = try c.decodeIfPresent(Int.self, forKey: .unfilteredSessionsCount) ?? 0
        self.revisitedOnThisDayDates = try c.decodeIfPresent([String].self, forKey: .revisitedOnThisDayDates) ?? []
        self.unlockedCraftMarkDates = try c.decodeIfPresent([String: String].self, forKey: .unlockedCraftMarkDates) ?? [:]
    }
}

/// A resonant excerpt surfaced from an older entry in the local vault.
public struct VaultEcho: Hashable, Sendable {
    public let entryID: String
    public let day: LocalDay
    public let title: String
    public let excerpt: String
    public let reason: String

    public init(entryID: String, day: LocalDay, title: String, excerpt: String, reason: String) {
        self.entryID = entryID
        self.day = day
        self.title = title
        self.excerpt = excerpt
        self.reason = reason
    }
}

/// Instant offline data rendered on the Seal Page Mirror Card alongside optional AI editorial marginalia.
public struct MirrorCardData: Hashable, Sendable {
    public let entryID: String
    public let day: LocalDay
    public let wordCount: Int
    public let dailyWins: [DailyWin]
    public let vaultEcho: VaultEcho?
    public let craftSnapshot: String
    public let newlyUnlockedMarks: [CraftMark]

    public init(
        entryID: String,
        day: LocalDay,
        wordCount: Int,
        dailyWins: [DailyWin],
        vaultEcho: VaultEcho?,
        craftSnapshot: String,
        newlyUnlockedMarks: [CraftMark] = []
    ) {
        self.entryID = entryID
        self.day = day
        self.wordCount = wordCount
        self.dailyWins = dailyWins
        self.vaultEcho = vaultEcho
        self.craftSnapshot = craftSnapshot
        self.newlyUnlockedMarks = newlyUnlockedMarks
    }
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
    public let boundVolumes: [BoundVolume]
    public let craftMarks: [CraftMark]
    public let habitInsights: [HabitInsight]
    public let heatmapCells: [DailyHeatmapCell]
    public let moodSeries: [(LocalDay, Int)]
    public let topTags: [(String, Int)]
    public let topLocations: [(String, Int)]

    public static func == (lhs: InsightsSnapshot, rhs: InsightsSnapshot) -> Bool {
        lhs.streaks == rhs.streaks &&
        lhs.bookMilestones == rhs.bookMilestones &&
        lhs.boundVolumes == rhs.boundVolumes &&
        lhs.craftMarks == rhs.craftMarks &&
        lhs.habitInsights == rhs.habitInsights &&
        lhs.heatmapCells == rhs.heatmapCells &&
        lhs.moodSeries.count == rhs.moodSeries.count &&
        zip(lhs.moodSeries, rhs.moodSeries).allSatisfy { $0.0 == $1.0 && $0.1 == $1.1 } &&
        lhs.topTags.count == rhs.topTags.count &&
        zip(lhs.topTags, rhs.topTags).allSatisfy { $0.0 == $1.0 && $0.1 == $1.1 } &&
        lhs.topLocations.count == rhs.topLocations.count &&
        zip(lhs.topLocations, rhs.topLocations).allSatisfy { $0.0 == $1.0 && $0.1 == $1.1 }
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(streaks)
        hasher.combine(bookMilestones)
        hasher.combine(boundVolumes)
        hasher.combine(craftMarks)
        hasher.combine(habitInsights)
        hasher.combine(heatmapCells)
        for (day, score) in moodSeries {
            hasher.combine(day)
            hasher.combine(score)
        }
        for (tag, count) in topTags {
            hasher.combine(tag)
            hasher.combine(count)
        }
        for (loc, count) in topLocations {
            hasher.combine(loc)
            hasher.combine(count)
        }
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
        lhs.entries == rhs.entries &&
        lhs.totalWords == rhs.totalWords &&
        lhs.daysWritten == rhs.daysWritten &&
        lhs.goalDaysHit == rhs.goalDaysHit &&
        lhs.averageMood == rhs.averageMood &&
        lhs.mediaItems == rhs.mediaItems &&
        lhs.starredHighlights == rhs.starredHighlights
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(weekStart)
        hasher.combine(weekEnd)
        hasher.combine(entries)
        hasher.combine(totalWords)
        hasher.combine(daysWritten)
        hasher.combine(goalDaysHit)
        hasher.combine(averageMood)
        hasher.combine(mediaItems)
        hasher.combine(starredHighlights)
    }
}
