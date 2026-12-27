import Foundation

public struct JournalDefinition: Identifiable, Codable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var folderName: String
    public var colorHex: String
    public var iconName: String
    public var isPrimary: Bool
    public var aiAllowed: Bool
    public var sortOrder: Int
    /// Optional weekday default template IDs (1 = Sunday ... 7 = Saturday).
    public var weekdayTemplates: [Int: String]

    public init(
        id: String = UUID().uuidString.lowercased(),
        name: String,
        folderName: String? = nil,
        colorHex: String = "#C66B3D",
        iconName: String = "book.closed.fill",
        isPrimary: Bool = false,
        aiAllowed: Bool = false,
        sortOrder: Int = 0,
        weekdayTemplates: [Int: String] = [:]
    ) {
        self.id = id
        self.name = name
        self.folderName = folderName ?? Self.sanitizeFolderName(name)
        self.colorHex = colorHex
        self.iconName = iconName
        self.isPrimary = isPrimary
        self.aiAllowed = aiAllowed
        self.sortOrder = sortOrder
        self.weekdayTemplates = weekdayTemplates
    }

    public static func sanitizeFolderName(_ name: String) -> String {
        let forbidden = CharacterSet(charactersIn: "/:\\?%*|\"<>")
        let cleaned = name.components(separatedBy: forbidden).joined(separator: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "Journal" : cleaned
    }

    public static let defaultJournals: [JournalDefinition] = [
        JournalDefinition(
            id: "personal",
            name: "Personal",
            folderName: "Personal",
            colorHex: "#C66B3D",
            iconName: "sun.horizon.fill",
            isPrimary: true,
            aiAllowed: false,
            sortOrder: 0
        ),
        JournalDefinition(
            id: "work",
            name: "Work",
            folderName: "Work",
            colorHex: "#3D6B99",
            iconName: "briefcase.fill",
            isPrimary: false,
            aiAllowed: false,
            sortOrder: 1
        ),
        JournalDefinition(
            id: "travel",
            name: "Travel",
            folderName: "Travel",
            colorHex: "#4B8B6F",
            iconName: "map.fill",
            isPrimary: false,
            aiAllowed: false,
            sortOrder: 2
        )
    ]
}

public enum HabitScheduleKind: String, Codable, CaseIterable, Sendable {
    case daily
    case weekdays
    case weekends
    case customDays

    public var displayName: String {
        switch self {
        case .daily: return "Every Day"
        case .weekdays: return "Weekdays (Sun–Thu)"
        case .weekends: return "Weekend (Fri–Sat)"
        case .customDays: return "Specific Days"
        }
    }
}

public struct HabitDefinition: Identifiable, Codable, Hashable, Sendable {
    /// Stable slug ID used in YAML frontmatter (survives display renames).
    public var id: String
    public var title: String
    public var iconName: String
    public var colorHex: String
    public var scheduleKind: HabitScheduleKind
    /// 1 = Sunday ... 7 = Saturday (used when scheduleKind == .customDays).
    public var customWeekdays: [Int]
    /// Optional reminder time in 24h components.
    public var reminderHour: Int?
    public var reminderMinute: Int?
    /// Optional numeric target (nil means simple boolean check-off).
    public var numericTarget: Double?
    public var numericUnit: String?
    public var isArchived: Bool
    public var sortOrder: Int

    public init(
        id: String? = nil,
        title: String,
        iconName: String = "checkmark.circle.fill",
        colorHex: String = "#5B8A72",
        scheduleKind: HabitScheduleKind = .daily,
        customWeekdays: [Int] = [1, 2, 3, 4, 5, 6, 7],
        reminderHour: Int? = nil,
        reminderMinute: Int? = nil,
        numericTarget: Double? = nil,
        numericUnit: String? = nil,
        isArchived: Bool = false,
        sortOrder: Int = 0
    ) {
        self.id = id ?? Self.slugify(title)
        self.title = title
        self.iconName = iconName
        self.colorHex = colorHex
        self.scheduleKind = scheduleKind
        self.customWeekdays = customWeekdays
        self.reminderHour = reminderHour
        self.reminderMinute = reminderMinute
        self.numericTarget = numericTarget
        self.numericUnit = numericUnit
        self.isArchived = isArchived
        self.sortOrder = sortOrder
    }

    public static func slugify(_ raw: String) -> String {
        let lower = raw.lowercased()
        let allowed = lower.map { char -> Character in
            (char.isASCII && (char.isLetter || char.isNumber)) ? char : "_"
        }
        let collapsed = String(allowed)
            .split(separator: "_")
            .joined(separator: "_")
        return collapsed.isEmpty ? "habit_\(UUID().uuidString.prefix(6).lowercased())" : collapsed
    }

    public func isScheduled(on day: LocalDay, calendar: Calendar = .current) -> Bool {
        guard !isArchived else { return false }
        let weekday = day.weekday(calendar: calendar) // 1=Sun ... 7=Sat
        switch scheduleKind {
        case .daily:
            return true
        case .weekdays:
            return (1...5).contains(weekday)
        case .weekends:
            return weekday == 6 || weekday == 7
        case .customDays:
            return customWeekdays.contains(weekday)
        }
    }

    public var formattedReminderTime: String? {
        guard let h = reminderHour, let m = reminderMinute else { return nil }
        return String(format: "%02d:%02d", h, m)
    }

    public static let starterHabits: [HabitDefinition] = [
        HabitDefinition(id: "meditate", title: "Meditate", iconName: "sparkles", colorHex: "#6D7BB0", reminderHour: 8, reminderMinute: 0, sortOrder: 0),
        HabitDefinition(id: "exercise", title: "Move / Exercise", iconName: "figure.run", colorHex: "#C66B3D", reminderHour: 18, reminderMinute: 0, sortOrder: 1),
        HabitDefinition(id: "read_30m", title: "Read 20 min", iconName: "book.fill", colorHex: "#4B8B6F", reminderHour: 21, reminderMinute: 30, sortOrder: 2),
        HabitDefinition(id: "hydration", title: "Hydrate Well", iconName: "drop.fill", colorHex: "#3D85A8", sortOrder: 3)
    ]
}

public enum YomaniThemeMode: String, Codable, CaseIterable, Sendable {
    case system
    case warmLight
    case editorialDark
    case sepiaBook

    public var displayName: String {
        switch self {
        case .system: return "System Adaptive"
        case .warmLight: return "Warm Paper"
        case .editorialDark: return "Editorial Dark"
        case .sepiaBook: return "Sepia Book"
        }
    }
}

public enum EditorFontFamily: String, Codable, CaseIterable, Sendable {
    case editorialSerif
    case cleanSans
    case studioMono

    public var displayName: String {
        switch self {
        case .editorialSerif: return "Editorial Serif"
        case .cleanSans: return "Clean Sans"
        case .studioMono: return "Studio Mono"
        }
    }
}

public enum AutoLockTimeout: Int, Codable, CaseIterable, Sendable {
    case never = 0
    case immediately = 1
    case oneMinute = 60
    case fiveMinutes = 300
    case fifteenMinutes = 900

    public var displayName: String {
        switch self {
        case .never: return "Never"
        case .immediately: return "Immediately on Sleep"
        case .oneMinute: return "After 1 Minute"
        case .fiveMinutes: return "After 5 Minutes"
        case .fifteenMinutes: return "After 15 Minutes"
        }
    }
}

public enum AIProviderKind: String, Codable, CaseIterable, Sendable {
    case claude
    case openAI
    case gemini

    public var displayName: String {
        switch self {
        case .claude: return "Anthropic Claude"
        case .openAI: return "OpenAI"
        case .gemini: return "Google Gemini"
        }
    }

    public var defaultModel: String {
        switch self {
        case .claude: return "claude-sonnet-5-6"
        case .openAI: return "gpt-6.2-sol"
        case .gemini: return "gemini-helium"
        }
    }
}

public struct GoogleCalendarFeed: Identifiable, Codable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var colorHex: String
    public var isEnabled: Bool

    public init(
        id: String = UUID().uuidString.lowercased(),
        name: String,
        colorHex: String = "#4285F4",
        isEnabled: Bool = true
    ) {
        self.id = id
        self.name = name
        self.colorHex = colorHex
        self.isEnabled = isEnabled
    }
}

public struct AppSettings: Codable, Hashable, Sendable {
    public var themeMode: YomaniThemeMode = .warmLight
    public var fontFamily: EditorFontFamily = .editorialSerif
    public var fontSize: Double = 16.5
    public var lineSpacing: Double = 7.0
    public var maxEditorWidth: Double = 680.0
    public var fullWidthEditor: Bool? = nil
    public var typewriterScrolling: Bool = false

    public var useFullWidthEditor: Bool {
        get { fullWidthEditor ?? false }
        set { fullWidthEditor = newValue }
    }

    /// 750-word daily goal settings (Primary Journal).
    public var dailyWordGoal: Int = 750
    public var endOfDayCutoffHour: Int = 3
    public var forgivingRestDaysPerWeek: Int = 1
    public var playMilestoneChime: Bool = true

    /// Smart Evening Nudge notification settings.
    public var eveningNudgeEnabled: Bool = true
    public var eveningNudgeHour: Int = 20
    public var eveningNudgeMinute: Int = 30

    /// Guided Saturday Review (1 = Sun ... 7 = Sat; default 7 = Saturday).
    public var weeklyReviewWeekday: Int = 7

    /// Metadata & Context permissions.
    public var autoCaptureLocation: Bool = true
    public var autoCaptureWeather: Bool = true
    public var useFahrenheit: Bool = false
    public var autoCaptureMusic: Bool = false
    public var showCalendarContext: Bool = true
    public var showPhotosContext: Bool = true
    /// Direct Google Calendar feeds (secret iCal URLs stored securely in macOS Keychain).
    public var googleCalendarFeeds: [GoogleCalendarFeed] = []

    /// Privacy & Security.
    public var appLockEnabled: Bool = false
    public var autoLockTimeout: AutoLockTimeout = .fiveMinutes
    public var blurInAppSwitcher: Bool = true

    /// Custom daily numeric property keys tracked in Primary Journal.
    public var customPropertyKeys: [String] = ["energy", "sleep_hours"]

    /// Strictly opt-in BYO AI settings (API keys stored in private local credentials, never here).
    public var aiProvider: AIProviderKind = .claude
    public var aiModelOverride: String = ""
    /// Per-provider model overrides (optional-backed for backwards-compatible JSON decoding).
    public var aiModelOverridesStorage: [String: String]? = nil

    public func modelOverride(for provider: AIProviderKind) -> String {
        if let overrides = aiModelOverridesStorage {
            return overrides[provider.rawValue] ?? ""
        }
        // Backwards compatibility: apply legacy single override only to the currently selected provider.
        return provider == aiProvider ? aiModelOverride : ""
    }

    public mutating func setModelOverride(_ value: String, for provider: AIProviderKind) {
        var overrides = aiModelOverridesStorage ?? [:]
        if aiModelOverridesStorage == nil && !aiModelOverride.isEmpty {
            overrides[aiProvider.rawValue] = aiModelOverride
        }
        overrides[provider.rawValue] = value
        aiModelOverridesStorage = overrides
        if provider == aiProvider {
            aiModelOverride = value
        }
    }

    /// Dual-Mode Flow Engine settings & local personal records (optional-backed for backwards-compatible JSON decoding).
    public var openFlowPauseSecondsStorage: Int? = nil
    public var flowStatsStorage: FlowStats? = nil

    public var openFlowPauseSeconds: Int {
        get { openFlowPauseSecondsStorage ?? 15 }
        set { openFlowPauseSecondsStorage = newValue }
    }

    public var flowStats: FlowStats {
        get { flowStatsStorage ?? FlowStats() }
        set { flowStatsStorage = newValue }
    }

    /// Built-in GitHub Releases Self-Updater settings.
    public var autoCheckForUpdates: Bool = true
    public var updateRepoSlug: String = "Exeliron/Yomani"

    public init() {}
}
