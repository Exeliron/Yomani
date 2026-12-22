import SwiftUI
import MapKit
import WebKit
import AppKit
import YomaniCore

/// Interactive embedded Google Maps view backed by WKWebView (zero API key needed).
public struct GoogleMapsWebView: NSViewRepresentable {
    let location: EntryLocation
    let zoom: Int

    public init(location: EntryLocation, zoom: Int = 15) {
        self.location = location
        self.zoom = zoom
    }

    public func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.setValue(false, forKey: "drawsBackground")
        loadLocation(in: webView)
        return webView
    }

    public func updateNSView(_ webView: WKWebView, context: Context) {
        let targetKey = "\(String(format: "%.5f", location.latitude)),\(String(format: "%.5f", location.longitude)),\(zoom)"
        if context.coordinator.lastLoadedKey != targetKey {
            context.coordinator.lastLoadedKey = targetKey
            loadLocation(in: webView)
        }
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    private func loadLocation(in webView: WKWebView) {
        guard let embedURL = LocationMetadataService.googleMapsEmbedURL(for: location, zoom: zoom) else { return }
        let html = """
        <!DOCTYPE html>
        <html>
        <head>
          <meta name="viewport" content="width=device-width, initial-scale=1.0">
          <style>
            html, body { margin: 0; padding: 0; width: 100%; height: 100%; overflow: hidden; background: #1e1e1e; }
            iframe { border: 0; width: 100%; height: 100%; display: block; }
          </style>
        </head>
        <body>
          <iframe src="\(embedURL.absoluteString)" loading="lazy" referrerpolicy="no-referrer-when-downgrade" allowfullscreen></iframe>
        </body>
        </html>
        """
        webView.loadHTMLString(html, baseURL: URL(string: "https://maps.google.com"))
    }

    public final class Coordinator {
        var lastLoadedKey: String = ""
    }
}

public enum MapDisplayProvider: String, CaseIterable, Sendable {
    case googleMaps = "Google Maps"
    case appleMap = "All Pins Map"
}

public struct JournalMapView: View {
    @Bindable var appState: AppState
    let palette: YomaniPalette

    @State private var mapProvider: MapDisplayProvider = .googleMaps
    @State private var selectedEntryID: String?
    @State private var searchPlaceText: String = ""
    @State private var cameraPosition: MapCameraPosition = .automatic

    private var locatedEntries: [JournalEntry] {
        appState.entries.filter { entry in
            entry.location != nil &&
            (appState.selectedJournalFilterID == nil || entry.journalID == appState.selectedJournalFilterID)
        }.sorted { $0.day > $1.day }
    }

    private var filteredLocatedEntries: [JournalEntry] {
        let q = searchPlaceText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return locatedEntries }
        return locatedEntries.filter { entry in
            (entry.location?.name.lowercased().contains(q) == true) ||
            (entry.location?.place?.lowercased().contains(q) == true) ||
            entry.displayTitle.lowercased().contains(q) ||
            entry.day.isoString.contains(q)
        }
    }

    private var activeEntry: JournalEntry? {
        if let id = selectedEntryID, let found = locatedEntries.first(where: { $0.id == id }) {
            return found
        }
        return filteredLocatedEntries.first ?? locatedEntries.first
    }

    public var body: some View {
        if locatedEntries.isEmpty {
            VStack(spacing: 12) {
                Image(systemName: "map")
                    .font(.system(size: 38))
                    .foregroundStyle(palette.mutedText)
                Text("No geotagged entries yet")
                    .font(.system(size: 16, weight: .semibold, design: .serif))
                    .foregroundStyle(palette.primaryText)
                Text("Enable location capture or add a place in the right inspector drawer—your places will appear right on Google Maps here.")
                    .font(.system(size: 13))
                    .foregroundStyle(palette.secondaryText)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 420)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(palette.canvasBackground)
        } else {
            HStack(spacing: 0) {
                // Left Places List
                placesListPane
                    .frame(width: 280)

                Divider().overlay(palette.border)

                // Right Interactive Map Canvas (Google Maps default + All Pins Apple Map toggle)
                VStack(spacing: 0) {
                    mapToolbar
                    Divider().overlay(palette.border)

                    ZStack(alignment: .bottomLeading) {
                        if mapProvider == .googleMaps, let entry = activeEntry, let loc = entry.location {
                            GoogleMapsWebView(location: loc, zoom: 15)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        } else {
                            appleAllPinsMap
                        }

                        if let entry = activeEntry {
                            entryOverlayCard(entry)
                        }
                    }
                }
            }
            .background(palette.canvasBackground)
            .onAppear {
                applyFocusedPlaceIfNeeded()
            }
            .onChange(of: appState.focusedMapLocationEntryID) { _, _ in
                applyFocusedPlaceIfNeeded()
            }
        }
    }

    private var placesListPane: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Places (\(filteredLocatedEntries.count))")
                    .font(.system(size: 18, weight: .semibold, design: .serif))
                    .foregroundStyle(palette.primaryText)
                TextField("Filter by place, city, or entry…", text: $searchPlaceText)
                    .textFieldStyle(.roundedBorder)
            }
            .padding(12)

            Divider().overlay(palette.border)

            ScrollView {
                LazyVStack(spacing: 6) {
                    ForEach(filteredLocatedEntries) { entry in
                        let isSelected = activeEntry?.id == entry.id
                        Button {
                            selectOnMap(entry)
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 6) {
                                    Image(systemName: "mappin.circle.fill")
                                        .foregroundStyle(isSelected ? palette.accent : palette.mutedText)
                                    Text(entry.location?.name ?? "Unknown Place")
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(palette.primaryText)
                                        .lineLimit(1)
                                    Spacer()
                                }
                                Text(entry.displayTitle)
                                    .font(.system(size: 12))
                                    .foregroundStyle(palette.secondaryText)
                                    .lineLimit(1)
                                HStack {
                                    Text(entry.day.isoString)
                                    if let weather = entry.weather {
                                        Text("• \(weather.condition)")
                                    }
                                    Spacer()
                                    Text("\(entry.wordCount)w")
                                }
                                .font(.system(size: 10.5))
                                .foregroundStyle(palette.mutedText)
                            }
                            .padding(10)
                            .background(isSelected ? palette.surfaceBackground : .clear)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8)
                                    .stroke(isSelected ? palette.accent.opacity(0.45) : .clear, lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(8)
            }
        }
        .background(palette.sidebarBackground)
    }

    private var mapToolbar: some View {
        HStack(spacing: 12) {
            Picker("Map Style", selection: $mapProvider) {
                ForEach(MapDisplayProvider.allCases, id: \.self) { mode in
                    Text(mode.rawValue).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .frame(width: 240)

            if let loc = activeEntry?.location {
                Label(loc.name, systemImage: "mappin.and.ellipse")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(palette.secondaryText)
                    .lineLimit(1)
            }

            Spacer()

            if let loc = activeEntry?.location,
               let url = LocationMetadataService.googleMapsURL(for: loc) {
                Button {
                    NSWorkspace.shared.open(url)
                } label: {
                    Label("Open in Google Maps", systemImage: "arrow.up.right.square")
                        .font(.system(size: 12, weight: .medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(palette.canvasBackground)
    }

    private var appleAllPinsMap: some View {
        Map(position: $cameraPosition) {
            ForEach(filteredLocatedEntries) { entry in
                if let loc = entry.location {
                    Annotation(
                        loc.name,
                        coordinate: CLLocationCoordinate2D(latitude: loc.latitude, longitude: loc.longitude)
                    ) {
                        Button {
                            selectOnMap(entry)
                        } label: {
                            VStack(spacing: 2) {
                                Image(systemName: "mappin.circle.fill")
                                    .font(.system(size: activeEntry?.id == entry.id ? 28 : 22))
                                    .foregroundStyle(activeEntry?.id == entry.id ? palette.accent : Color(hex: "#3D6B99"))
                                    .background(Circle().fill(.white).padding(3))
                                    .shadow(radius: 2)
                                Text(loc.place ?? loc.name)
                                    .font(.system(size: 10, weight: .semibold))
                                    .lineLimit(1)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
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
    }

    private func entryOverlayCard(_ entry: JournalEntry) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text(entry.day.isoString)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(palette.accent)
                if let loc = entry.location {
                    Text("• \(loc.name)")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(palette.secondaryText)
                        .lineLimit(1)
                }
                Spacer()
            }
            Text(entry.displayTitle)
                .font(.system(size: 15, weight: .semibold, design: .serif))
                .foregroundStyle(palette.primaryText)
                .lineLimit(1)
            Text(entry.bodyPreview)
                .font(.system(size: 12))
                .foregroundStyle(palette.secondaryText)
                .lineLimit(2)

            HStack(spacing: 8) {
                Text("\(entry.wordCount) words")
                    .font(.caption)
                    .foregroundStyle(palette.mutedText)
                Spacer()
                if let loc = entry.location, let url = LocationMetadataService.googleMapsURL(for: loc) {
                    Button {
                        NSWorkspace.shared.open(url)
                    } label: {
                        Label("Google Maps", systemImage: "map")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                Button("Open Entry") {
                    appState.selectEntry(entry)
                    appState.selectedDestination = .timeline
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .tint(palette.accent)
            }
        }
        .padding(14)
        .frame(width: 360)
        .background(palette.canvasBackground.opacity(0.96))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(palette.border, lineWidth: 1))
        .shadow(color: .black.opacity(0.18), radius: 14, y: 6)
        .padding(16)
    }

    private func selectOnMap(_ entry: JournalEntry) {
        selectedEntryID = entry.id
        if let loc = entry.location {
            cameraPosition = .region(MKCoordinateRegion(
                center: CLLocationCoordinate2D(latitude: loc.latitude, longitude: loc.longitude),
                span: MKCoordinateSpan(latitudeDelta: 0.04, longitudeDelta: 0.04)
            ))
        }
    }

    private func applyFocusedPlaceIfNeeded() {
        if let targetID = appState.focusedMapLocationEntryID,
           let entry = locatedEntries.first(where: { $0.id == targetID }) {
            selectOnMap(entry)
            mapProvider = .googleMaps
            appState.focusedMapLocationEntryID = nil
        } else if selectedEntryID == nil, let first = locatedEntries.first {
            selectOnMap(first)
        }
    }
}
