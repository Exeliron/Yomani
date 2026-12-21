import Foundation
import CoreLocation
import AppKit
import YomaniCore

/// Captures current macOS location (CoreLocation + CLGeocoder) and opt-in Now Playing music metadata.
@MainActor
public final class LocationMetadataService: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var continuation: CheckedContinuation<CLLocation?, Never>?

    public override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }

    public func captureCurrentLocation() async -> EntryLocation? {
        let status = manager.authorizationStatus
        if status == .notDetermined {
            manager.requestWhenInUseAuthorization()
        } else if status == .denied || status == .restricted {
            return nil
        }

        let location: CLLocation? = await withCheckedContinuation { cont in
            self.continuation = cont
            self.manager.requestLocation()
            // Safeguard timeout so metadata capture never blocks entry creation.
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(6))
                if let pending = self.continuation {
                    self.continuation = nil
                    pending.resume(returning: nil)
                }
            }
        }

        guard let location else { return nil }
        let geocoder = CLGeocoder()
        let placemarks = try? await geocoder.reverseGeocodeLocation(location)
        let placemark = placemarks?.first

        let city = placemark?.locality ?? placemark?.administrativeArea ?? ""
        let country = placemark?.country ?? ""
        let name: String
        if !city.isEmpty && !country.isEmpty {
            name = "\(city), \(country)"
        } else if !city.isEmpty {
            name = city
        } else {
            name = String(format: "%.3f, %.3f", location.coordinate.latitude, location.coordinate.longitude)
        }

        return EntryLocation(
            name: name,
            place: placemark?.name,
            latitude: location.coordinate.latitude,
            longitude: location.coordinate.longitude
        )
    }

    public nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let latest = locations.last
        Task { @MainActor in
            if let cont = self.continuation {
                self.continuation = nil
                cont.resume(returning: latest)
            }
        }
    }

    public nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in
            if let cont = self.continuation {
                self.continuation = nil
                cont.resume(returning: nil)
            }
        }
    }

    /// Opt-in Apple Music / Spotify Now Playing reader via AppleScript (only called if user enables music capture).
    public func captureCurrentlyPlayingMusic() -> EntryMusic? {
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
    }
}
