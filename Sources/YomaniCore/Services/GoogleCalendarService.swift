import Foundation

public struct GoogleCalendarEvent: Identifiable, Hashable, Sendable {
    public let id: String
    public let calendarName: String
    public let colorHex: String
    public let title: String
    public let location: String?
    public let startDate: Date
    public let isAllDay: Bool

    public init(
        id: String,
        calendarName: String,
        colorHex: String,
        title: String,
        location: String? = nil,
        startDate: Date,
        isAllDay: Bool
    ) {
        self.id = id
        self.calendarName = calendarName
        self.colorHex = colorHex
        self.title = title
        self.location = location
        self.startDate = startDate
        self.isAllDay = isAllDay
    }
}

public enum GoogleCalendarError: Error, LocalizedError, Sendable {
    case invalidURL
    case fetchFailed(String)
    case invalidICS

    public var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Please enter a valid Google Calendar iCal (.ics) URL starting with https://."
        case .fetchFailed(let msg):
            return "Could not fetch Google Calendar: \(msg)"
        case .invalidICS:
            return "The URL did not return a valid iCalendar (.ics) feed."
        }
    }
}

/// Fetches, caches, and parses Google Calendar secret/public iCalendar (.ics) feeds (RFC 5545),
/// including timezones, all-day events, recurring rules (DAILY, WEEKLY+BYDAY, MONTHLY, YEARLY), and EXDATE exclusions.
public actor GoogleCalendarService {
    private struct CachedFeed {
        let fetchedAt: Date
        let events: [ParsedVEvent]
    }

    private struct ParsedVEvent: Sendable {
        let uid: String
        let summary: String
        let location: String?
        let startDate: Date
        let isAllDay: Bool
        let rrule: String?
        let exdates: Set<LocalDay>
    }

    private var cache: [String: CachedFeed] = [:]
    private let cacheTTL: TimeInterval = 600 // 10 minutes

    public init() {}

    public func invalidateCache() {
        cache.removeAll()
    }

    /// Validates that a Google Calendar iCal URL is reachable and parses cleanly.
    public func validateFeedURL(_ rawURL: String) async throws -> Int {
        guard let url = URL(string: rawURL.trimmingCharacters(in: .whitespacesAndNewlines)),
              url.scheme == "https" || url.scheme == "http" else {
            throw GoogleCalendarError.invalidURL
        }
        let text = try await downloadICS(from: url)
        guard text.contains("BEGIN:VCALENDAR") else {
            throw GoogleCalendarError.invalidICS
        }
        let parsed = Self.parseICS(text)
        return parsed.count
    }

    /// Fetches all events matching `day` across all enabled Google Calendar feeds.
    public func fetchEvents(
        for day: LocalDay,
        feeds: [GoogleCalendarFeed],
        forceRefresh: Bool = false,
        calendar: Calendar = .current
    ) async -> [GoogleCalendarEvent] {
        var results: [GoogleCalendarEvent] = []

        for feed in feeds where feed.isEnabled {
            guard let rawURL = KeychainStore.loadCalendarFeedURL(forFeedID: feed.id),
                  let url = URL(string: rawURL) else {
                continue
            }

            let parsedEvents: [ParsedVEvent]
            if !forceRefresh,
               let cached = cache[feed.id],
               Date().timeIntervalSince(cached.fetchedAt) < cacheTTL {
                parsedEvents = cached.events
            } else if let text = try? await downloadICS(from: url), text.contains("BEGIN:VCALENDAR") {
                let parsed = Self.parseICS(text)
                cache[feed.id] = CachedFeed(fetchedAt: Date(), events: parsed)
                parsedEvents = parsed
            } else if let stale = cache[feed.id] {
                parsedEvents = stale.events
            } else {
                continue
            }

            for ev in parsedEvents {
                if let occurrenceDate = Self.occurrenceDate(of: ev, on: day, calendar: calendar) {
                    results.append(GoogleCalendarEvent(
                        id: "\(feed.id)::\(ev.uid)::\(day.isoString)",
                        calendarName: feed.name,
                        colorHex: feed.colorHex,
                        title: ev.summary,
                        location: ev.location,
                        startDate: occurrenceDate,
                        isAllDay: ev.isAllDay
                    ))
                }
            }
        }

        return results.sorted { lhs, rhs in
            if lhs.isAllDay != rhs.isAllDay { return lhs.isAllDay }
            return lhs.startDate < rhs.startDate
        }
    }

    /// Pure deterministic helper for unit testing ICS parsing & daily matching without network calls.
    public static func events(
        fromICS icsText: String,
        on day: LocalDay,
        calendarName: String = "Google Calendar",
        colorHex: String = "#4285F4",
        calendar: Calendar = .current
    ) -> [GoogleCalendarEvent] {
        let parsed = parseICS(icsText)
        return parsed.compactMap { ev -> GoogleCalendarEvent? in
            guard let occ = occurrenceDate(of: ev, on: day, calendar: calendar) else { return nil }
            return GoogleCalendarEvent(
                id: "\(ev.uid)::\(day.isoString)",
                calendarName: calendarName,
                colorHex: colorHex,
                title: ev.summary,
                location: ev.location,
                startDate: occ,
                isAllDay: ev.isAllDay
            )
        }.sorted { lhs, rhs in
            if lhs.isAllDay != rhs.isAllDay { return lhs.isAllDay }
            return lhs.startDate < rhs.startDate
        }
    }

    // MARK: - Network

    private func downloadICS(from url: URL) async throws -> String {
        var req = URLRequest(url: url)
        req.timeoutInterval = 15
        let (data, resp) = try await URLSession.shared.data(for: req)
        if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw GoogleCalendarError.fetchFailed("HTTP \(http.statusCode)")
        }
        guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
            throw GoogleCalendarError.invalidICS
        }
        return text
    }

    // MARK: - RFC 5545 iCalendar Parser

    private static func unfoldLines(_ text: String) -> [String] {
        let normalized = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        var result: [String] = []
        for rawLine in normalized.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = String(rawLine)
            if (line.hasPrefix(" ") || line.hasPrefix("\t")), !result.isEmpty {
                result[result.count - 1] += String(line.dropFirst())
            } else {
                result.append(line)
            }
        }
        return result
    }

    private static func parseICS(_ text: String) -> [ParsedVEvent] {
        let lines = unfoldLines(text)
        var events: [ParsedVEvent] = []

        var inEvent = false
        var uid = ""
        var summary = ""
        var location: String?
        var startDate: Date?
        var isAllDay = false
        var rrule: String?
        var exdates: Set<LocalDay> = []
        var status = ""

        for line in lines {
            if line == "BEGIN:VEVENT" {
                inEvent = true
                uid = UUID().uuidString
                summary = ""
                location = nil
                startDate = nil
                isAllDay = false
                rrule = nil
                exdates = []
                status = ""
                continue
            }
            if line == "END:VEVENT" {
                if inEvent, status != "CANCELLED", let start = startDate, !summary.isEmpty {
                    events.append(ParsedVEvent(
                        uid: uid,
                        summary: summary,
                        location: location,
                        startDate: start,
                        isAllDay: isAllDay,
                        rrule: rrule,
                        exdates: exdates
                    ))
                }
                inEvent = false
                continue
            }
            guard inEvent, let colonIdx = line.firstIndex(of: ":") else { continue }
            let propPart = String(line[..<colonIdx])
            let valuePart = String(line[line.index(after: colonIdx)...])
            let propSegments = propPart.split(separator: ";").map(String.init)
            let propName = propSegments.first?.uppercased() ?? ""
            let params = propSegments.dropFirst()

            switch propName {
            case "UID":
                uid = valuePart
            case "SUMMARY":
                summary = unescapeICS(valuePart)
            case "LOCATION":
                let loc = unescapeICS(valuePart)
                if !loc.isEmpty { location = loc }
            case "STATUS":
                status = valuePart.uppercased()
            case "RRULE":
                rrule = valuePart
            case "DTSTART":
                let (parsedDate, allDay) = parseICSDate(valuePart, params: Array(params))
                startDate = parsedDate
                isAllDay = allDay
            case "EXDATE":
                for token in valuePart.split(separator: ",") {
                    let (d, _) = parseICSDate(String(token), params: Array(params))
                    if let d {
                        exdates.insert(LocalDay(date: d))
                    }
                }
            default:
                break
            }
        }
        return events
    }

    private static func parseICSDate(_ value: String, params: [String]) -> (Date?, Bool) {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let isDateOnly = params.contains { $0.uppercased() == "VALUE=DATE" } || trimmed.count == 8

        var tz: TimeZone = .current
        for param in params {
            if param.uppercased().hasPrefix("TZID=") {
                let tzName = String(param.dropFirst(5)).trimmingCharacters(in: CharacterSet(charactersIn: "\""))
                if let resolved = TimeZone(identifier: tzName) {
                    tz = resolved
                }
            }
        }

        if isDateOnly {
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.timeZone = .current
            f.dateFormat = "yyyyMMdd"
            return (f.date(from: String(trimmed.prefix(8))), true)
        }

        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        if trimmed.hasSuffix("Z") {
            f.timeZone = TimeZone(secondsFromGMT: 0)
            f.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
            return (f.date(from: trimmed), false)
        } else {
            f.timeZone = tz
            f.dateFormat = "yyyyMMdd'T'HHmmss"
            return (f.date(from: trimmed), false)
        }
    }

    /// Determines whether `ev` occurs on `targetDay` (supporting single events and RRULE recurrence).
    private static func occurrenceDate(of ev: ParsedVEvent, on targetDay: LocalDay, calendar: Calendar) -> Date? {
        if ev.exdates.contains(targetDay) { return nil }
        let startDay = LocalDay(date: ev.startDate, calendar: calendar)
        if targetDay == startDay {
            return ev.startDate
        }
        guard targetDay > startDay, let rrule = ev.rrule else { return nil }

        var rules: [String: String] = [:]
        for pair in rrule.split(separator: ";") {
            let kv = pair.split(separator: "=", maxSplits: 1)
            if kv.count == 2 {
                rules[String(kv[0]).uppercased()] = String(kv[1]).uppercased()
            }
        }
        guard let freq = rules["FREQ"] else { return nil }
        let interval = max(1, Int(rules["INTERVAL"] ?? "1") ?? 1)

        if let untilRaw = rules["UNTIL"] {
            let (untilDate, _) = parseICSDate(untilRaw, params: [])
            if let untilDate, targetDay > LocalDay(date: untilDate, calendar: calendar) {
                return nil
            }
        }

        let startMidnight = calendar.startOfDay(for: ev.startDate)
        let targetMidnight = calendar.startOfDay(for: targetDay.toDate(calendar: calendar))
        let dayDiff = calendar.dateComponents([.day], from: startMidnight, to: targetMidnight).day ?? -1
        guard dayDiff >= 0 else { return nil }

        let countLimit = rules["COUNT"].flatMap(Int.init)
        var matches = false

        switch freq {
        case "DAILY":
            if dayDiff % interval == 0 {
                let occIndex = (dayDiff / interval) + 1
                matches = countLimit.map { occIndex <= $0 } ?? true
            }
        case "WEEKLY":
            let weekDiff = dayDiff / 7
            if weekDiff % interval == 0 {
                let targetWeekday = targetDay.weekday(calendar: calendar) // 1=Sun...7=Sat
                if let byDay = rules["BYDAY"] {
                    let allowed = parseByDayWeekdays(byDay)
                    matches = allowed.contains(targetWeekday)
                } else {
                    matches = targetWeekday == startDay.weekday(calendar: calendar)
                }
                if matches, let countLimit {
                    let perWeek = max(1, rules["BYDAY"].map { parseByDayWeekdays($0).count } ?? 1)
                    let approxCount = ((weekDiff / interval) * perWeek) + 1
                    if approxCount > countLimit { matches = false }
                }
            }
        case "MONTHLY":
            let monthDiff = (targetDay.year - startDay.year) * 12 + (targetDay.month - startDay.month)
            if monthDiff >= 0 && monthDiff % interval == 0 && targetDay.day == startDay.day {
                let occIndex = (monthDiff / interval) + 1
                matches = countLimit.map { occIndex <= $0 } ?? true
            }
        case "YEARLY":
            let yearDiff = targetDay.year - startDay.year
            if yearDiff >= 0 && yearDiff % interval == 0 && targetDay.month == startDay.month && targetDay.day == startDay.day {
                let occIndex = (yearDiff / interval) + 1
                matches = countLimit.map { occIndex <= $0 } ?? true
            }
        default:
            break
        }

        guard matches else { return nil }
        if ev.isAllDay {
            return targetMidnight
        }
        let timeComps = calendar.dateComponents([.hour, .minute, .second], from: ev.startDate)
        var targetComps = calendar.dateComponents([.year, .month, .day], from: targetMidnight)
        targetComps.hour = timeComps.hour
        targetComps.minute = timeComps.minute
        targetComps.second = timeComps.second
        return calendar.date(from: targetComps) ?? targetMidnight
    }

    private static func parseByDayWeekdays(_ raw: String) -> Set<Int> {
        let map: [String: Int] = [
            "SU": 1, "MO": 2, "TU": 3, "WE": 4, "TH": 5, "FR": 6, "SA": 7
        ]
        var result: Set<Int> = []
        for token in raw.split(separator: ",") {
            let suffix = String(token.suffix(2)).uppercased()
            if let wd = map[suffix] { result.insert(wd) }
        }
        return result
    }

    private static func unescapeICS(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\n", with: " ")
            .replacingOccurrences(of: "\\N", with: " ")
            .replacingOccurrences(of: "\\,", with: ",")
            .replacingOccurrences(of: "\\;", with: ";")
            .replacingOccurrences(of: "\\\\", with: "\\")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
