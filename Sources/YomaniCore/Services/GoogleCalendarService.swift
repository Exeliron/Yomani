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
        let recurrenceID: Date?
        let summary: String
        let location: String?
        let startDate: Date
        let endDate: Date?
        let isAllDay: Bool
        let rrule: String?
        let exdates: [Date]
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
                let parsed = Self.parseICS(text, defaultTimeZone: calendar.timeZone)
                cache[feed.id] = CachedFeed(fetchedAt: Date(), events: parsed)
                parsedEvents = parsed
            } else if let stale = cache[feed.id] {
                parsedEvents = stale.events
            } else {
                continue
            }

            let feedEvents = Self.matchingEvents(
                from: parsedEvents,
                on: day,
                idPrefix: "\(feed.id)::",
                calendarName: feed.name,
                colorHex: feed.colorHex,
                calendar: calendar
            )
            results.append(contentsOf: feedEvents)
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
        let parsed = parseICS(icsText, defaultTimeZone: calendar.timeZone)
        return matchingEvents(
            from: parsed,
            on: day,
            idPrefix: "",
            calendarName: calendarName,
            colorHex: colorHex,
            calendar: calendar
        )
    }

    private static func matchingEvents(
        from parsedEvents: [ParsedVEvent],
        on day: LocalDay,
        idPrefix: String,
        calendarName: String,
        colorHex: String,
        calendar: Calendar
    ) -> [GoogleCalendarEvent] {
        // Track rescheduled instances (RECURRENCE-ID) so parent RRULE doesn't duplicate that day's occurrence.
        var overriddenByUID: [String: Set<LocalDay>] = [:]
        for ev in parsedEvents {
            if let recID = ev.recurrenceID {
                overriddenByUID[ev.uid, default: []].insert(LocalDay(date: recID, calendar: calendar))
            }
        }

        var seenIDs: Set<String> = []
        var matches: [GoogleCalendarEvent] = []
        for (idx, ev) in parsedEvents.enumerated() {
            if ev.recurrenceID == nil,
               let overrides = overriddenByUID[ev.uid],
               overrides.contains(day) {
                continue
            }
            guard let occ = occurrenceDate(of: ev, on: day, calendar: calendar) else { continue }
            var eventID = "\(idPrefix)\(ev.uid)::\(day.isoString)"
            if seenIDs.contains(eventID) {
                eventID += "::\(idx)"
            }
            seenIDs.insert(eventID)
            matches.append(GoogleCalendarEvent(
                id: eventID,
                calendarName: calendarName,
                colorHex: colorHex,
                title: ev.summary,
                location: ev.location,
                startDate: occ,
                isAllDay: ev.isAllDay
            ))
        }

        return matches.sorted { lhs, rhs in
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

    private static func parseICS(_ text: String, defaultTimeZone: TimeZone = .current) -> [ParsedVEvent] {
        let lines = unfoldLines(text)
        var events: [ParsedVEvent] = []

        var inEvent = false
        var nestedDepth = 0
        var uid = ""
        var recurrenceID: Date?
        var summary = ""
        var location: String?
        var startDate: Date?
        var endDate: Date?
        var isAllDay = false
        var rrule: String?
        var exdates: [Date] = []
        var status = ""

        for line in lines {
            let trimmedUpper = line.trimmingCharacters(in: .whitespaces).uppercased()
            if trimmedUpper == "BEGIN:VEVENT" {
                inEvent = true
                nestedDepth = 0
                uid = UUID().uuidString
                recurrenceID = nil
                summary = ""
                location = nil
                startDate = nil
                endDate = nil
                isAllDay = false
                rrule = nil
                exdates = []
                status = ""
                continue
            }
            if trimmedUpper == "END:VEVENT" {
                if inEvent, status != "CANCELLED", let start = startDate, !summary.isEmpty {
                    events.append(ParsedVEvent(
                        uid: uid,
                        recurrenceID: recurrenceID,
                        summary: summary,
                        location: location,
                        startDate: start,
                        endDate: endDate,
                        isAllDay: isAllDay,
                        rrule: rrule,
                        exdates: exdates
                    ))
                }
                inEvent = false
                nestedDepth = 0
                continue
            }
            guard inEvent else { continue }

            // Ignore nested sub-components such as BEGIN:VALARM ... END:VALARM so their SUMMARY/DESCRIPTION never overwrite VEVENT properties.
            if trimmedUpper.hasPrefix("BEGIN:") {
                nestedDepth += 1
                continue
            }
            if trimmedUpper.hasPrefix("END:") {
                nestedDepth = max(0, nestedDepth - 1)
                continue
            }
            guard nestedDepth == 0 else { continue }

            guard let colonIdx = line.firstIndex(of: ":") else { continue }
            let propPart = String(line[..<colonIdx])
            let valuePart = String(line[line.index(after: colonIdx)...])
            let propSegments = propPart.split(separator: ";").map(String.init)
            let propName = propSegments.first?.uppercased() ?? ""
            let params = propSegments.dropFirst()

            switch propName {
            case "UID":
                uid = valuePart
            case "RECURRENCE-ID":
                let (d, _) = parseICSDate(valuePart, params: Array(params), defaultTimeZone: defaultTimeZone)
                recurrenceID = d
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
                let (parsedDate, allDay) = parseICSDate(valuePart, params: Array(params), defaultTimeZone: defaultTimeZone)
                startDate = parsedDate
                isAllDay = allDay
            case "DTEND":
                let (parsedDate, _) = parseICSDate(valuePart, params: Array(params), defaultTimeZone: defaultTimeZone)
                endDate = parsedDate
            case "EXDATE":
                for token in valuePart.split(separator: ",") {
                    let (d, _) = parseICSDate(String(token), params: Array(params), defaultTimeZone: defaultTimeZone)
                    if let d {
                        exdates.append(d)
                    }
                }
            default:
                break
            }
        }
        return events
    }

    private static func parseICSDate(_ value: String, params: [String], defaultTimeZone: TimeZone = .current) -> (Date?, Bool) {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let isDateOnly = params.contains { $0.uppercased() == "VALUE=DATE" } || trimmed.count == 8

        var tz: TimeZone = defaultTimeZone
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
            f.timeZone = defaultTimeZone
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

    /// Determines whether `ev` occurs on `targetDay` (supporting single, multi-day, and RRULE recurring events).
    private static func occurrenceDate(of ev: ParsedVEvent, on targetDay: LocalDay, calendar: Calendar) -> Date? {
        let exdateDays = Set(ev.exdates.map { LocalDay(date: $0, calendar: calendar) })
        if exdateDays.contains(targetDay) { return nil }

        let startDay = LocalDay(date: ev.startDate, calendar: calendar)
        if targetDay == startDay {
            return ev.startDate
        }

        // Check multi-day span for non-recurring events (or initial span of recurring events).
        if let endDate = ev.endDate, endDate > ev.startDate {
            let effectiveEnd: Date
            if ev.isAllDay {
                // RFC 5545: all-day DTEND is exclusive (e.g. 20261221..20261224 covers 21, 22, 23).
                effectiveEnd = endDate.addingTimeInterval(-1)
            } else {
                effectiveEnd = endDate.addingTimeInterval(-1)
            }
            let endDay = LocalDay(date: effectiveEnd, calendar: calendar)
            if targetDay > startDay && targetDay <= endDay {
                return calendar.startOfDay(for: targetDay.toDate(calendar: calendar))
            }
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
            let (untilDate, _) = parseICSDate(untilRaw, params: [], defaultTimeZone: calendar.timeZone)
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
            // Align both dates to week start (Monday by default per RFC 5545 WKST=MO, or WKST param).
            let wkst = parseWeekdayCode(rules["WKST"] ?? "MO") ?? 2
            let startWeekOffset = (startDay.weekday(calendar: calendar) - wkst + 7) % 7
            let targetWeekOffset = (targetDay.weekday(calendar: calendar) - wkst + 7) % 7
            let startWeekAnchor = startDay.adding(days: -startWeekOffset, calendar: calendar)
            let targetWeekAnchor = targetDay.adding(days: -targetWeekOffset, calendar: calendar)
            let anchorStartDate = calendar.startOfDay(for: startWeekAnchor.toDate(calendar: calendar))
            let anchorTargetDate = calendar.startOfDay(for: targetWeekAnchor.toDate(calendar: calendar))
            let weekDiff = (calendar.dateComponents([.day], from: anchorStartDate, to: anchorTargetDate).day ?? 0) / 7

            if weekDiff >= 0 && weekDiff % interval == 0 {
                let targetWeekday = targetDay.weekday(calendar: calendar) // 1=Sun...7=Sat
                let allowed: Set<Int>
                if let byDay = rules["BYDAY"] {
                    allowed = parseByDayWeekdays(byDay)
                } else {
                    allowed = [startDay.weekday(calendar: calendar)]
                }
                matches = allowed.contains(targetWeekday)
                if matches, let countLimit {
                    let perWeek = max(1, allowed.count)
                    let approxCount = ((weekDiff / interval) * perWeek) + 1
                    if approxCount > countLimit { matches = false }
                }
            }
        case "MONTHLY":
            let monthDiff = (targetDay.year - startDay.year) * 12 + (targetDay.month - startDay.month)
            if monthDiff >= 0 && monthDiff % interval == 0 {
                if let byDay = rules["BYDAY"] {
                    matches = matchesMonthlyByDay(byDay, day: targetDay, calendar: calendar)
                } else {
                    matches = targetDay.day == startDay.day
                }
                if matches, let countLimit {
                    let occIndex = (monthDiff / interval) + 1
                    if occIndex > countLimit { matches = false }
                }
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

    private static func parseWeekdayCode(_ code: String) -> Int? {
        switch code.uppercased() {
        case "SU": return 1
        case "MO": return 2
        case "TU": return 3
        case "WE": return 4
        case "TH": return 5
        case "FR": return 6
        case "SA": return 7
        default: return nil
        }
    }

    private static func parseByDayWeekdays(_ raw: String) -> Set<Int> {
        var result: Set<Int> = []
        for token in raw.split(separator: ",") {
            let suffix = String(token.suffix(2)).uppercased()
            if let wd = parseWeekdayCode(suffix) { result.insert(wd) }
        }
        return result
    }

    /// Evaluates RFC 5545 MONTHLY BYDAY clauses such as `2TU` (2nd Tuesday), `-1FR` (last Friday), or `MO`.
    private static func matchesMonthlyByDay(_ raw: String, day: LocalDay, calendar: Calendar) -> Bool {
        let targetWeekday = day.weekday(calendar: calendar)
        let targetDate = day.toDate(calendar: calendar)
        let daysInMonth = calendar.range(of: .day, in: .month, for: targetDate)?.count ?? 31
        let nthFromStart = ((day.day - 1) / 7) + 1
        let nthFromEnd = -(((daysInMonth - day.day) / 7) + 1)

        for rawToken in raw.split(separator: ",") {
            let token = String(rawToken).trimmingCharacters(in: .whitespaces).uppercased()
            guard token.count >= 2,
                  let wd = parseWeekdayCode(String(token.suffix(2))),
                  wd == targetWeekday else {
                continue
            }
            let prefix = String(token.dropLast(2))
            if prefix.isEmpty {
                return true
            }
            if let ordinal = Int(prefix) {
                if ordinal > 0 && ordinal == nthFromStart { return true }
                if ordinal < 0 && ordinal == nthFromEnd { return true }
            }
        }
        return false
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
