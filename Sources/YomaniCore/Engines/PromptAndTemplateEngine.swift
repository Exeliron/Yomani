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

/// Loads and manages the 500+ offline diary prompt bank and dynamic Markdown templates.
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

    /// Deterministic Prompt of the Day seeded by the calendar day so reopening Yomani keeps the same calm prompt.
    public func promptOfTheDay(for day: LocalDay, state: PromptUserState) -> DiaryPrompt {
        let pool = allVisiblePrompts(state: state)
        guard !pool.isEmpty else { return Self.fallbackPrompts[0] }
        let seed = abs(day.year * 10_000 + day.month * 100 + day.day)
        return pool[seed % pool.count]
    }

    public func randomPrompt(
        in category: PromptCategory? = nil,
        state: PromptUserState,
        excludingID: String? = nil
    ) -> DiaryPrompt {
        let base = allVisiblePrompts(state: state).filter { prompt in
            if let category, prompt.category != category { return false }
            if let excludingID, prompt.id == excludingID { return false }
            return true
        }
        let fresh = base.filter { !state.recentShownIDs.contains($0.id) }
        let candidates = fresh.isEmpty ? base : fresh
        return candidates.randomElement() ?? Self.fallbackPrompts[0]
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
            : context.calendarEvents.map { "- \($0)" }.joined(separator: "\n")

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
        DiaryPrompt(id: "fallback-001", category: .morning, text: "What is the single most important thing on your mind this morning, and why does it matter today?"),
        DiaryPrompt(id: "fallback-002", category: .kickstarters, text: "Write without stopping for five minutes about the first honest thought that surfaces right now."),
        DiaryPrompt(id: "fallback-003", category: .evening, text: "What moment from today would you want to remember five years from now?")
    ]
}
