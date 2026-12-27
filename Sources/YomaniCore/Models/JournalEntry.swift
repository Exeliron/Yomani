import Foundation

/// A local calendar date without timezone shift (`YYYY-MM-DD`).
public struct LocalDay: Codable, Hashable, Comparable, Sendable, CustomStringConvertible {
    public let year: Int
    public let month: Int
    public let day: Int

    public init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    public init(date: Date, calendar: Calendar = .current) {
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        self.year = comps.year ?? 2026
        self.month = comps.month ?? 1
        self.day = comps.day ?? 1
    }

    /// Computes today's logical journal day respecting a late-night end-of-day cutoff hour (e.g., 3 AM).
    public static func logicalToday(
        now: Date = Date(),
        cutoffHour: Int = 3,
        calendar: Calendar = .current
    ) -> LocalDay {
        let clampedCutoff = min(max(cutoffHour, 0), 23)
        let hour = calendar.component(.hour, from: now)
        if clampedCutoff > 0 && hour < clampedCutoff,
           let yesterday = calendar.date(byAdding: .day, value: -1, to: now) {
            return LocalDay(date: yesterday, calendar: calendar)
        }
        return LocalDay(date: now, calendar: calendar)
    }

    /// Computes the next wall-clock timestamp when `logicalToday(cutoffHour:)` advances to the following day.
    public static func nextLogicalDayBoundary(
        after now: Date = Date(),
        cutoffHour: Int = 3,
        calendar: Calendar = .current
    ) -> Date {
        let clampedCutoff = min(max(cutoffHour, 0), 23)
        let today = logicalToday(now: now, cutoffHour: clampedCutoff, calendar: calendar)
        let nextDay = today.adding(days: 1, calendar: calendar)
        var comps = DateComponents()
        comps.year = nextDay.year
        comps.month = nextDay.month
        comps.day = nextDay.day
        comps.hour = clampedCutoff
        comps.minute = 0
        comps.second = 1
        if let boundary = calendar.date(from: comps), boundary > now {
            return boundary
        }
        return now.addingTimeInterval(60)
    }

    public init?(isoString: String) {
        let trimmed = isoString.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = trimmed.split(separator: "-")
        guard parts.count == 3,
              let y = Int(parts[0]),
              let m = Int(parts[1]),
              let d = Int(parts[2]),
              (1...9999).contains(y),
              (1...12).contains(m),
              (1...31).contains(d) else {
            return nil
        }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        let comps = DateComponents(year: y, month: m, day: d, hour: 12)
        guard let date = cal.date(from: comps) else { return nil }
        let verified = cal.dateComponents([.year, .month, .day], from: date)
        guard verified.year == y && verified.month == m && verified.day == d else {
            return nil
        }
        self.year = y
        self.month = m
        self.day = d
    }

    public var isoString: String {
        String(format: "%04d-%02d-%02d", year, month, day)
    }

    public var monthDayKey: String {
        String(format: "%02d-%02d", month, day)
    }

    public var yearString: String {
        String(format: "%04d", year)
    }

    public var monthString: String {
        String(format: "%02d", month)
    }

    public var description: String { isoString }

    public func toDate(calendar: Calendar = .current) -> Date {
        var comps = DateComponents()
        comps.year = year
        comps.month = month
        comps.day = day
        comps.hour = 12
        return calendar.date(from: comps) ?? Date()
    }

    public func adding(days: Int, calendar: Calendar = .current) -> LocalDay {
        let base = toDate(calendar: calendar)
        let shifted = calendar.date(byAdding: .day, value: days, to: base) ?? base
        return LocalDay(date: shifted, calendar: calendar)
    }

    /// 1 = Sunday ... 7 = Saturday (standard Gregorian Calendar weekday).
    public func weekday(calendar: Calendar = .current) -> Int {
        calendar.component(.weekday, from: toDate(calendar: calendar))
    }

    public static func < (lhs: LocalDay, rhs: LocalDay) -> Bool {
        if lhs.year != rhs.year { return lhs.year < rhs.year }
        if lhs.month != rhs.month { return lhs.month < rhs.month }
        return lhs.day < rhs.day
    }
}

public struct MoodCheckIn: Codable, Hashable, Sendable {
    /// 1 (Rough) to 5 (Great)
    public var score: Int
    public var labels: [String]

    public init(score: Int, labels: [String] = []) {
        self.score = min(max(score, 1), 5)
        self.labels = labels
    }

    public static let defaultEmotionLabels: [String] = [
        "calm", "grateful", "energized", "focused", "hopeful",
        "tired", "anxious", "stressed", "reflective", "proud"
    ]

    public var emoji: String {
        switch score {
        case 1: return "🌧️"
        case 2: return "🌥️"
        case 3: return "🌤️"
        case 4: return "☀️"
        default: return "✨"
        }
    }

    public var title: String {
        switch score {
        case 1: return "Rough"
        case 2: return "Low"
        case 3: return "Steady"
        case 4: return "Good"
        default: return "Great"
        }
    }
}

public struct EntryLocation: Codable, Hashable, Sendable {
    public var name: String
    public var place: String?
    public var latitude: Double
    public var longitude: Double

    public init(name: String, place: String? = nil, latitude: Double, longitude: Double) {
        self.name = name
        self.place = place
        self.latitude = latitude
        self.longitude = longitude
    }
}

public struct EntryWeather: Codable, Hashable, Sendable {
    public var condition: String
    public var symbol: String
    public var tempC: Double

    public init(condition: String, symbol: String, tempC: Double) {
        self.condition = condition
        self.symbol = symbol
        self.tempC = tempC
    }

    public var tempF: Double {
        (tempC * 9.0 / 5.0) + 32.0
    }

    public func formattedTemperature(useFahrenheit: Bool) -> String {
        if useFahrenheit {
            return String(format: "%.0f°F", tempF)
        }
        return String(format: "%.0f°C", tempC)
    }
}

public struct EntryMusic: Codable, Hashable, Sendable {
    public var title: String
    public var artist: String

    public init(title: String, artist: String) {
        self.title = title
        self.artist = artist
    }
}

public struct EntryPromptUsed: Codable, Hashable, Sendable {
    public var id: String
    public var text: String

    public init(id: String, text: String) {
        self.id = id
        self.text = text
    }
}

/// Complete representation of one daily Markdown file inside a journal.
public struct JournalEntry: Identifiable, Codable, Hashable, Sendable {
    public var id: String
    public var day: LocalDay
    public var journalID: String
    public var title: String
    public var body: String
    public var createdAt: Date
    public var updatedAt: Date
    public var starred: Bool
    public var pinned: Bool
    public var tags: [String]
    public var mood: MoodCheckIn?
    public var wordCount: Int
    public var wordGoal: Int
    public var wordGoalMet: Bool
    public var writingSeconds: Int
    public var habits: [String: Bool]
    public var habitValues: [String: Double]
    public var properties: [String: Double]
    public var location: EntryLocation?
    public var weather: EntryWeather?
    public var music: EntryMusic?
    public var promptUsed: EntryPromptUsed?
    public var saturdayReviewCompleted: Bool
    /// Timestamp when the user sealed this page via the closing ritual.
    public var sealedAt: Date?
    /// Optional saved Mirror Card / AI editorial marginalia note for this page.
    public var mirrorNote: String?
    /// Preserves arbitrary user/external YAML frontmatter keys for lossless round-tripping.
    public var extraFrontmatter: [String: String]
    /// Relative path inside the vault root (e.g. `Personal/2026/12/2026-12-21.md`).
    public var relativePath: String

    public init(
        id: String? = nil,
        day: LocalDay,
        journalID: String,
        title: String = "",
        body: String = "",
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        starred: Bool = false,
        pinned: Bool = false,
        tags: [String] = [],
        mood: MoodCheckIn? = nil,
        wordCount: Int = 0,
        wordGoal: Int = 750,
        wordGoalMet: Bool = false,
        writingSeconds: Int = 0,
        habits: [String: Bool] = [:],
        habitValues: [String: Double] = [:],
        properties: [String: Double] = [:],
        location: EntryLocation? = nil,
        weather: EntryWeather? = nil,
        music: EntryMusic? = nil,
        promptUsed: EntryPromptUsed? = nil,
        saturdayReviewCompleted: Bool = false,
        sealedAt: Date? = nil,
        mirrorNote: String? = nil,
        extraFrontmatter: [String: String] = [:],
        relativePath: String = ""
    ) {
        self.id = id ?? "\(day.isoString)-\(journalID.lowercased())"
        self.day = day
        self.journalID = journalID
        self.title = title
        self.body = body
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.starred = starred
        self.pinned = pinned
        self.tags = tags
        self.mood = mood
        self.wordCount = wordCount
        self.wordGoal = wordGoal
        self.wordGoalMet = wordGoalMet
        self.writingSeconds = writingSeconds
        self.habits = habits
        self.habitValues = habitValues
        self.properties = properties
        self.location = location
        self.weather = weather
        self.music = music
        self.promptUsed = promptUsed
        self.saturdayReviewCompleted = saturdayReviewCompleted
        self.sealedAt = sealedAt
        self.mirrorNote = mirrorNote
        self.extraFrontmatter = extraFrontmatter
        self.relativePath = relativePath
    }

    public var displayTitle: String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        let firstLine = body
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { line in
                !line.isEmpty && !line.hasPrefix("### ") && !line.hasPrefix("![")
            }
        if let firstLine {
            let cleaned = firstLine.trimmingCharacters(in: CharacterSet(charactersIn: "#>* -"))
            if !cleaned.isEmpty {
                return String(cleaned.prefix(64))
            }
        }
        return day.isoString
    }

    public var bodyPreview: String {
        let lines = body
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("![") && !$0.hasPrefix("### ") }
        return lines.prefix(3).joined(separator: " ")
    }

    /// Extracts relative media paths referenced in Markdown `![](path)` syntax.
    public var referencedMediaRelativePaths: [String] {
        let pattern = #"!\[[^\]]*\]\(([^)]+)\)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let nsRange = NSRange(body.startIndex..<body.endIndex, in: body)
        return regex.matches(in: body, range: nsRange).compactMap { match in
            guard match.numberOfRanges >= 2,
                  let range = Range(match.range(at: 1), in: body) else { return nil }
            return String(body[range]).trimmingCharacters(in: .whitespaces)
        }
    }
}

public struct EntryMediaItem: Identifiable, Hashable, Sendable {
    public let id: String
    public let entryID: String
    public let journalID: String
    public let day: LocalDay
    public let fileURL: URL
    public let relativePath: String

    public init(entryID: String, journalID: String, day: LocalDay, fileURL: URL, relativePath: String) {
        self.id = "\(entryID)::\(relativePath)"
        self.entryID = entryID
        self.journalID = journalID
        self.day = day
        self.fileURL = fileURL
        self.relativePath = relativePath
    }
}

public struct SearchFilter: Hashable, Sendable {
    public var query: String = ""
    public var journalID: String? = nil
    public var tag: String? = nil
    public var starredOnly: Bool = false
    public var goalMetOnly: Bool = false
    public var hasMediaOnly: Bool = false
    public var minimumMood: Int? = nil
    public var weatherCondition: String? = nil
    public var startDay: LocalDay? = nil
    public var endDay: LocalDay? = nil

    public init() {}

    public var isActive: Bool {
        !query.trimmingCharacters(in: .whitespaces).isEmpty ||
        tag != nil ||
        starredOnly ||
        goalMetOnly ||
        hasMediaOnly ||
        minimumMood != nil ||
        weatherCondition != nil ||
        startDay != nil ||
        endDay != nil
    }
}
