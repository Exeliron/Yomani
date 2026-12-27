import Foundation

/// Deterministic, dependency-free YAML frontmatter + Markdown parser and serializer.
/// Preserves unknown top-level YAML keys so external tools (e.g. Obsidian) never lose metadata.
public enum FrontmatterCodec {
    private static func makeISOFormatter() -> ISO8601DateFormatter {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }

    public static func serialize(_ entry: JournalEntry) -> String {
        let isoFormatter = makeISOFormatter()
        var lines: [String] = ["---"]
        lines.append("id: \(yamlString(entry.id))")
        lines.append("date: \(entry.day.isoString)")
        lines.append("journal: \(yamlString(entry.journalID))")
        if !entry.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            lines.append("title: \(yamlString(entry.title))")
        }
        lines.append("created_at: \(isoFormatter.string(from: entry.createdAt))")
        lines.append("updated_at: \(isoFormatter.string(from: entry.updatedAt))")
        if entry.starred { lines.append("starred: true") }
        if entry.pinned { lines.append("pinned: true") }

        if !entry.tags.isEmpty {
            lines.append("tags:")
            for tag in entry.tags.sorted() {
                lines.append("  - \(yamlString(tag))")
            }
        }

        if let mood = entry.mood {
            lines.append("mood:")
            lines.append("  score: \(mood.score)")
            if !mood.labels.isEmpty {
                let joined = mood.labels.map { yamlString($0) }.joined(separator: ", ")
                lines.append("  labels: [\(joined)]")
            }
        }

        lines.append("word_count: \(entry.wordCount)")
        lines.append("word_goal: \(entry.wordGoal)")
        lines.append("word_goal_met: \(entry.wordGoalMet ? "true" : "false")")
        if entry.writingSeconds > 0 {
            lines.append("writing_seconds: \(entry.writingSeconds)")
        }

        if !entry.habits.isEmpty {
            lines.append("habits:")
            for key in entry.habits.keys.sorted() {
                if let val = entry.habits[key] {
                    lines.append("  \(key): \(val ? "true" : "false")")
                }
            }
        }

        if !entry.habitValues.isEmpty {
            lines.append("habit_values:")
            for key in entry.habitValues.keys.sorted() {
                if let val = entry.habitValues[key] {
                    lines.append("  \(key): \(formatNumber(val))")
                }
            }
        }

        if !entry.properties.isEmpty {
            lines.append("properties:")
            for key in entry.properties.keys.sorted() {
                if let val = entry.properties[key] {
                    lines.append("  \(key): \(formatNumber(val))")
                }
            }
        }

        if let loc = entry.location {
            lines.append("location:")
            lines.append("  name: \(yamlString(loc.name))")
            if let place = loc.place, !place.isEmpty {
                lines.append("  place: \(yamlString(place))")
            }
            lines.append("  latitude: \(String(format: "%.6f", loc.latitude))")
            lines.append("  longitude: \(String(format: "%.6f", loc.longitude))")
        }

        if let weather = entry.weather {
            lines.append("weather:")
            lines.append("  condition: \(yamlString(weather.condition))")
            lines.append("  symbol: \(yamlString(weather.symbol))")
            lines.append("  temp_c: \(String(format: "%.1f", weather.tempC))")
        }

        if let music = entry.music {
            lines.append("music:")
            lines.append("  title: \(yamlString(music.title))")
            lines.append("  artist: \(yamlString(music.artist))")
        }

        if let prompt = entry.promptUsed {
            lines.append("prompt_used:")
            lines.append("  id: \(yamlString(prompt.id))")
            lines.append("  text: \(yamlString(prompt.text))")
        }

        if entry.saturdayReviewCompleted {
            lines.append("saturday_review: true")
        }

        if let sealedAt = entry.sealedAt {
            lines.append("sealed_at: \(isoFormatter.string(from: sealedAt))")
        }

        if let mirrorNote = entry.mirrorNote?.trimmingCharacters(in: .whitespacesAndNewlines),
           !mirrorNote.isEmpty {
            lines.append("mirror_note: \(yamlString(mirrorNote))")
        }

        for key in entry.extraFrontmatter.keys.sorted() {
            if let val = entry.extraFrontmatter[key] {
                if val.contains("\n") || val.hasPrefix("  ") || val.hasPrefix("\t") {
                    lines.append("\(key):")
                    for subLine in val.components(separatedBy: "\n") {
                        lines.append(subLine)
                    }
                } else {
                    lines.append("\(key): \(val)")
                }
            }
        }

        lines.append("---")
        let header = lines.joined(separator: "\n")
        if entry.body.isEmpty {
            return header + "\n"
        }
        return header + "\n\n" + entry.body
    }

    public static func parse(
        markdown: String,
        fallbackDay: LocalDay,
        fallbackJournalID: String,
        relativePath: String,
        defaultWordGoal: Int = 750
    ) -> JournalEntry {
        let isoFormatter = makeISOFormatter()
        let (yamlBlock, body) = splitFrontmatter(markdown)
        var entry = JournalEntry(
            day: fallbackDay,
            journalID: fallbackJournalID,
            body: body,
            wordGoal: defaultWordGoal,
            relativePath: relativePath
        )

        guard let yamlBlock else {
            entry.wordCount = WordCountEngine.countWords(in: body)
            entry.wordGoalMet = entry.wordCount >= entry.wordGoal
            return entry
        }

        let knownSections: Set<String> = [
            "tags", "mood", "habits", "habit_values", "properties",
            "location", "weather", "music", "prompt_used"
        ]
        var currentSection: String?
        var unknownSectionLines: [String: [String]] = [:]
        var moodScore: Int?
        var moodLabels: [String] = []
        var locName: String?
        var locPlace: String?
        var locLat: Double?
        var locLon: Double?
        var weatherCond: String?
        var weatherSymbol: String?
        var weatherTemp: Double?
        var musicTitle: String?
        var musicArtist: String?
        var promptID: String?
        var promptText: String?

        let rawLines = yamlBlock.components(separatedBy: .newlines)
        for rawLine in rawLines {
            if rawLine.trimmingCharacters(in: .whitespaces).isEmpty { continue }
            if rawLine.trimmingCharacters(in: .whitespaces).hasPrefix("#") { continue }

            let isIndented = rawLine.hasPrefix("  ") || rawLine.hasPrefix("\t")
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)

            if isIndented, let section = currentSection {
                if !knownSections.contains(section) {
                    unknownSectionLines[section, default: []].append(rawLine)
                    continue
                }
                if section == "tags" && trimmed.hasPrefix("- ") {
                    let tagVal = unquote(String(trimmed.dropFirst(2)))
                    if !tagVal.isEmpty { entry.tags.append(tagVal) }
                    continue
                }
                guard let (k, v) = splitKeyValue(trimmed) else { continue }
                switch section {
                case "mood":
                    if k == "score" { moodScore = Int(v) }
                    else if k == "labels" { moodLabels = parseInlineArray(v) }
                case "habits":
                    entry.habits[k] = parseBool(v)
                case "habit_values":
                    if let d = Double(v) { entry.habitValues[k] = d }
                case "properties":
                    if let d = Double(v) { entry.properties[k] = d }
                case "location":
                    if k == "name" { locName = unquote(v) }
                    else if k == "place" { locPlace = unquote(v) }
                    else if k == "latitude" { locLat = Double(v) }
                    else if k == "longitude" { locLon = Double(v) }
                case "weather":
                    if k == "condition" { weatherCond = unquote(v) }
                    else if k == "symbol" { weatherSymbol = unquote(v) }
                    else if k == "temp_c" { weatherTemp = Double(v) }
                case "music":
                    if k == "title" { musicTitle = unquote(v) }
                    else if k == "artist" { musicArtist = unquote(v) }
                case "prompt_used":
                    if k == "id" { promptID = unquote(v) }
                    else if k == "text" { promptText = unquote(v) }
                default:
                    break
                }
                continue
            }

            currentSection = nil
            guard let (key, value) = splitKeyValue(trimmed) else { continue }
            if value.isEmpty {
                currentSection = key
                if !knownSections.contains(key), unknownSectionLines[key] == nil {
                    unknownSectionLines[key] = []
                }
                continue
            }

            switch key {
            case "id":
                entry.id = unquote(value)
            case "date":
                if let parsedDay = LocalDay(isoString: unquote(value)) {
                    entry.day = parsedDay
                }
            case "journal":
                entry.journalID = unquote(value)
            case "title":
                entry.title = unquote(value)
            case "created_at":
                if let d = isoFormatter.date(from: unquote(value)) { entry.createdAt = d }
            case "updated_at":
                if let d = isoFormatter.date(from: unquote(value)) { entry.updatedAt = d }
            case "starred":
                entry.starred = parseBool(value)
            case "pinned":
                entry.pinned = parseBool(value)
            case "tags":
                entry.tags = parseInlineArray(value)
            case "word_count":
                if let w = Int(value) { entry.wordCount = w }
            case "word_goal":
                if let g = Int(value) { entry.wordGoal = g }
            case "word_goal_met":
                entry.wordGoalMet = parseBool(value)
            case "writing_seconds":
                if let s = Int(value) { entry.writingSeconds = s }
            case "saturday_review":
                entry.saturdayReviewCompleted = parseBool(value)
            case "sealed_at":
                if let d = isoFormatter.date(from: unquote(value)) { entry.sealedAt = d }
            case "mirror_note":
                let note = unquote(value)
                entry.mirrorNote = note.isEmpty ? nil : note
            default:
                entry.extraFrontmatter[key] = value
            }
        }

        for (sectionKey, sectionLines) in unknownSectionLines where !sectionLines.isEmpty {
            entry.extraFrontmatter[sectionKey] = sectionLines.joined(separator: "\n")
        }

        if let score = moodScore {
            entry.mood = MoodCheckIn(score: score, labels: moodLabels)
        }
        if let name = locName, let lat = locLat, let lon = locLon {
            entry.location = EntryLocation(name: name, place: locPlace, latitude: lat, longitude: lon)
        }
        if let cond = weatherCond, let sym = weatherSymbol, let temp = weatherTemp {
            entry.weather = EntryWeather(condition: cond, symbol: sym, tempC: temp)
        }
        if let t = musicTitle, let a = musicArtist {
            entry.music = EntryMusic(title: t, artist: a)
        }
        if let pid = promptID, let ptxt = promptText {
            entry.promptUsed = EntryPromptUsed(id: pid, text: ptxt)
        }

        // Always keep wordCount authoritative from the actual Markdown body.
        let computedWords = WordCountEngine.countWords(in: entry.body)
        entry.wordCount = computedWords
        entry.wordGoalMet = computedWords >= entry.wordGoal
        return entry
    }

    // MARK: - Helpers

    private static func splitFrontmatter(_ text: String) -> (String?, String) {
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n")
        guard normalized.hasPrefix("---\n") else {
            return (nil, normalized)
        }
        let afterOpen = normalized.dropFirst(4)
        if let closeRange = afterOpen.range(of: "\n---\n") {
            let yaml = String(afterOpen[..<closeRange.lowerBound])
            var body = String(afterOpen[closeRange.upperBound...])
            if body.hasPrefix("\n") {
                body.removeFirst()
            }
            return (yaml, body)
        }
        if afterOpen.hasSuffix("\n---") {
            let yaml = String(afterOpen.dropLast(4))
            return (yaml, "")
        }
        return (nil, normalized)
    }

    private static func splitKeyValue(_ line: String) -> (String, String)? {
        guard let colonIdx = line.firstIndex(of: ":") else { return nil }
        let key = String(line[..<colonIdx]).trimmingCharacters(in: .whitespaces)
        let val = String(line[line.index(after: colonIdx)...]).trimmingCharacters(in: .whitespaces)
        return key.isEmpty ? nil : (key, val)
    }

    private static func yamlString(_ raw: String) -> String {
        let escaped = raw
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "\\n")
        return "\"\(escaped)\""
    }

    private static func unquote(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespaces)
        let isDoubleQuoted = s.count >= 2 && s.hasPrefix("\"") && s.hasSuffix("\"")
        let isSingleQuoted = s.count >= 2 && s.hasPrefix("'") && s.hasSuffix("'")
        if isDoubleQuoted || isSingleQuoted {
            s = String(s.dropFirst().dropLast())
        }
        if isSingleQuoted {
            return s.replacingOccurrences(of: "''", with: "'")
        }
        var result = ""
        result.reserveCapacity(s.count)
        var idx = s.startIndex
        while idx < s.endIndex {
            let ch = s[idx]
            if ch == "\\" {
                let next = s.index(after: idx)
                if next < s.endIndex {
                    switch s[next] {
                    case "n": result.append("\n")
                    case "r": result.append("\r")
                    case "t": result.append("\t")
                    case "\"": result.append("\"")
                    case "\\": result.append("\\")
                    default:
                        result.append("\\")
                        result.append(s[next])
                    }
                    idx = s.index(after: next)
                    continue
                }
            }
            result.append(ch)
            idx = s.index(after: idx)
        }
        return result
    }

    private static func parseInlineArray(_ raw: String) -> [String] {
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        guard trimmed.hasPrefix("[") && trimmed.hasSuffix("]") else {
            return trimmed.isEmpty ? [] : [unquote(trimmed)]
        }
        let inner = String(trimmed.dropFirst().dropLast())
        if inner.trimmingCharacters(in: .whitespaces).isEmpty { return [] }

        var items: [String] = []
        var current = ""
        var inDoubleQuotes = false
        var inSingleQuotes = false
        var escaped = false

        for ch in inner {
            if escaped {
                current.append(ch)
                escaped = false
                continue
            }
            if ch == "\\" && inDoubleQuotes {
                current.append(ch)
                escaped = true
                continue
            }
            if ch == "\"" && !inSingleQuotes {
                inDoubleQuotes.toggle()
                current.append(ch)
            } else if ch == "'" && !inDoubleQuotes {
                inSingleQuotes.toggle()
                current.append(ch)
            } else if ch == "," && !inDoubleQuotes && !inSingleQuotes {
                let val = unquote(current)
                if !val.isEmpty { items.append(val) }
                current = ""
            } else {
                current.append(ch)
            }
        }
        let lastVal = unquote(current)
        if !lastVal.isEmpty { items.append(lastVal) }
        return items
    }

    private static func parseBool(_ raw: String) -> Bool {
        let lower = unquote(raw).lowercased()
        return lower == "true" || lower == "yes" || lower == "1"
    }

    private static func formatNumber(_ val: Double) -> String {
        if val.rounded() == val {
            return String(Int(val))
        }
        return String(format: "%.2f", val)
    }
}
