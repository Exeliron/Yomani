import Foundation

public enum BYOAIError: Error, LocalizedError, Sendable {
    case missingAPIKey(AIProviderKind)
    case aiDisabledForJournal
    case emptyContent
    case networkFailure(String)
    case invalidResponse

    public var errorDescription: String? {
        switch self {
        case .missingAPIKey(let provider):
            return "No API key configured for \(provider.displayName). Add your key in Settings → AI."
        case .aiDisabledForJournal:
            return "AI reflection is disabled for this journal. Enable 'Allow AI' on the journal to use opt-in reflection."
        case .emptyContent:
            return "Write a few sentences first before asking for reflection."
        case .networkFailure(let message):
            return "AI request failed: \(message)"
        case .invalidResponse:
            return "Could not parse the AI provider's response."
        }
    }
}

public struct TitleAndTagsSuggestion: Sendable {
    public let title: String
    public let tags: [String]
}

/// Strictly opt-in Bring-Your-Own-Key HTTPS client supporting Anthropic Claude, OpenAI, and Google Gemini.
/// Never executes in the background; only called upon explicit user action.
public enum BYOAIService {
    public static func goDeeperPrompts(
        entryBody: String,
        provider: AIProviderKind,
        modelOverride: String = ""
    ) async throws -> [String] {
        let trimmed = entryBody.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw BYOAIError.emptyContent }

        let systemPrompt = """
        You are a sharp, grounded, non-preachy journaling companion.
        Read the user's journal entry and propose exactly 3 concrete, specific follow-up prompts anchored directly in what they actually wrote:
        1. Dig one layer underneath a specific detail, worry, or assumption in the entry (avoid surface clichés).
        2. Create cognitive distance via a perspective shift or contradiction (e.g., what they'd tell a friend who wrote this, the other person's view, or naming both sides of a mixed feeling).
        3. Offer concrete agency or a sideways sensory hook (a boundary, the smallest bad-day next step, or a concrete detail they glossed over).
        Keep each prompt short, direct, and easy to answer in 10 seconds. No therapy-speak, no generic "how does that make you feel?" questions.
        Match the language of the entry (e.g., Hebrew if written in Hebrew, English if English).
        Output ONLY the 3 prompts, one per line, without numbering or preamble.
        """
        let response = try await sendPrompt(
            system: systemPrompt,
            user: trimmed,
            provider: provider,
            modelOverride: modelOverride
        )
        let lines = response
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " -•0123456789.)\t")) }
            .filter { !$0.isEmpty }
        return Array(lines.prefix(3))
    }

    public static func reflectionSummary(
        entries: [JournalEntry],
        rangeLabel: String,
        provider: AIProviderKind,
        modelOverride: String = ""
    ) async throws -> String {
        let combined = entries
            .sorted { $0.day < $1.day }
            .map { "[\($0.day.isoString)] \($0.displayTitle)\n\($0.body)" }
            .joined(separator: "\n\n---\n\n")
        guard !combined.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw BYOAIError.emptyContent
        }

        let systemPrompt = """
        You are a warm, incisive editorial reflection assistant summarizing a user's private journal entries for \(rangeLabel).
        Match the primary language of the entries. Provide a concise Markdown summary with 4 brief sections:
        1. **Key Themes**
        2. **Bright Moments & Wins**
        3. **Recurring Tensions or Drains**
        4. **One Question to Carry Forward**
        Keep it grounded strictly in what the user actually wrote. No therapy-speak or fluff.
        """
        return try await sendPrompt(
            system: systemPrompt,
            user: String(combined.prefix(24_000)),
            provider: provider,
            modelOverride: modelOverride
        )
    }

    public static func suggestTitleAndTags(
        entryBody: String,
        existingTags: [String],
        provider: AIProviderKind,
        modelOverride: String = ""
    ) async throws -> TitleAndTagsSuggestion {
        let trimmed = entryBody.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw BYOAIError.emptyContent }

        let vocab = existingTags.prefix(40).joined(separator: ", ")
        let systemPrompt = """
        Suggest a short editorial title (3-7 words) and 2 to 4 lowercase single-word or hyphenated tags for this journal entry.
        Prefer reusing relevant tags from the user's vocabulary when appropriate: [\(vocab)].
        Match the language of the entry for the title.
        Respond strictly in JSON: {"title": "...", "tags": ["tag1", "tag2"]}
        """
        let raw = try await sendPrompt(
            system: systemPrompt,
            user: String(trimmed.prefix(8_000)),
            provider: provider,
            modelOverride: modelOverride
        )

        if let start = raw.firstIndex(of: "{"),
           let end = raw.lastIndex(of: "}"),
           start <= end,
           let data = String(raw[start...end]).data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            let title = (obj["title"] as? String) ?? ""
            let tags = (obj["tags"] as? [String]) ?? []
            return TitleAndTagsSuggestion(
                title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                tags: tags.map { $0.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "# ")) }
                    .filter { !$0.isEmpty }
            )
        }
        throw BYOAIError.invalidResponse
    }

    /// Generates a brief 1–3 sentence margin note for the Seal Page Mirror Card.
    /// Anchors directly in what the user wrote, matches the entry's language and weight,
    /// and avoids therapy-speak or cheerleading.
    public static func mirrorMarginalia(
        entry: JournalEntry,
        recentEntries: [JournalEntry] = [],
        provider: AIProviderKind,
        modelOverride: String = ""
    ) async throws -> String {
        let trimmed = entry.body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw BYOAIError.emptyContent }

        let recentContext = recentEntries
            .filter { $0.id != entry.id && $0.wordCount > 20 }
            .sorted { $0.day > $1.day }
            .prefix(4)
            .map { "[\($0.day.isoString)] \($0.displayTitle): \(String($0.bodyPreview.prefix(220)))" }
            .joined(separator: "\n")

        let systemPrompt = """
        You write a brief margin note at the end of a user's private journal entry. Your voice is understated, observant, and grounded, like a sharp, quiet reader who notices what matters without making a speech about it.

        Read <today_entry> (and <recent_entries>, if provided) and write 1 to 3 short sentences (under 50 words total):
        1. Be selective. Pick only 1 or 2 telling details from the entry, never listing or cataloging everything the user mentioned.
        2. Notice what is actually there (a tension, a shift, a recurring detail, or simply the core mood of the day) using the user's own words, phrasing, and everyday tone rather than rewriting them into formal or polished prose.
        3. Match the weight of the entry. If the entry is mundane, brief, or purely factual, keep the note light and proportional (even a single sentence). Never invent depth, drama, or hidden meaning that isn't on the page.
        4. Only reference <recent_entries> if a clear, unmistakable thread connects them to today. Otherwise, ignore them completely.
        5. Close with a quiet, specific observation that lingers. Never end with a question, a call to action, or a neat moral.

        Voice & constraints:
        - Start directly with the observation. Never use meta-openers like "There's a clear shift..." or "A quiet tension runs through...".
        - Address the user naturally ("you") or speak directly to the moment. Never refer to them in the third person ("the writer", "the author").
        - Never use em dashes or en dashes. Use periods or commas instead.
        - Use plain, direct language. Avoid faux-poetic clichés, grand metaphors, and overwritten "literary" flourishes.
        - Strictly avoid therapy-speak ("holding space", "unpack", "boundaries", "validating"), cheerleading ("Great job showing up!"), summary recaps ("Today you..."), or unsolicited advice.
        - Match the exact language and register of <today_entry> (English, Hebrew, or a natural mix). In Hebrew, write in natural, idiomatic modern Hebrew, never stiff or translated-sounding phrasing.

        Output ONLY the plain-text margin note. No headings, labels, bullet points, or quotation marks.
        """

        var todayBlock = "Date: \(entry.day.isoString)"
        if !entry.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            todayBlock += "\nTitle: \(entry.title)"
        }
        if let mood = entry.mood {
            todayBlock += "\nMood: \(mood.score)/5 \(mood.title)"
        }
        todayBlock += "\n\n\(String(trimmed.prefix(10_000)))"

        var userPayload = "<today_entry>\n\(todayBlock)\n</today_entry>"
        if !recentContext.isEmpty {
            userPayload += "\n\n<recent_entries>\n\(recentContext)\n</recent_entries>"
        }

        let response = try await sendPrompt(
            system: systemPrompt,
            user: userPayload,
            provider: provider,
            modelOverride: modelOverride
        )
        return response.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Provider Dispatch

    private static func sendPrompt(
        system: String,
        user: String,
        provider: AIProviderKind,
        modelOverride: String
    ) async throws -> String {
        guard let apiKey = KeychainStore.loadAPIKey(for: provider) else {
            throw BYOAIError.missingAPIKey(provider)
        }
        let model = modelOverride.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? provider.defaultModel
            : modelOverride.trimmingCharacters(in: .whitespacesAndNewlines)

        switch provider {
        case .claude:
            return try await callClaude(apiKey: apiKey, model: model, system: system, user: user)
        case .openAI:
            return try await callOpenAI(apiKey: apiKey, model: model, system: system, user: user)
        case .gemini:
            return try await callGemini(apiKey: apiKey, model: model, system: system, user: user)
        }
    }

    private static func callClaude(apiKey: String, model: String, system: String, user: String) async throws -> String {
        let url = URL(string: "https://api.anthropic.com/v1/messages")!
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 45
        req.setValue("application/json", forHTTPHeaderField: "content-type")
        req.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        req.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")

        let payload: [String: Any] = [
            "model": model,
            "max_tokens": 4096,
            "system": system,
            "messages": [["role": "user", "content": user]]
        ]
        req.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (data, resp) = try await URLSession.shared.data(for: req)
        try validateHTTP(resp, data: data)
        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let content = json["content"] as? [[String: Any]] {
            let textBlocks = content
                .filter { ($0["type"] as? String) == "text" }
                .compactMap { $0["text"] as? String }
            if !textBlocks.isEmpty {
                return textBlocks.joined(separator: "\n")
            }
            if let fallback = content.compactMap({ $0["text"] as? String }).first {
                return fallback
            }
        }
        throw BYOAIError.invalidResponse
    }

    private static func callOpenAI(apiKey: String, model: String, system: String, user: String) async throws -> String {
        let url = URL(string: "https://api.openai.com/v1/chat/completions")!
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 45
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")

        let payload: [String: Any] = [
            "model": model,
            "messages": [
                ["role": "system", "content": system],
                ["role": "user", "content": user]
            ]
        ]
        req.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (data, resp) = try await URLSession.shared.data(for: req)
        try validateHTTP(resp, data: data)
        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let choices = json["choices"] as? [[String: Any]],
           let message = choices.first?["message"] as? [String: Any],
           let text = message["content"] as? String {
            return text
        }
        throw BYOAIError.invalidResponse
    }

    private static func callGemini(apiKey: String, model: String, system: String, user: String) async throws -> String {
        guard let encodedModel = model.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              !encodedModel.isEmpty,
              let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(encodedModel):generateContent") else {
            throw BYOAIError.networkFailure("Invalid Gemini model name: \(model)")
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 45
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")

        let payload: [String: Any] = [
            "systemInstruction": ["parts": [["text": system]]],
            "contents": [["role": "user", "parts": [["text": user]]]]
        ]
        req.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (data, resp) = try await URLSession.shared.data(for: req)
        try validateHTTP(resp, data: data)
        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let candidates = json["candidates"] as? [[String: Any]],
           let content = candidates.first?["content"] as? [String: Any],
           let parts = content["parts"] as? [[String: Any]] {
            let answerParts = parts
                .filter { ($0["thought"] as? Bool) != true }
                .compactMap { $0["text"] as? String }
            if !answerParts.isEmpty {
                return answerParts.joined()
            }
            if let fallback = parts.compactMap({ $0["text"] as? String }).first {
                return fallback
            }
        }
        throw BYOAIError.invalidResponse
    }

    private static func validateHTTP(_ response: URLResponse, data: Data) throws {
        guard let http = response as? HTTPURLResponse else {
            throw BYOAIError.invalidResponse
        }
        guard (200...299).contains(http.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? "HTTP \(http.statusCode)"
            throw BYOAIError.networkFailure("HTTP \(http.statusCode): \(body.prefix(240))")
        }
    }
}
