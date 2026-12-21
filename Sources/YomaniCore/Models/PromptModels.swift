import Foundation

public enum PromptCategory: String, Codable, CaseIterable, Identifiable, Sendable {
    case morning = "Morning Intention"
    case evening = "Evening Unwind"
    case deepReflection = "Deep Self-Reflection"
    case kickstarters = "750-Word Kickstarters"
    case stoic = "Stoic & Philosophical"
    case gratitude = "Gratitude & Savoring"
    case relationships = "Relationships & People"
    case workCreativity = "Work & Creativity"
    case shadowWork = "Stress & Shadow Work"
    case seasonalReview = "Weekly & Seasonal Reviews"

    public var id: String { rawValue }

    public var iconName: String {
        switch self {
        case .morning: return "sunrise.fill"
        case .evening: return "moon.stars.fill"
        case .deepReflection: return "sparkles"
        case .kickstarters: return "bolt.fill"
        case .stoic: return "building.columns.fill"
        case .gratitude: return "heart.fill"
        case .relationships: return "person.2.fill"
        case .workCreativity: return "paintbrush.pointed.fill"
        case .shadowWork: return "cloud.rain.fill"
        case .seasonalReview: return "calendar.badge.clock"
        }
    }
}

public struct DiaryPrompt: Identifiable, Codable, Hashable, Sendable {
    public let id: String
    public let category: PromptCategory
    public let text: String
    public let isCustom: Bool

    public init(id: String, category: PromptCategory, text: String, isCustom: Bool = false) {
        self.id = id
        self.category = category
        self.text = text
        self.isCustom = isCustom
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
            id: "morning_clarity",
            name: "Morning Clarity",
            iconName: "sunrise.fill",
            body: """
            ### {{time}} — Morning Check-In
            **Weather:** {{weather}} • **Location:** {{location}}

            **1. What is on my mind right now?**


            **2. Three things that would make today feel meaningful:**
            - [ ] 
            - [ ] 
            - [ ] 

            **3. Prompt:**
            > {{random_prompt}}

            """
        ),
        JournalTemplate(
            id: "evening_unwind",
            name: "Evening Unwind",
            iconName: "moon.stars.fill",
            body: """
            ### {{time}} — Evening Reflection
            **Today's Highlights:**
            {{calendar_events}}

            **What went well today?**


            **What drained me or surprised me?**


            **One thing I'm grateful for tonight:**

            """
        ),
        JournalTemplate(
            id: "freewrite_750",
            name: "750-Word Stream",
            iconName: "pencil.line",
            body: """
            ### {{time}} — Freewrite
            > {{random_prompt}}

            """
        )
    ]
}
