import Foundation
import CoreLocation
@preconcurrency import MapKit
import AppKit
import YomaniCore

/// Captures current macOS location (rich place/street/city reverse geocoding) and opt-in Now Playing music metadata.
@MainActor
public final class LocationMetadataService: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var continuation: CheckedContinuation<CLLocation?, Never>?
    private var activeRequestID: UUID?
    private var timeoutTask: Task<Void, Never>?
    private var awaitingAuthorization: Bool = false

    public override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }

    public func captureCurrentLocation() async -> EntryLocation? {
        let status = manager.authorizationStatus
        if status == .denied || status == .restricted {
            return nil
        }

        let location: CLLocation? = await withCheckedContinuation { cont in
            timeoutTask?.cancel()
            if let existing = self.continuation {
                self.continuation = nil
                existing.resume(returning: nil)
            }
            let reqID = UUID()
            self.activeRequestID = reqID
            self.continuation = cont

            if status == .notDetermined {
                self.awaitingAuthorization = true
                self.manager.requestWhenInUseAuthorization()
            } else {
                self.awaitingAuthorization = false
                self.manager.requestLocation()
            }

            let waitSeconds = status == .notDetermined ? 20 : 8
            self.timeoutTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(waitSeconds))
                guard !Task.isCancelled, let self, self.activeRequestID == reqID else { return }
                self.awaitingAuthorization = false
                if let pending = self.continuation {
                    self.continuation = nil
                    self.activeRequestID = nil
                    pending.resume(returning: nil)
                }
            }
        }

        guard let location else { return nil }
        return await reverseGeocode(latitude: location.coordinate.latitude, longitude: location.coordinate.longitude)
    }

    /// Resolves rich human-readable neighborhood/street/city labels instead of raw coordinates.
    public func reverseGeocode(latitude: Double, longitude: Double) async -> EntryLocation {
        let clLocation = CLLocation(latitude: latitude, longitude: longitude)
        let geocoder = CLGeocoder()
        if let placemark = (try? await geocoder.reverseGeocodeLocation(clLocation))?.first {
            let area = placemark.subLocality ?? placemark.thoroughfare
            let city = placemark.locality ?? placemark.administrativeArea
            let country = placemark.country

            var parts: [String] = []
            if let area, !area.isEmpty { parts.append(area) }
            if let city, !city.isEmpty, !parts.contains(city) { parts.append(city) }
            if parts.count < 2, let country, !country.isEmpty, !parts.contains(country) {
                parts.append(country)
            }

            let displayName = parts.isEmpty
                ? (placemark.name ?? String(format: "%.3f, %.3f", latitude, longitude))
                : parts.joined(separator: ", ")

            return EntryLocation(
                name: displayName,
                place: placemark.name,
                latitude: latitude,
                longitude: longitude
            )
        }

        return EntryLocation(
            name: String(format: "%.3f, %.3f", latitude, longitude),
            place: nil,
            latitude: latitude,
            longitude: longitude
        )
    }

    /// Searches real places by name via MapKit Local Search so users can attach or fix any entry's location.
    nonisolated public func searchPlaces(query: String) async -> [EntryLocation] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = trimmed
        let search = MKLocalSearch(request: request)
        guard let response = try? await search.start() else { return [] }

        return response.mapItems.prefix(8).map { item in
            let pm = item.placemark
            let coord = pm.coordinate
            let city = pm.locality ?? pm.administrativeArea ?? ""
            let country = pm.country ?? ""
            let placeName = item.name ?? pm.name ?? trimmed

            var labelParts: [String] = [placeName]
            if !city.isEmpty && !placeName.localizedCaseInsensitiveContains(city) {
                labelParts.append(city)
            }
            if !country.isEmpty && !placeName.localizedCaseInsensitiveContains(country) && labelParts.count < 3 {
                labelParts.append(country)
            }

            return EntryLocation(
                name: labelParts.joined(separator: ", "),
                place: placeName,
                latitude: coord.latitude,
                longitude: coord.longitude
            )
        }
    }

    /// Builds a direct Google Maps URL for opening any EntryLocation in Google Maps.
    public static func googleMapsURL(for location: EntryLocation) -> URL? {
        let coordQuery = String(format: "%.6f,%.6f", location.latitude, location.longitude)
        var comps = URLComponents(string: "https://www.google.com/maps/search/")
        comps?.queryItems = [
            URLQueryItem(name: "api", value: "1"),
            URLQueryItem(name: "query", value: coordQuery)
        ]
        return comps?.url
    }

    /// Builds a clean interactive Google Maps embed URL (works inside WKWebView with zero API key).
    public static func googleMapsEmbedURL(for location: EntryLocation, zoom: Int = 15) -> URL? {
        let coordQuery = String(format: "%.6f,%.6f", location.latitude, location.longitude)
        var comps = URLComponents(string: "https://maps.google.com/maps")
        comps?.queryItems = [
            URLQueryItem(name: "q", value: coordQuery),
            URLQueryItem(name: "z", value: "\(zoom)"),
            URLQueryItem(name: "output", value: "embed")
        ]
        return comps?.url
    }

    public nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            guard self.awaitingAuthorization, self.continuation != nil else { return }
            switch status {
            case .authorizedAlways:
                self.awaitingAuthorization = false
                self.manager.requestLocation()
            case .denied, .restricted:
                self.awaitingAuthorization = false
                self.timeoutTask?.cancel()
                self.activeRequestID = nil
                if let cont = self.continuation {
                    self.continuation = nil
                    cont.resume(returning: nil)
                }
            default:
                break
            }
        }
    }

    public nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let latest = locations.last
        Task { @MainActor in
            self.awaitingAuthorization = false
            self.timeoutTask?.cancel()
            self.activeRequestID = nil
            if let cont = self.continuation {
                self.continuation = nil
                cont.resume(returning: latest)
            }
        }
    }

    public nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in
            if self.awaitingAuthorization { return }
            self.timeoutTask?.cancel()
            self.activeRequestID = nil
            if let cont = self.continuation {
                self.continuation = nil
                cont.resume(returning: nil)
            }
        }
    }

    /// Opt-in Apple Music / Spotify Now Playing reader via AppleScript (runs off MainActor so Apple Events never freeze the UI).
    public nonisolated func captureCurrentlyPlayingMusic() async -> EntryMusic? {
        await Task.detached(priority: .userInitiated) {
            let scripts: [(app: String, script: String)] = [
                (
                    "Music",
                    """
                    if application "Music" is running then
                        tell application "Music"
                            if player state is playing then
                                return (name of current track) & "|||" & (artist of current track)
                            end if
                        end tell
                    end if
                    """
                ),
                (
                    "Spotify",
                    """
                    if application "Spotify" is running then
                        tell application "Spotify"
                            if player state is playing then
                                return (name of current track) & "|||" & (artist of current track)
                            end if
                        end tell
                    end if
                    """
                )
            ]

            for item in scripts {
                var errorDict: NSDictionary?
                if let appleScript = NSAppleScript(source: item.script) {
                    let result = appleScript.executeAndReturnError(&errorDict)
                    if errorDict == nil, let raw = result.stringValue, raw.contains("|||") {
                        let parts = raw.components(separatedBy: "|||")
                        if parts.count == 2 {
                            let title = parts[0].trimmingCharacters(in: .whitespacesAndNewlines)
                            let artist = parts[1].trimmingCharacters(in: .whitespacesAndNewlines)
                            if !title.isEmpty {
                                return EntryMusic(title: title, artist: artist)
                            }
                        }
                    }
                }
            }
            return nil
        }.value
    }
}
