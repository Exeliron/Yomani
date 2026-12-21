import SwiftUI
import MapKit
import YomaniCore

public struct JournalMapView: View {
    @Bindable var appState: AppState
    let palette: YomaniPalette

    @State private var selectedEntry: JournalEntry?
    @State private var cameraPosition: MapCameraPosition = .automatic

    private var locatedEntries: [JournalEntry] {
        appState.entries.filter { entry in
            entry.location != nil &&
            (appState.selectedJournalFilterID == nil || entry.journalID == appState.selectedJournalFilterID)
        }
    }

    public var body: some View {
        ZStack(alignment: .bottomLeading) {
            if locatedEntries.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "map")
                        .font(.system(size: 38))
                        .foregroundStyle(palette.mutedText)
                    Text("No geotagged entries yet")
                        .font(.system(size: 16, weight: .semibold, design: .serif))
                        .foregroundStyle(palette.primaryText)
                    Text("When location capture is enabled, each entry appears right where you wrote it.")
                        .font(.system(size: 13))
                        .foregroundStyle(palette.secondaryText)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(palette.canvasBackground)
            } else {
                Map(position: $cameraPosition) {
                    ForEach(locatedEntries) { entry in
                        if let loc = entry.location {
                            Annotation(
                                entry.displayTitle,
                                coordinate: CLLocationCoordinate2D(latitude: loc.latitude, longitude: loc.longitude)
                            ) {
                                Button {
                                    selectedEntry = entry
                                } label: {
                                    VStack(spacing: 2) {
                                        Image(systemName: "book.circle.fill")
                                            .font(.system(size: 24))
                                            .foregroundStyle(palette.accent)
                                            .background(Circle().fill(.white).padding(2))
                                            .shadow(radius: 2)
                                        Text(entry.day.isoString)
                                            .font(.system(size: 9.5, weight: .semibold))
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 1)
                                            .background(.ultraThinMaterial)
                                            .clipShape(Capsule())
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .mapControls {
                    MapCompass()
                    MapZoomStepper()
                }

                if let entry = selectedEntry {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(entry.day.isoString)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(palette.accent)
                            if let loc = entry.location {
                                Text("• \(loc.name)")
                                    .font(.system(size: 11))
                                    .foregroundStyle(palette.secondaryText)
                            }
                            Spacer()
                            Button {
                                selectedEntry = nil
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 10))
                            }
                            .buttonStyle(.plain)
                        }
                        Text(entry.displayTitle)
                            .font(.system(size: 15, weight: .semibold, design: .serif))
                            .foregroundStyle(palette.primaryText)
                        Text(entry.bodyPreview)
                            .font(.system(size: 12.5))
                            .foregroundStyle(palette.secondaryText)
                            .lineLimit(3)
                        HStack {
                            Text("\(entry.wordCount) words")
                                .font(.caption)
                                .foregroundStyle(palette.mutedText)
                            Spacer()
                            Button("Open Entry") {
                                appState.selectEntry(entry)
                                appState.selectedDestination = .timeline
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                            .tint(palette.accent)
                        }
                    }
                    .padding(16)
                    .frame(width: 340)
                    .background(palette.canvasBackground.opacity(0.96))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(palette.border, lineWidth: 1))
                    .shadow(color: .black.opacity(0.18), radius: 14, y: 6)
                    .padding(20)
                }
            }
        }
    }
}
