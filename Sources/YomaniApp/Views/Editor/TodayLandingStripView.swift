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
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(greeting)
                        .font(.system(size: 19, weight: .semibold, design: .serif))
                        .foregroundStyle(palette.primaryText)
                    Text("Start typing below, or press Tab to jump straight into this prompt.")
                        .font(.system(size: 12))
                        .foregroundStyle(palette.secondaryText)
                }
                Spacer()
                Button {
                    withAnimation(.easeInOut(duration: 0.22)) {
                        appState.isLandingStripFolded = true
                    }
                } label: {
                    Image(systemName: "chevron.up")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(palette.mutedText)
                        .padding(6)
                }
                .buttonStyle(.plain)
                .help("Fold landing strip")
            }

            // Quick 1-click Mood Check-In (Primary Journal)
            if entry.journalID == appState.primaryJournal.id {
                HStack(spacing: 8) {
                    Text("How are you landing?")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(palette.secondaryText)
                    Spacer()
                    ForEach(1...5, id: \.self) { score in
                        let sample = MoodCheckIn(score: score)
                        let selected = entry.mood?.score == score
                        Button {
                            appState.setMood(score: score)
                        } label: {
                            HStack(spacing: 4) {
                                Text(sample.emoji)
                                Text(sample.title)
                                    .font(.system(size: 11.5, weight: selected ? .semibold : .regular))
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(selected ? palette.accent.opacity(0.16) : palette.canvasBackground)
                            .foregroundStyle(selected ? palette.accent : palette.primaryText)
                            .clipShape(Capsule())
                            .overlay(Capsule().stroke(selected ? palette.accent : palette.border, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            // Single Prompt Slot (context-aware or yesterday's opener)
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    HStack(spacing: 5) {
                        Image(systemName: appState.isShowingTomorrowOpener ? "arrow.turn.down.right" : appState.activeDailyPrompt.category.iconName)
                            .font(.system(size: 11))
                            .foregroundStyle(palette.warmGold)
                        Text(promptHeaderLabel)
                            .font(.system(size: 10, weight: .semibold))
                            .tracking(0.6)
                            .foregroundStyle(palette.mutedText)
                    }

                    Spacer()

                    Button {
                        appState.lighterDailyPrompt()
                    } label: {
                        Label("Lighter", systemImage: "feather")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(palette.secondaryText)
                    .help("Swap to a low-energy list or sentence stem")

                    Button {
                        appState.shuffleDailyPrompt()
                    } label: {
                        Label("Shuffle", systemImage: "shuffle")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(palette.secondaryText)

                    Button {
                        appState.insertPrompt(appState.activeDailyPrompt)
                    } label: {
                        Label("Write", systemImage: "arrow.down.doc")
                            .font(.system(size: 11.5, weight: .semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(palette.accent)
                            .foregroundStyle(.white)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .help("Insert prompt and start typing (Tab)")
                }

                Button {
                    appState.insertPrompt(appState.activeDailyPrompt)
                } label: {
                    Text("“\(appState.activeDailyPrompt.text)”")
                        .font(.system(size: 14, weight: .regular, design: .serif))
                        .foregroundStyle(palette.primaryText)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .buttonStyle(.plain)
            }
            .padding(12)
            .background(palette.canvasBackground)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(palette.border, lineWidth: 1))
        }
        .padding(14)
        .background(palette.surfaceBackground)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(palette.border, lineWidth: 1))
    }
}
