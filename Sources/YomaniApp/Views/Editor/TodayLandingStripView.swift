import SwiftUI
import YomaniCore

/// The Warm "Today" Landing Strip: greets the user with weather/location, 1-click Mood check-in,
/// and Prompt of the Day card—then smoothly folds away the moment you begin typing.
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

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(greeting)
                        .font(.system(size: 20, weight: .semibold, design: .serif))
                        .foregroundStyle(palette.primaryText)
                    Text("Take a breath. Pick a mood or pull a prompt—this strip fades as soon as you start writing.")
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
                    Text("How are you landing today?")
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

            // Prompt of the Day Card
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: appState.activeDailyPrompt.category.iconName)
                        .font(.system(size: 11))
                        .foregroundStyle(palette.warmGold)
                    Text("PROMPT OF THE DAY • \(appState.activeDailyPrompt.category.rawValue.uppercased())")
                        .font(.system(size: 10, weight: .semibold))
                        .tracking(0.6)
                        .foregroundStyle(palette.mutedText)
                    Spacer()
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
                        Label("Write on This", systemImage: "arrow.down.doc")
                            .font(.system(size: 11.5, weight: .semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(palette.accent)
                            .foregroundStyle(.white)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }

                Text("“\(appState.activeDailyPrompt.text)”")
                    .font(.system(size: 14, weight: .regular, design: .serif))
                    .foregroundStyle(palette.primaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(12)
            .background(palette.canvasBackground)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(palette.border, lineWidth: 1))
        }
        .padding(16)
        .background(palette.surfaceBackground)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(palette.border, lineWidth: 1))
    }
}
