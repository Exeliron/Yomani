import SwiftUI
import YomaniCore

public struct InsightsDashboardView: View {
    @Bindable var appState: AppState
    let palette: YomaniPalette

    public var body: some View {
        let snap = appState.insightsSnapshot

        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Insights & Milestones")
                            .font(.system(size: 28, weight: .semibold, design: .serif))
                            .foregroundStyle(palette.primaryText)
                        Text("Primary Journal streaks, 750-word momentum, habit patterns, and book-length lifetime milestones.")
                            .font(.system(size: 13.5))
                            .foregroundStyle(palette.secondaryText)
                    }
                    Spacer()
                    Button {
                        appState.isSaturdayReviewPresented = true
                    } label: {
                        Label("Saturday Review", systemImage: "sparkles.rectangle.stack")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(palette.accent)
                }

                // 1. Key Streak & Volume KPI Row
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 4), spacing: 12) {
                    statCard(
                        title: "750-Word Streak",
                        value: "\(snap.streaks.currentGoalStreak)d",
                        subtitle: "Best: \(snap.streaks.longestGoalStreak)d",
                        icon: "flame.fill",
                        tint: palette.accent
                    )
                    statCard(
                        title: "Writing Streak",
                        value: "\(snap.streaks.currentWritingStreak)d",
                        subtitle: "Best: \(snap.streaks.longestWritingStreak)d",
                        icon: "pencil.line",
                        tint: palette.warmGold
                    )
                    statCard(
                        title: "Avg Words / Day",
                        value: "\(snap.streaks.averageWordCount)",
                        subtitle: "\(snap.streaks.totalGoalDays) full 750w days",
                        icon: "text.alignleft",
                        tint: palette.successGreen
                    )
                    statCard(
                        title: "Lifetime Words",
                        value: snap.bookMilestones.totalWords.formatted(),
                        subtitle: String(format: "%.2f novels written", snap.bookMilestones.novelEquivalents),
                        icon: "books.vertical.fill",
                        tint: Color(hex: "#3D6B99")
                    )
                }

                // 2. Book-Length Lifetime Milestones Shelf
                bookMilestonesSection(snap.bookMilestones)

                // 3. 180-Day 750-Word Heatmap
                writingHeatmapSection(snap.heatmapCells)

                // 4. Habit Streaks & Mood x Habit Correlations
                habitsInsightsSection(snap.habitInsights)

                // 5. Top Tags & Top Locations
                HStack(alignment: .top, spacing: 16) {
                    if !snap.topTags.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("MOST USED TAGS")
                                .font(.system(size: 10.5, weight: .semibold))
                                .tracking(0.8)
                                .foregroundStyle(palette.mutedText)
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 6)], alignment: .leading, spacing: 6) {
                                ForEach(snap.topTags, id: \.0) { tag, count in
                                    HStack {
                                        Text("#\(tag)").font(.system(size: 12, weight: .medium))
                                        Spacer()
                                        Text("\(count)").font(.caption).foregroundStyle(palette.mutedText)
                                    }
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 5)
                                    .background(palette.canvasBackground)
                                    .clipShape(RoundedRectangle(cornerRadius: 7))
                                }
                            }
                        }
                        .padding(16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(palette.surfaceBackground)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(palette.border, lineWidth: 1))
                    }

                    if !snap.topLocations.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("TOP PLACES")
                                .font(.system(size: 10.5, weight: .semibold))
                                .tracking(0.8)
                                .foregroundStyle(palette.mutedText)
                            ForEach(snap.topLocations, id: \.0) { loc, count in
                                HStack {
                                    Label(loc, systemImage: "mappin.and.ellipse")
                                        .font(.system(size: 12.5))
                                        .foregroundStyle(palette.primaryText)
                                    Spacer()
                                    Text("\(count) entries")
                                        .font(.caption)
                                        .foregroundStyle(palette.mutedText)
                                }
                            }
                        }
                        .padding(16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(palette.surfaceBackground)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(palette.border, lineWidth: 1))
                    }
                }
            }
            .padding(28)
        }
        .background(palette.canvasBackground)
    }

    private func statCard(title: String, value: String, subtitle: String, icon: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: icon).foregroundStyle(tint)
                Text(title)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(palette.secondaryText)
            }
            Text(value)
                .font(.system(size: 26, weight: .bold, design: .serif))
                .foregroundStyle(palette.primaryText)
            Text(subtitle)
                .font(.system(size: 11))
                .foregroundStyle(palette.mutedText)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.surfaceBackground)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(palette.border, lineWidth: 1))
    }

    private func bookMilestonesSection(_ status: BookMilestoneStatus) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("BOOK-LENGTH LIFETIME MILESTONES")
                    .font(.system(size: 10.5, weight: .semibold))
                    .tracking(0.8)
                    .foregroundStyle(palette.mutedText)
                Spacer()
                if let next = status.nextMilestone {
                    Text("\(status.totalWords.formatted()) / \(next.targetWords.formatted()) words toward \(next.title)")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(palette.warmGold)
                } else {
                    Text("All literary tiers unlocked!")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(palette.successGreen)
                }
            }

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 5), spacing: 10) {
                ForEach(BookMilestone.all) { milestone in
                    let unlocked = status.totalWords >= milestone.targetWords
                    let isNext = status.nextMilestone?.id == milestone.id
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Image(systemName: milestone.iconName)
                                .font(.system(size: 18))
                                .foregroundStyle(unlocked ? palette.warmGold : palette.mutedText)
                            Spacer()
                            if unlocked {
                                Image(systemName: "checkmark.seal.fill")
                                    .foregroundStyle(palette.successGreen)
                            }
                        }
                        Text(milestone.title)
                            .font(.system(size: 13, weight: .semibold, design: .serif))
                            .foregroundStyle(unlocked || isNext ? palette.primaryText : palette.mutedText)
                        Text("\(milestone.targetWords.formatted()) words")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(palette.secondaryText)
                        Text(milestone.tagline)
                            .font(.system(size: 10.5))
                            .foregroundStyle(palette.mutedText)
                            .lineLimit(2)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(unlocked ? palette.warmGold.opacity(0.12) : palette.canvasBackground)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10)
                            .stroke(isNext ? palette.warmGold : palette.border, lineWidth: isNext ? 1.5 : 1)
                    )
                }
            }
        }
        .padding(18)
        .background(palette.surfaceBackground)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(palette.border, lineWidth: 1))
    }

    private func writingHeatmapSection(_ cells: [DailyHeatmapCell]) -> some View {
        let rows = Array(repeating: GridItem(.fixed(12), spacing: 4), count: 7)
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("WRITING CONSISTENCY (LAST 180 DAYS)")
                    .font(.system(size: 10.5, weight: .semibold))
                    .tracking(0.8)
                    .foregroundStyle(palette.mutedText)
                Spacer()
                HStack(spacing: 6) {
                    legendDot(palette.border, label: "0w")
                    legendDot(Color(hex: "#D49B3B").opacity(0.55), label: "250w+")
                    legendDot(Color(hex: "#D16A47").opacity(0.8), label: "500w+")
                    legendDot(palette.successGreen, label: "750w+")
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHGrid(rows: rows, spacing: 4) {
                    ForEach(cells) { cell in
                        RoundedRectangle(cornerRadius: 3)
                            .fill(heatmapColor(for: cell))
                            .frame(width: 12, height: 12)
                            .help("\(cell.day.isoString): \(cell.wordCount) words")
                    }
                }
                .padding(.vertical, 4)
            }
        }
        .padding(18)
        .background(palette.surfaceBackground)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(palette.border, lineWidth: 1))
    }

    private func habitsInsightsSection(_ insights: [HabitInsight]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("HABITS & MOOD CORRELATIONS")
                    .font(.system(size: 10.5, weight: .semibold))
                    .tracking(0.8)
                    .foregroundStyle(palette.mutedText)
                Spacer()
                Button("Manage Habits") {
                    appState.isHabitManagerPresented = true
                }
                .font(.system(size: 12))
                .buttonStyle(.link)
            }

            if insights.isEmpty {
                Text("Create habits to track daily consistency and mood impact.")
                    .font(.system(size: 13))
                    .foregroundStyle(palette.secondaryText)
            } else {
                ForEach(insights) { item in
                    HStack(spacing: 14) {
                        Image(systemName: item.habit.iconName)
                            .font(.system(size: 16))
                            .foregroundStyle(Color(hex: item.habit.colorHex))
                            .frame(width: 28, height: 28)
                            .background(Color(hex: item.habit.colorHex).opacity(0.14))
                            .clipShape(RoundedRectangle(cornerRadius: 7))

                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.habit.title)
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(palette.primaryText)
                            if let delta = item.moodDelta, let done = item.avgMoodWhenDone {
                                let sign = delta >= 0 ? "+" : ""
                                Text(String(format: "Avg mood %.1f when done (%@%.1f vs skipped)", done, sign, delta))
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(delta >= 0.2 ? palette.successGreen : palette.secondaryText)
                            } else {
                                Text("Log a few more moods to reveal mood impact")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(palette.mutedText)
                            }
                        }

                        Spacer()

                        VStack(alignment: .trailing, spacing: 2) {
                            Text("\(Int((item.completionRate30d * 100).rounded()))% (30d)")
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(palette.primaryText)
                            Text("Streak: \(item.currentStreak)d • Best: \(item.longestStreak)d")
                                .font(.system(size: 11))
                                .foregroundStyle(palette.mutedText)
                        }
                    }
                    .padding(10)
                    .background(palette.canvasBackground)
                    .clipShape(RoundedRectangle(cornerRadius: 9))
                }
            }
        }
        .padding(18)
        .background(palette.surfaceBackground)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(palette.border, lineWidth: 1))
    }

    private func heatmapColor(for cell: DailyHeatmapCell) -> Color {
        if cell.wordCount == 0 { return palette.border.opacity(0.6) }
        if cell.goalMet { return palette.successGreen }
        let p = WordCountEngine.progress(wordCount: cell.wordCount, goal: appState.settings.dailyWordGoal)
        switch p.steppingStone {
        case .complete: return palette.successGreen
        case .inFlow: return Color(hex: "#D16A47").opacity(0.85)
        case .warmUp: return Color(hex: "#D49B3B").opacity(0.75)
        case .starting: return Color(hex: "#D49B3B").opacity(0.32)
        }
    }

    private func legendDot(_ color: Color, label: String) -> some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 10, height: 10)
            Text(label).font(.system(size: 10.5)).foregroundStyle(palette.mutedText)
        }
    }
}
