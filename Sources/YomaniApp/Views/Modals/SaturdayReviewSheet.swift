import SwiftUI
import AppKit
import YomaniCore

/// Guided 3-minute Saturday Review modal assembling Sunday–Saturday highlights + 3 closing reflection questions.
public struct SaturdayReviewSheet: View {
    @Bindable var appState: AppState
    let palette: YomaniPalette

    private static let weekdayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "EEE"
        return f
    }()

    @State private var cachedDigest: SaturdayReviewDigest?
    @State private var biggestWin: String = ""
    @State private var hardestMoment: String = ""
    @State private var nextWeekFocus: String = ""
    @State private var aiSummary: String? = nil
    @State private var isLoadingAI: Bool = false
    @State private var aiError: String? = nil

    public var body: some View {
        let currentDigest = cachedDigest ?? appState.buildSaturdayReviewDigest()
        let reviewDayName = appState.weeklyReviewWeekdayName
        let wordGoal = appState.settings.dailyWordGoal

        VStack(spacing: 0) {
            // Header
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Guided \(reviewDayName) Review")
                        .font(.system(size: 22, weight: .semibold, design: .serif))
                        .foregroundStyle(palette.primaryText)
                    Text("Week of \(currentDigest.weekStart.isoString) – \(currentDigest.weekEnd.isoString)")
                        .font(.system(size: 12.5))
                        .foregroundStyle(palette.secondaryText)
                }
                Spacer()
                Button("Close") {
                    appState.isSaturdayReviewPresented = false
                }
            }
            .padding(20)

            Divider().overlay(palette.border)

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    // Auto-Assembled Week Stats
                    HStack(spacing: 12) {
                        digestPill(title: "Words Written", value: currentDigest.totalWords.formatted(), tint: palette.accent)
                        digestPill(title: "Days Written", value: "\(currentDigest.daysWritten) / 7", tint: palette.warmGold)
                        digestPill(title: "\(wordGoal)w Days Hit", value: "\(currentDigest.goalDaysHit) / 7", tint: palette.successGreen)
                        digestPill(
                            title: "Avg Mood",
                            value: currentDigest.averageMood.map { String(format: "%.1f / 5", $0) } ?? "—",
                            tint: Color(hex: "#3D6B99")
                        )
                    }

                    // 7-Day Mood Curve Strip
                    VStack(alignment: .leading, spacing: 8) {
                        Text("MOOD ACROSS THE WEEK")
                            .font(.system(size: 10.5, weight: .semibold))
                            .tracking(0.8)
                            .foregroundStyle(palette.mutedText)
                        HStack(spacing: 8) {
                            ForEach(currentDigest.moodByDay, id: \.0) { day, score in
                                VStack(spacing: 4) {
                                    Text(score.map { MoodCheckIn(score: $0).emoji } ?? "·")
                                        .font(.system(size: 18))
                                    Text(Self.weekdayFormatter.string(from: day.toDate()))
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(palette.mutedText)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                                .background(palette.surfaceBackground)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                            }
                        }
                    }

                    // Habit Summary
                    if !currentDigest.habitCompletionSummary.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("HABIT MOMENTUM")
                                .font(.system(size: 10.5, weight: .semibold))
                                .tracking(0.8)
                                .foregroundStyle(palette.mutedText)
                            ForEach(currentDigest.habitCompletionSummary, id: \.0.id) { habit, done, scheduled in
                                if scheduled > 0 {
                                    HStack {
                                        Label(habit.title, systemImage: habit.iconName)
                                            .font(.system(size: 12.5))
                                        Spacer()
                                        Text("\(done) / \(scheduled)")
                                            .font(.system(size: 12, weight: .semibold))
                                            .foregroundStyle(done == scheduled ? palette.successGreen : palette.secondaryText)
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(palette.surfaceBackground)
                                    .clipShape(RoundedRectangle(cornerRadius: 7))
                                }
                            }
                        }
                    }

                    // Week's Photos Strip (cached async thumbnails)
                    if !currentDigest.mediaItems.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("PHOTOS FROM THIS WEEK")
                                .font(.system(size: 10.5, weight: .semibold))
                                .tracking(0.8)
                                .foregroundStyle(palette.mutedText)
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(currentDigest.mediaItems) { item in
                                        VaultMediaThumbnailView(url: item.fileURL, maxPixelSize: 200, palette: palette)
                                            .frame(width: 78, height: 78)
                                            .clipped()
                                            .clipShape(RoundedRectangle(cornerRadius: 8))
                                    }
                                }
                            }
                        }
                    }

                    // Starred Highlights
                    if !currentDigest.starredHighlights.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("STARRED HIGHLIGHTS")
                                .font(.system(size: 10.5, weight: .semibold))
                                .tracking(0.8)
                                .foregroundStyle(palette.mutedText)
                            ForEach(currentDigest.starredHighlights) { entry in
                                HStack(spacing: 8) {
                                    Image(systemName: "star.fill").foregroundStyle(palette.warmGold).font(.caption)
                                    Text("\(entry.day.isoString): \(entry.displayTitle)")
                                        .font(.system(size: 12.5))
                                }
                            }
                        }
                    }

                    Divider().overlay(palette.border)

                    // 3 Closing Questions
                    questionField("1. What was my biggest win or brightest moment this week?", text: $biggestWin)
                    questionField("2. What felt hardest or drained my energy?", text: $hardestMoment)
                    questionField("3. What is one clear focus or intention for next week?", text: $nextWeekFocus)

                    // Optional BYO-AI Weekly Theme Summary
                    if appState.primaryJournal.aiAllowed && KeychainStore.hasAPIKey(for: appState.settings.aiProvider) {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Button {
                                    Task { await runWeeklyAISummary(digest: currentDigest) }
                                } label: {
                                    Label(
                                        isLoadingAI ? "Summarizing Week…" : "Summarize My Week's Themes (\(appState.settings.aiProvider.displayName))",
                                        systemImage: "sparkles"
                                    )
                                }
                                .buttonStyle(.bordered)
                                .disabled(isLoadingAI || currentDigest.entries.isEmpty)
                            }
                            if let aiError {
                                Text(aiError).font(.caption).foregroundStyle(.red)
                            }
                            if let aiSummary {
                                Text(aiSummary)
                                    .font(.system(size: 13))
                                    .padding(12)
                                    .background(palette.surfaceBackground)
                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                            }
                        }
                    }
                }
                .padding(22)
            }

            Divider().overlay(palette.border)

            HStack {
                Text("Appends cleanly as a Markdown section into \(currentDigest.weekEnd.isoString).")
                    .font(.caption)
                    .foregroundStyle(palette.mutedText)
                Spacer()
                Button("Add to \(reviewDayName)'s Entry") {
                    appState.commitSaturdayReview(
                        digest: currentDigest,
                        biggestWin: biggestWin,
                        hardestMoment: hardestMoment,
                        nextWeekFocus: nextWeekFocus,
                        aiSummary: aiSummary
                    )
                }
                .buttonStyle(.borderedProminent)
                .tint(palette.accent)
            }
            .padding(16)
        }
        .frame(width: 680, height: 680)
        .background(palette.canvasBackground)
        .onAppear {
            cachedDigest = appState.buildSaturdayReviewDigest()
        }
    }

    private func digestPill(title: String, value: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(palette.mutedText)
            Text(value)
                .font(.system(size: 18, weight: .bold, design: .serif))
                .foregroundStyle(tint)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.surfaceBackground)
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    private func questionField(_ prompt: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(prompt)
                .font(.system(size: 13.5, weight: .semibold, design: .serif))
                .foregroundStyle(palette.primaryText)
            TextEditor(text: text)
                .font(.system(size: 13.5))
                .frame(minHeight: 68)
                .padding(6)
                .background(palette.surfaceBackground)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(palette.border, lineWidth: 1))
        }
    }

    private func runWeeklyAISummary(digest: SaturdayReviewDigest) async {
        isLoadingAI = true
        aiError = nil
        do {
            let provider = appState.settings.aiProvider
            aiSummary = try await BYOAIService.reflectionSummary(
                entries: digest.entries,
                rangeLabel: "Week of \(digest.weekStart.isoString) – \(digest.weekEnd.isoString)",
                provider: provider,
                modelOverride: appState.settings.modelOverride(for: provider)
            )
        } catch {
            aiError = error.localizedDescription
        }
        isLoadingAI = false
    }
}
