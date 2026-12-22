import SwiftUI
import YomaniCore

/// The Warm "Today" Landing Strip: greets the user with 1-click Mood check-in and a single
/// context-aware prompt slot (with a 1-click "Lighter" escape hatch)—then folds away as soon as you start writing.
public struct TodayLandingStripView: View {
    @Bindable var appState: AppState
    let entry: JournalEntry
    let palette: YomaniPalette

    private var greeting: String {
        let hour = Calendar.current.component(.hour, from: Date())
        switch hour {
        case 5..<12: return "Good morning."
        case 12..<17: return "Good afternoon."
        case 17..<22: return "Good evening."
        default: return "Quiet night."
        }
    }

    private var promptHeaderLabel: String {
        if appState.isShowingTomorrowOpener {
            return "FROM YESTERDAY • PICK UP WHERE YOU LEFT OFF"
        }
        return "PROMPT • \(appState.activeDailyPrompt.category.rawValue.uppercased())"
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Single calm top row: Greeting + Compact Mood Check-In + Fold button
            HStack(alignment: .center, spacing: 10) {
                Text(greeting)
                    .font(.system(size: 19, weight: .semibold, design: .serif))
                    .foregroundStyle(palette.primaryText)

                Spacer()

                if entry.journalID == appState.primaryJournal.id {
                    HStack(spacing: 4) {
                        ForEach(1...5, id: \.self) { score in
                            let sample = MoodCheckIn(score: score)
                            let selected = entry.mood?.score == score
                            Button {
                                appState.setMood(score: score)
                            } label: {
                                HStack(spacing: 4) {
                                    Text(sample.emoji)
                                        .font(.system(size: 13.5))
                                    if selected {
                                        Text(sample.title)
                                            .font(.system(size: 11, weight: .medium))
                                            .foregroundStyle(palette.accent)
                                    }
                                }
                                .padding(.horizontal, selected ? 8 : 5)
                                .padding(.vertical, 4)
                                .background(selected ? palette.accent.opacity(0.14) : .clear)
                                .clipShape(Capsule())
                                .opacity(entry.mood == nil || selected ? 1.0 : 0.45)
                            }
                            .buttonStyle(.plain)
                            .help("Mood: \(sample.title)")
                        }
                    }
                }

                Button {
                    withAnimation(.easeInOut(duration: 0.22)) {
                        appState.isLandingStripFolded = true
                    }
                } label: {
                    Image(systemName: "chevron.up")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(palette.mutedText)
                        .padding(6)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Fold greeting & prompt")
            }

            // Open Editorial Prompt Block (left accent rule, no heavy box border)
            HStack(alignment: .top, spacing: 12) {
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(palette.warmGold.opacity(0.75))
                    .frame(width: 2.5)

                VStack(alignment: .leading, spacing: 8) {
                    Button {
                        appState.insertPrompt(appState.activeDailyPrompt)
                    } label: {
                        Text("“\(appState.activeDailyPrompt.text)”")
                            .font(.system(size: 14.5, weight: .regular, design: .serif))
                            .foregroundStyle(palette.primaryText)
                            .lineSpacing(3)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .buttonStyle(.plain)

                    HStack(spacing: 12) {
                        Text(promptHeaderLabel)
                            .font(.system(size: 10, weight: .semibold))
                            .tracking(0.8)
                            .foregroundStyle(palette.mutedText)

                        Spacer()

                        Button("Lighter") {
                            appState.lighterDailyPrompt()
                        }
                        .font(.system(size: 11.5, weight: .medium))
                        .buttonStyle(.plain)
                        .foregroundStyle(palette.mutedText)
                        .help("Swap to a low-energy list or sentence stem")

                        Button("Shuffle") {
                            appState.shuffleDailyPrompt()
                        }
                        .font(.system(size: 11.5, weight: .medium))
                        .buttonStyle(.plain)
                        .foregroundStyle(palette.mutedText)

                        Button {
                            appState.insertPrompt(appState.activeDailyPrompt)
                        } label: {
                            HStack(spacing: 3) {
                                Text("Use Prompt")
                                Image(systemName: "arrow.turn.down.right")
                                    .font(.system(size: 9.5, weight: .semibold))
                            }
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(palette.accent)
                        }
                        .buttonStyle(.plain)
                        .help("Insert prompt and start typing (Tab)")
                    }
                }
            }
            .padding(.vertical, 2)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(palette.surfaceBackground.opacity(0.65))
        .clipShape(RoundedRectangle(cornerRadius: 11))
    }
}
