import SwiftUI
import YomaniCore

public struct OnThisDayView: View {
    @Bindable var appState: AppState
    let palette: YomaniPalette

    private var dateBanner: String {
        let f = DateFormatter()
        f.dateFormat = "MMMM d"
        return f.string(from: appState.logicalToday.toDate())
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("On This Day")
                        .font(.system(size: 28, weight: .semibold, design: .serif))
                        .foregroundStyle(palette.primaryText)
                    Text("Entries written on \(dateBanner) across past years.")
                        .font(.system(size: 14))
                        .foregroundStyle(palette.secondaryText)
                }

                if appState.onThisDayEntries.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "clock.arrow.circlepath")
                            .font(.system(size: 36))
                            .foregroundStyle(palette.warmGold)
                        Text("No memories from \(dateBanner) in previous years yet.")
                            .font(.system(size: 15, weight: .medium, design: .serif))
                            .foregroundStyle(palette.primaryText)
                        Text("Keep writing today—next year on \(dateBanner), your words will resurface right here.")
                            .font(.system(size: 13))
                            .foregroundStyle(palette.secondaryText)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(40)
                    .background(palette.surfaceBackground)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(palette.border, lineWidth: 1))
                } else {
                    ForEach(appState.onThisDayEntries) { entry in
                        let yearsAgo = appState.logicalToday.year - entry.day.year
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text("\(yearsAgo) \(yearsAgo == 1 ? "YEAR" : "YEARS") AGO • \(entry.day.year)")
                                    .font(.system(size: 11, weight: .bold))
                                    .tracking(0.8)
                                    .foregroundStyle(palette.warmGold)
                                Spacer()
                                if let mood = entry.mood {
                                    Text("\(mood.emoji) \(mood.title)")
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(palette.secondaryText)
                                }
                                Button("Open Entry") {
                                    appState.selectEntry(entry)
                                    appState.selectedDestination = .timeline
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }

                            Text(entry.displayTitle)
                                .font(.system(size: 19, weight: .semibold, design: .serif))
                                .foregroundStyle(palette.primaryText)

                            Text(entry.body)
                                .font(.system(size: 14, design: .serif))
                                .foregroundStyle(palette.secondaryText)
                                .lineLimit(8)

                            HStack(spacing: 10) {
                                Text("\(entry.wordCount) words")
                                if let loc = entry.location {
                                    Label(loc.name, systemImage: "mappin.and.ellipse")
                                }
                                if let weather = entry.weather {
                                    Label(weather.condition, systemImage: weather.symbol)
                                }
                            }
                            .font(.system(size: 11.5))
                            .foregroundStyle(palette.mutedText)
                        }
                        .padding(20)
                        .background(palette.surfaceBackground)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(palette.border, lineWidth: 1))
                    }
                }
            }
            .padding(32)
            .frame(maxWidth: 780, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(palette.canvasBackground)
        .onAppear {
            if !appState.onThisDayEntries.isEmpty {
                appState.recordOnThisDayVisit()
            }
        }
    }
}
