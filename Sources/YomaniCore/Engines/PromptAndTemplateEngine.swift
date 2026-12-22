import Foundation

private final class PromptBundleLocator {}

public struct TemplateContext: Sendable {
    public let day: LocalDay
    public let timeString: String
    public let weather: EntryWeather?
    public let useFahrenheit: Bool
    public let location: EntryLocation?
    public let music: EntryMusic?
    public let calendarEvents: [String]
    public let randomPrompt: String

    public init(
        day: LocalDay,
        timeString: String? = nil,
        weather: EntryWeather? = nil,
        useFahrenheit: Bool = false,
        location: EntryLocation? = nil,
        music: EntryMusic? = nil,
        calendarEvents: [String] = [],
        randomPrompt: String = ""
    ) {
        self.day = day
        if let timeString {
            self.timeString = timeString
        } else {
            let f = DateFormatter()
            f.dateFormat = "HH:mm"
            self.timeString = f.string(from: Date())
        }
        self.weather = weather
        self.useFahrenheit = useFahrenheit
        self.location = location
        self.music = music
        self.calendarEvents = calendarEvents
        self.randomPrompt = randomPrompt
    }
}

/// Loads and manages the curated offline diary prompt bank and dynamic Markdown templates.
public final class PromptAndTemplateEngine: @unchecked Sendable {
    public let builtInPrompts: [DiaryPrompt]

    public init(prompts: [DiaryPrompt]? = nil) {
        if let prompts {
            self.builtInPrompts = prompts
        } else {
            self.builtInPrompts = Self.loadBundledPrompts()
        }
    }

    public static func loadBundledPrompts() -> [DiaryPrompt] {
        var candidateURLs: [URL] = []
        #if SWIFT_PACKAGE
        if let url = Bundle.module.url(forResource: "PromptsBank", withExtension: "json") {
            candidateURLs.append(url)
        }
        #endif
        if let url = Bundle(for: PromptBundleLocator.self).url(forResource: "PromptsBank", withExtension: "json") {
            candidateURLs.append(url)
        }
        if let url = Bundle.main.url(forResource: "PromptsBank", withExtension: "json") {
            candidateURLs.append(url)
        }

        for url in candidateURLs {
            if let data = try? Data(contentsOf: url),
               let decoded = try? JSONDecoder().decode([DiaryPrompt].self, from: data),
               !decoded.isEmpty {
                return decoded
            }
        }
        return Self.fallbackPrompts
    }

    public func allVisiblePrompts(state: PromptUserState) -> [DiaryPrompt] {
        (state.customPrompts + builtInPrompts).filter { !state.hiddenIDs.contains($0.id) }
    }

    public func allHiddenPrompts(state: PromptUserState) -> [DiaryPrompt] {
        (state.customPrompts + builtInPrompts).filter { state.hiddenIDs.contains($0.id) }
    }

    /// Context-aware Prompt of the Day: matches time of day, weekend review window, and optional mood/effort,
    /// while remaining deterministic within the same day & window so reopening Yomani feels calm and steady.
    public func promptOfTheDay(
        for day: LocalDay,
        state: PromptUserState,
        hour: Int? = nil,
        moodScore: Int? = nil,
        effort: PromptEffort? = nil,
        calendar: Calendar = .current
    ) -> DiaryPrompt {
        let all = allVisiblePrompts(state: state)
        guard !all.isEmpty else { return Self.fallbackPrompts[0] }

        let resolvedHour = hour ?? calendar.component(.hour, from: Date())
        let weekday = calendar.component(.weekday, from: day.toDate(calendar: calendar))
        let isWeekend = (weekday == 1 || weekday == 7)

        var pool = all

        if let effort {
            let effortMatched = pool.filter { $0.effort == effort }
            if !effortMatched.isEmpty { pool = effortMatched }
        }

        let bucketOffset: Int
        if let moodScore, moodScore <= 2 {
            // Low mood: gently favor emotion-shrinking, grounding, or low-effort prompts.
            let gentle = pool.filter {
                $0.matchesMood(moodScore) && (
                    $0.category == .navigatingEmotions ||
                    $0.category == .lowEnergyLists ||
                    $0.category == .quickStarts ||
                    $0.effort == .low
                )
            }
            if !gentle.isEmpty { pool = gentle }
            bucketOffset = 17
        } else if isWeekend && (9..<18).contains(resolvedHour) {
            let weekly = pool.filter { $0.timeWindows.contains(.weekly) }
            if !weekly.isEmpty { pool = weekly }
            bucketOffset = 23
        } else if (5..<12).contains(resolvedHour) {
            let morning = pool.filter { $0.timeWindows.contains(.morning) }
            if !morning.isEmpty { pool = morning }
            bucketOffset = 1
        } else if resolvedHour >= 17 || resolvedHour < 5 {
            let evening = pool.filter { $0.timeWindows.contains(.evening) }
            if !evening.isEmpty { pool = evening }
            bucketOffset = 2
        } else {
            let midday = pool.filter {
                $0.timeWindows.contains(.anytime) || $0.category == .quickStarts
            }
            if !midday.isEmpty { pool = midday }
            bucketOffset = 3
        }

        let seed = abs(day.year * 10_000 + day.month * 100 + day.day + bucketOffset * 31)
        return pool[seed % pool.count]
    }

    public func randomPrompt(
        in category: PromptCategory? = nil,
        effort: PromptEffort? = nil,
        format: PromptFormat? = nil,
        moodScore: Int? = nil,
        state: PromptUserState,
        excludingID: String? = nil
    ) -> DiaryPrompt {
        let visible = allVisiblePrompts(state: state)
        let filtered = visible.filter { prompt in
            if let category, prompt.category != category { return false }
            if let effort, prompt.effort != effort { return false }
            if let format, prompt.format != format { return false }
            if let moodScore, !prompt.matchesMood(moodScore) { return false }
            if let excludingID, prompt.id == excludingID { return false }
            return true
        }
        let base = filtered.isEmpty
            ? visible.filter { $0.id != excludingID }
            : filtered
        let fresh = base.filter { !state.recentShownIDs.contains($0.id) }
        let candidates = fresh.isEmpty ? base : fresh
        return candidates.randomElement() ?? Self.fallbackPrompts[0]
    }

    /// Sue Grafton "Tomorrow's Opener": extracts a trailing `Tomorrow:` or `Next:` note from a previous entry
    /// so today's session never begins cold.
    public static func extractTomorrowOpener(from entryBody: String) -> String? {
        let prefixes = ["**tomorrow:**", "tomorrow:", "**next:**", "next:"]
        let lines = entryBody.components(separatedBy: .newlines).reversed()
        for rawLine in lines {
            let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let lower = trimmed.lowercased()
            for prefix in prefixes {
                if lower.hasPrefix(prefix) {
                    let remainder = String(trimmed.dropFirst(prefix.count))
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    if remainder.count >= 4 {
                        return remainder
                    }
                }
            }
        }
        return nil
    }

    public func renderTemplate(_ template: JournalTemplate, context: TemplateContext) -> String {
        let weekdayFormatter = DateFormatter()
        weekdayFormatter.dateFormat = "EEEE"
        let weekdayName = weekdayFormatter.string(from: context.day.toDate())

        let weatherStr = context.weather.map {
            "\($0.condition), \($0.formattedTemperature(useFahrenheit: context.useFahrenheit))"
        } ?? "—"
        let locationStr = context.location?.name ?? "—"
        let musicStr = context.music.map { "\($0.title) — \($0.artist)" } ?? "—"
        let eventsStr = context.calendarEvents.isEmpty
            ? "- (No calendar events)"
            : context.calendarEvents.map { $0.hasPrefix("- ") ? $0 : "- \($0)" }.joined(separator: "\n")

        var rendered = template.body
        let replacements: [String: String] = [
            "{{date}}": context.day.isoString,
            "{{weekday}}": weekdayName,
            "{{time}}": context.timeString,
            "{{weather}}": weatherStr,
            "{{location}}": locationStr,
            "{{music}}": musicStr,
            "{{calendar_events}}": eventsStr,
            "{{random_prompt}}": context.randomPrompt
        ]
        for (token, value) in replacements {
            rendered = rendered.replacingOccurrences(of: token, with: value)
        }
        return rendered
    }

    private static let fallbackPrompts: [DiaryPrompt] = [
        DiaryPrompt(
            id: "fallback-001",
            category: .dailyCheckIn,
            text: "What would make today feel like a good day, in one sentence?",
            effort: .low,
            format: .question,
            timeWindows: [.morning]
        ),
        DiaryPrompt(
            id: "fallback-002",
            category: .quickStarts,
            text: "Right now I'm looking at…",
            effort: .low,
            format: .stem,
            timeWindows: [.anytime]
        ),
        DiaryPrompt(
            id: "fallback-003",
            category: .dailyCheckIn,
            text: "When did I feel most like myself today, and when least?",
            effort: .medium,
            format: .question,
            timeWindows: [.evening]
        )
    ]
}
