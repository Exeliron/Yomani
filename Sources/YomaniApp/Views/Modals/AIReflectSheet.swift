import SwiftUI
import YomaniCore

/// Strictly opt-in BYO-Key AI Reflection Sheet with transparent scope indicator and per-journal privacy guard.
public struct AIReflectSheet: View {
    @Bindable var appState: AppState
    let palette: YomaniPalette

    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var deeperPrompts: [String] = []
    @State private var summaryMarkdown: String?
    @State private var summaryGeneratedDays: Int = 7
    @State private var suggestedTitleAndTags: TitleAndTagsSuggestion?
    @State private var summaryDays: Int = 7

    private var hasKey: Bool {
        KeychainStore.hasAPIKey(for: appState.settings.aiProvider)
    }

    private var isJournalAllowed: Bool {
        appState.selectedEntryJournal?.aiAllowed ?? false
    }

    public var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Opt-In AI Reflection")
                        .font(.system(size: 20, weight: .semibold, design: .serif))
                        .foregroundStyle(palette.primaryText)
                    Text("Provider: \(appState.settings.aiProvider.displayName) • Nothing is ever sent automatically.")
                        .font(.caption)
                        .foregroundStyle(palette.secondaryText)
                }
                Spacer()
                Button("Close") {
                    appState.isAIReflectPresented = false
                }
            }
            .padding(18)

            Divider().overlay(palette.border)

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if !hasKey {
                        VStack(alignment: .leading, spacing: 8) {
                            Label("No API Key Configured", systemImage: "key.fill")
                                .font(.headline)
                            Text("Yomani never uses cloud AI unless you provide your own Anthropic Claude, OpenAI, or Google Gemini API key in Settings → Opt-In AI (stored locally in your user-only 0600 credentials file).")
                                .font(.system(size: 13))
                                .foregroundStyle(palette.secondaryText)
                        }
                        .padding(14)
                        .background(palette.surfaceBackground)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                    } else if !isJournalAllowed, let journal = appState.selectedEntryJournal {
                        VStack(alignment: .leading, spacing: 8) {
                            Label("AI is disabled for “\(journal.name)”", systemImage: "hand.raised.fill")
                                .font(.headline)
                            Text("Per-journal privacy is on by default. Enable opt-in AI for this journal below if you want to send explicitly chosen text to \(appState.settings.aiProvider.displayName).")
                                .font(.system(size: 13))
                                .foregroundStyle(palette.secondaryText)
                            Button("Allow Opt-In AI for “\(journal.name)”") {
                                appState.toggleJournalAIAllowed(journal.id)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(palette.accent)
                        }
                        .padding(14)
                        .background(palette.surfaceBackground)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                    } else if let entry = appState.selectedEntry {
                        // Transparent Privacy Scope Banner
                        HStack(spacing: 8) {
                            Image(systemName: "lock.shield")
                                .foregroundStyle(palette.successGreen)
                            Text("Nothing leaves your Mac until you click an action: Go Deeper & Title/Tags send this entry (\(entry.wordCount) words); Summarize sends this journal's last \(summaryDays) days to \(appState.settings.aiProvider.displayName).")
                                .font(.system(size: 12))
                                .foregroundStyle(palette.secondaryText)
                        }
                        .padding(10)
                        .background(palette.surfaceBackground)
                        .clipShape(RoundedRectangle(cornerRadius: 8))

                        // Action Buttons
                        HStack(spacing: 10) {
                            Button {
                                Task { await runGoDeeper(entry: entry) }
                            } label: {
                                Label("Go Deeper (3 Prompts)", systemImage: "sparkles")
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(palette.accent)
                            .disabled(isLoading)

                            Button {
                                Task { await runTitleAndTags(entry: entry) }
                            } label: {
                                Label("Suggest Title & Tags", systemImage: "tag")
                            }
                            .buttonStyle(.bordered)
                            .disabled(isLoading)

                            Spacer()

                            Picker("", selection: $summaryDays) {
                                Text("Last 7 Days").tag(7)
                                Text("Last 30 Days").tag(30)
                            }
                            .frame(width: 115)

                            Button {
                                Task { await runRangeSummary() }
                            } label: {
                                Label("Summarize", systemImage: "doc.text.magnifyingglass")
                            }
                            .buttonStyle(.bordered)
                            .disabled(isLoading)
                        }

                        if isLoading {
                            HStack(spacing: 10) {
                                ProgressView().scaleEffect(0.75)
                                Text("Thinking with \(appState.settings.aiProvider.displayName)…")
                                    .font(.caption)
                                    .foregroundStyle(palette.secondaryText)
                            }
                        }

                        if let errorMessage {
                            Text(errorMessage)
                                .font(.system(size: 12.5))
                                .foregroundStyle(.red)
                        }

                        // Results: Go Deeper Prompts
                        if !deeperPrompts.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("FOLLOW-UP QUESTIONS TO GO DEEPER")
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .tracking(0.7)
                                    .foregroundStyle(palette.mutedText)
                                ForEach(Array(deeperPrompts.enumerated()), id: \.offset) { _, q in
                                    HStack {
                                        Text(q)
                                            .font(.system(size: 13.5, design: .serif))
                                            .foregroundStyle(palette.primaryText)
                                        Spacer()
                                        Button("Insert") {
                                            appState.appendTextToSelectedEntry("> \(q)\n\n")
                                            appState.isAIReflectPresented = false
                                        }
                                        .buttonStyle(.bordered)
                                        .controlSize(.small)
                                    }
                                    .padding(10)
                                    .background(palette.surfaceBackground)
                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                                }
                            }
                        }

                        // Results: Title & Tags
                        if let suggestion = suggestedTitleAndTags {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("SUGGESTED TITLE & TAGS")
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .tracking(0.7)
                                    .foregroundStyle(palette.mutedText)
                                HStack {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(suggestion.title)
                                            .font(.system(size: 15, weight: .semibold, design: .serif))
                                        Text(suggestion.tags.map { "#\($0)" }.joined(separator: "  "))
                                            .font(.caption)
                                            .foregroundStyle(palette.accent)
                                    }
                                    Spacer()
                                    Button("Apply All") {
                                        appState.applySuggestedTitleAndTags(title: suggestion.title, tags: suggestion.tags)
                                        appState.isAIReflectPresented = false
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .controlSize(.small)
                                }
                                .padding(12)
                                .background(palette.surfaceBackground)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                            }
                        }

                        // Results: Reflection Summary
                        if let summaryMarkdown {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text("LAST \(summaryGeneratedDays)-DAY REFLECTION SUMMARY")
                                        .font(.system(size: 10.5, weight: .semibold))
                                        .tracking(0.7)
                                        .foregroundStyle(palette.mutedText)
                                    Spacer()
                                    Button("Append to Entry") {
                                        appState.appendTextToSelectedEntry("## Reflection Summary (Last \(summaryGeneratedDays) Days)\n\n\(summaryMarkdown)")
                                        appState.isAIReflectPresented = false
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                }
                                Text(summaryMarkdown)
                                    .font(.system(size: 13))
                                    .textSelection(.enabled)
                                    .padding(12)
                                    .background(palette.surfaceBackground)
                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                            }
                        }
                    }
                }
                .padding(18)
            }
        }
        .frame(width: 600, height: 500)
        .background(palette.canvasBackground)
    }

    private func runGoDeeper(entry: JournalEntry) async {
        isLoading = true
        errorMessage = nil
        do {
            let provider = appState.settings.aiProvider
            deeperPrompts = try await BYOAIService.goDeeperPrompts(
                entryBody: entry.body,
                provider: provider,
                modelOverride: appState.settings.modelOverride(for: provider)
            )
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    private func runTitleAndTags(entry: JournalEntry) async {
        isLoading = true
        errorMessage = nil
        do {
            let provider = appState.settings.aiProvider
            suggestedTitleAndTags = try await BYOAIService.suggestTitleAndTags(
                entryBody: entry.body,
                existingTags: appState.allTagCounts.map(\.0),
                provider: provider,
                modelOverride: appState.settings.modelOverride(for: provider)
            )
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    private func runRangeSummary() async {
        isLoading = true
        errorMessage = nil
        let requestedDays = summaryDays
        let today = appState.logicalToday
        let cutoff = today.adding(days: -(requestedDays - 1))
        let journalID = appState.selectedEntry?.journalID ?? appState.primaryJournal.id
        let rangeEntries = appState.entries.filter { $0.journalID == journalID && $0.day >= cutoff && $0.day <= today }
        do {
            let provider = appState.settings.aiProvider
            summaryMarkdown = try await BYOAIService.reflectionSummary(
                entries: rangeEntries,
                rangeLabel: "Last \(requestedDays) Days",
                provider: provider,
                modelOverride: appState.settings.modelOverride(for: provider)
            )
            summaryGeneratedDays = requestedDays
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}
