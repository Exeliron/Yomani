import Foundation

public enum PromptCategory: String, Codable, CaseIterable, Identifiable, Sendable {
    case dailyCheckIn = "Daily Check-In"
    case quickStarts = "Quick Starts & Stems"
    case lowEnergyLists = "Low-Energy Lists"
    case blindSpots = "Blind Spots & Honesty"
    case navigatingEmotions = "Anxious, Angry & Change"
    case memorySideways = "Memory & Sideways"
    case decisionsUnstuck = "Decisions & Unstuck"
    case weeklyReview = "Weekly & Seasonal"

    public var id: String { rawValue }

    public var iconName: String {
        switch self {
        case .dailyCheckIn: return "sun.and.horizon.fill"
        case .quickStarts: return "bolt.fill"
        case .lowEnergyLists: return "list.bullet"
        case .blindSpots: return "eye.fill"
        case .navigatingEmotions: return "cloud.rain.fill"
        case .memorySideways: return "photo.on.rectangle.angled"
        case .decisionsUnstuck: return "arrow.triangle.branch"
        case .weeklyReview: return "calendar.badge.clock"
        }
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        if let exact = PromptCategory(rawValue: raw) {
            self = exact
            return
        }
        // Backwards compatibility with legacy custom prompts saved in older vaults
        switch raw {
        case "Morning Intention", "Evening Unwind":
            self = .dailyCheckIn
        case "750-Word Kickstarters":
            self = .quickStarts
        case "Gratitude & Savoring":
            self = .lowEnergyLists
        case "Deep Self-Reflection", "Relationships & People":
            self = .blindSpots
        case "Stress & Shadow Work":
            self = .navigatingEmotions
        case "Stoic & Philosophical", "Work & Creativity":
            self = .decisionsUnstuck
        case "Weekly & Seasonal Reviews":
            self = .weeklyReview
        default:
            self = .dailyCheckIn
        }
    }
}

public enum PromptEffort: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case low = "Low Energy"
    case medium = "Standard"
    case deep = "Deep"

    public var id: String { rawValue }

    public var iconName: String {
        switch self {
        case .low: return "feather"
        case .medium: return "pencil"
        case .deep: return "scope"
        }
    }
}

public enum PromptFormat: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case question = "Question"
    case stem = "Sentence Stem"
    case list = "Quick List"
    case twoStep = "Two-Step"
    case split = "Two-Column Split"

    public var id: String { rawValue }
}

public enum PromptTimeWindow: String, Codable, CaseIterable, Hashable, Sendable {
    case morning
    case evening
    case weekly
    case anytime
}

public struct DiaryPrompt: Identifiable, Codable, Hashable, Sendable {
    public let id: String
    public let category: PromptCategory
    public let text: String
    public let effort: PromptEffort
    public let format: PromptFormat
    public let timeWindows: [PromptTimeWindow]
    public let minMood: Int?
    public let maxMood: Int?
    public let insertMarkdown: String?
    public let isCustom: Bool

    public init(
        id: String,
        category: PromptCategory,
        text: String,
        effort: PromptEffort = .medium,
        format: PromptFormat = .question,
        timeWindows: [PromptTimeWindow] = [.anytime],
        minMood: Int? = nil,
        maxMood: Int? = nil,
        insertMarkdown: String? = nil,
        isCustom: Bool = false
    ) {
        self.id = id
        self.category = category
        self.text = text
        self.effort = effort
        self.format = format
        self.timeWindows = timeWindows
        self.minMood = minMood
        self.maxMood = maxMood
        self.insertMarkdown = insertMarkdown
        self.isCustom = isCustom
    }

    private enum CodingKeys: String, CodingKey {
        case id, category, text, effort, format, timeWindows, minMood, maxMood, insertMarkdown, isCustom
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decode(String.self, forKey: .id)
        self.category = try c.decode(PromptCategory.self, forKey: .category)
        self.text = try c.decode(String.self, forKey: .text)
        self.effort = try c.decodeIfPresent(PromptEffort.self, forKey: .effort) ?? .medium
        self.format = try c.decodeIfPresent(PromptFormat.self, forKey: .format) ?? .question
        self.timeWindows = try c.decodeIfPresent([PromptTimeWindow].self, forKey: .timeWindows) ?? [.anytime]
        self.minMood = try c.decodeIfPresent(Int.self, forKey: .minMood)
        self.maxMood = try c.decodeIfPresent(Int.self, forKey: .maxMood)
        self.insertMarkdown = try c.decodeIfPresent(String.self, forKey: .insertMarkdown)
        self.isCustom = try c.decodeIfPresent(Bool.self, forKey: .isCustom) ?? false
    }

    /// Returns the Markdown snippet inserted into the editor so the cursor lands ready to write.
    public func renderedInsertionMarkdown() -> String {
        if let custom = insertMarkdown, !custom.isEmpty {
            return custom
        }
        switch format {
        case .stem:
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.hasSuffix("...") {
                return String(trimmed.dropLast(3)) + " "
            }
            if trimmed.hasSuffix("…") {
                return String(trimmed.dropLast(1)) + " "
            }
            return trimmed + " "
        case .list:
            return "> \(text)\n\n- "
        case .question, .twoStep, .split:
            return "> \(text)\n\n"
        }
    }

    public func matchesMood(_ score: Int) -> Bool {
        if let minMood, score < minMood { return false }
        if let maxMood, score > maxMood { return false }
        return true
    }
}

public struct PromptUserState: Codable, Hashable, Sendable {
    public var favoriteIDs: Set<String> = []
    public var hiddenIDs: Set<String> = []
    /// Maps promptID -> list of entry IDs where the prompt was answered.
    public var answeredByEntry: [String: [String]] = [:]
    public var recentShownIDs: [String] = []
    public var customPrompts: [DiaryPrompt] = []

    public init() {}
}

public struct JournalTemplate: Identifiable, Codable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var iconName: String
    public var body: String

    public init(id: String? = nil, name: String, iconName: String = "doc.plaintext", body: String) {
        self.id = id ?? HabitDefinition.slugify(name)
        self.name = name
        self.iconName = iconName
        self.body = body
    }

    public static let starterTemplates: [JournalTemplate] = [
        JournalTemplate(
            id: "daily_logbook",
            name: "Daily Logbook",
            iconName: "list.bullet.rectangle",
            body: """
            ### {{time}} — Logbook
            **Where:** {{location}} • **Weather:** {{weather}}

            **What I did:**
            - 

            **Who I saw / spoke with:**
            - 

            **What I read, watched, or listened to:**
            - 

            **One stray detail or line overheard:**
            - 

            """
        ),
        JournalTemplate(
            id: "four_square",
            name: "Four-Square (4-Min)",
            iconName: "square.grid.2x2",
            body: """
            ### {{time}} — Four-Square

            **7 things I did:**
            1. 
            2. 
            3. 
            4. 
            5. 
            6. 
            7. 

            **7 things I saw:**
            1. 
            2. 
            3. 
            4. 
            5. 
            6. 
            7. 

            **One thing overheard:**
            - 

            **One question on my mind:**
            - 

            """
        ),
        JournalTemplate(
            id: "control_split",
            name: "Control Split",
            iconName: "rectangle.split.2x1",
            body: """
            ### {{time}} — Control Split

            **Actually in my control today:**
            - 

            **Not in my control today:**
            - 

            **Smallest next step I can take:**
            - 

            """
        ),
        JournalTemplate(
            id: "one_line_a_day",
            name: "One Line a Day",
            iconName: "minus",
            body: """
            **{{date}} ({{weekday}}):** 
            """
        ),
        JournalTemplate(
            id: "morning_clarity",
            name: "Morning Check-In",
            iconName: "sunrise.fill",
            body: """
            ### {{time}} — Morning Check-In
            **Weather:** {{weather}} • **Location:** {{location}}

            **What would make today feel like a good day, in one sentence?**


            **What am I already dreading—and is it actually likely?**


            > {{random_prompt}}

            """
        ),
        JournalTemplate(
            id: "evening_unwind",
            name: "Evening Check-In",
            iconName: "moon.stars.fill",
            body: """
            ### {{time}} — Evening Check-In

            **What energized me today? What drained me?**


            **When did I feel most like myself today, and when least?**


            **Tomorrow:** 
            """
        ),
        JournalTemplate(
            id: "freewrite_750",
            name: "5-Min First Thoughts",
            iconName: "pencil.line",
            body: """
            ### {{time}} — First Thoughts
            *No hurry, no pause. Worst junk allowed.*

            > {{random_prompt}}

            """
        )
    ]
}
