import Foundation
import EventKit
@preconcurrency import Photos
import AppKit
import UniformTypeIdentifiers
import YomaniCore

public enum CalendarEventSource: String, Hashable, Sendable {
    case apple
    case google
}

public struct CalendarContextItem: Identifiable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let timeLabel: String
    public let isAllDay: Bool
    public let startDate: Date
    public let source: CalendarEventSource
    public let calendarName: String
    public let colorHex: String

    public var markdownLine: String {
        isAllDay ? "- \(title) (All day)" : "- \(timeLabel) \(title)"
    }
}

public struct PhotoContextItem: Identifiable, @unchecked Sendable {
    public let id: String
    public let asset: PHAsset
    public let thumbnail: NSImage
    public let creationDate: Date?
}

public struct ExportedPhotoPayload: Sendable {
    public let data: Data
    public let fileExtension: String
}

/// Powers the collapsible "Today's Context" drawer (Apple Calendar + Google Calendar + Apple Photos).
@MainActor
public final class ContextDrawerService {
    private let eventStore = EKEventStore()
    public let googleCalendarService = GoogleCalendarService()

    public init() {}

    // MARK: - Info.plist TCC Crash Safeguards

    public var hasCalendarPrivacyKey: Bool {
        Bundle.main.object(forInfoDictionaryKey: "NSCalendarsFullAccessUsageDescription") != nil ||
        Bundle.main.object(forInfoDictionaryKey: "NSCalendarsUsageDescription") != nil
    }

    public var hasPhotosPrivacyKey: Bool {
        Bundle.main.object(forInfoDictionaryKey: "NSPhotoLibraryUsageDescription") != nil
    }

    // MARK: - Apple Calendar Events (EventKit)

    public func calendarAuthorizationStatus() -> EKAuthorizationStatus {
        guard hasCalendarPrivacyKey else { return .notDetermined }
        return EKEventStore.authorizationStatus(for: .event)
    }

    public func requestCalendarAccess() async -> Bool {
        guard hasCalendarPrivacyKey else { return false }
        let granted: Bool = await withCheckedContinuation { cont in
            eventStore.requestFullAccessToEvents { granted, _ in
                cont.resume(returning: granted)
            }
        }
        if granted {
            eventStore.reset()
        }
        return granted
    }

    public func fetchAppleEvents(for day: LocalDay) -> [CalendarContextItem] {
        guard hasCalendarPrivacyKey, calendarAuthorizationStatus() == .fullAccess else { return [] }

        let cal = Calendar.current
        let startOfDay = cal.startOfDay(for: day.toDate(calendar: cal))
        guard let endOfDay = cal.date(byAdding: .day, value: 1, to: startOfDay) else { return [] }

        let predicate = eventStore.predicateForEvents(withStart: startOfDay, end: endOfDay, calendars: nil)
        let events = eventStore.events(matching: predicate)
            .sorted { ($0.startDate ?? startOfDay) < ($1.startDate ?? startOfDay) }

        let timeFormatter = DateFormatter()
        timeFormatter.dateFormat = "HH:mm"

        return events.map { event in
            let start = event.startDate ?? startOfDay
            let label = event.isAllDay ? "All day" : timeFormatter.string(from: start)
            return CalendarContextItem(
                id: "apple::\(event.eventIdentifier ?? UUID().uuidString)",
                title: event.title ?? "Untitled Event",
                timeLabel: label,
                isAllDay: event.isAllDay,
                startDate: start,
                source: .apple,
                calendarName: event.calendar?.title ?? "Apple Calendar",
                colorHex: "#C66B3D"
            )
        }
    }

    // MARK: - Combined Apple + Google Calendar Fetch

    public func fetchAllCalendarEvents(
        for day: LocalDay,
        googleFeeds: [GoogleCalendarFeed],
        forceRefreshGoogle: Bool = false
    ) async -> [CalendarContextItem] {
        let appleEvents = fetchAppleEvents(for: day)
        let googleRaw = await googleCalendarService.fetchEvents(
            for: day,
            feeds: googleFeeds,
            forceRefresh: forceRefreshGoogle
        )

        let timeFormatter = DateFormatter()
        timeFormatter.dateFormat = "HH:mm"

        let googleItems = googleRaw.map { ev in
            CalendarContextItem(
                id: "google::\(ev.id)",
                title: ev.title,
                timeLabel: ev.isAllDay ? "All day" : timeFormatter.string(from: ev.startDate),
                isAllDay: ev.isAllDay,
                startDate: ev.startDate,
                source: .google,
                calendarName: ev.calendarName,
                colorHex: ev.colorHex
            )
        }

        return (appleEvents + googleItems).sorted { lhs, rhs in
            if lhs.isAllDay != rhs.isAllDay { return lhs.isAllDay }
            return lhs.startDate < rhs.startDate
        }
    }

    // MARK: - Photos Library (PhotoKit)

    public func photosAuthorizationStatus() -> PHAuthorizationStatus {
        guard hasPhotosPrivacyKey else { return .notDetermined }
        return PHPhotoLibrary.authorizationStatus(for: .readWrite)
    }

    public func requestPhotosAccess() async -> Bool {
        guard hasPhotosPrivacyKey else { return false }
        let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        return status == .authorized || status == .limited
    }

    private struct SendableImageBox: @unchecked Sendable {
        let image: NSImage?
    }

    private struct SendableAssetBox: @unchecked Sendable {
        let assets: [PHAsset]
    }

    private struct SendableSingleAsset: @unchecked Sendable {
        let index: Int
        let asset: PHAsset
    }

    private final class ResumeOnceState: @unchecked Sendable {
        private let lock = NSLock()
        private var done = false
        private var fallbackImage: NSImage?

        func storeDegraded(_ img: NSImage?) {
            lock.lock()
            if fallbackImage == nil { fallbackImage = img }
            lock.unlock()
        }

        func claim() -> Bool {
            lock.lock()
            defer { lock.unlock() }
            if done { return false }
            done = true
            return true
        }

        func claimFallback() -> (claimed: Bool, image: NSImage?) {
            lock.lock()
            defer { lock.unlock() }
            if done { return (false, nil) }
            done = true
            return (true, fallbackImage)
        }
    }

    public func fetchPhotos(for day: LocalDay, limit: Int = 16) async -> [PhotoContextItem] {
        guard hasPhotosPrivacyKey else { return [] }
        let status = photosAuthorizationStatus()
        guard status == .authorized || status == .limited else { return [] }

        let cal = Calendar.current
        let startOfDay = cal.startOfDay(for: day.toDate(calendar: cal))
        guard let endOfDay = cal.date(byAdding: .day, value: 1, to: startOfDay) else { return [] }

        // Run PHAsset enumeration off the main actor so large Photos libraries never hitch the UI.
        let assetBox: SendableAssetBox = await Task.detached(priority: .userInitiated) {
            let options = PHFetchOptions()
            options.predicate = NSPredicate(
                format: "mediaType == %d AND creationDate >= %@ AND creationDate < %@",
                PHAssetMediaType.image.rawValue,
                startOfDay as NSDate,
                endOfDay as NSDate
            )
            options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: true)]
            options.fetchLimit = limit

            let fetchResult = PHAsset.fetchAssets(with: options)
            var found: [PHAsset] = []
            fetchResult.enumerateObjects { asset, _, _ in
                found.append(asset)
            }
            return SendableAssetBox(assets: found)
        }.value

        let indexedAssets = assetBox.assets.enumerated().map { SendableSingleAsset(index: $0.offset, asset: $0.element) }

        // Fetch thumbnails concurrently with a per-asset 3.5s timeout that falls back to any degraded thumbnail received.
        let fetchedPairs: [(Int, PhotoContextItem)] = await withTaskGroup(of: (Int, PhotoContextItem)?.self) { group in
            for wrapped in indexedAssets {
                group.addTask {
                    let imageManager = PHImageManager.default()
                    let requestOptions = PHImageRequestOptions()
                    requestOptions.deliveryMode = .opportunistic
                    requestOptions.resizeMode = .fast
                    requestOptions.isSynchronous = false
                    requestOptions.isNetworkAccessAllowed = true

                    let box: SendableImageBox = await withCheckedContinuation { cont in
                        let state = ResumeOnceState()
                        let reqID = imageManager.requestImage(
                            for: wrapped.asset,
                            targetSize: CGSize(width: 240, height: 240),
                            contentMode: .aspectFill,
                            options: requestOptions
                        ) { img, info in
                            let isDegraded = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false
                            if isDegraded, let img {
                                state.storeDegraded(img)
                                return
                            }
                            if img != nil && !isDegraded {
                                if state.claim() {
                                    cont.resume(returning: SendableImageBox(image: img))
                                }
                            } else if img == nil || ((info?[PHImageErrorKey]) != nil) || ((info?[PHImageCancelledKey] as? Bool) == true) {
                                let (claimed, fallback) = state.claimFallback()
                                if claimed {
                                    cont.resume(returning: SendableImageBox(image: img ?? fallback))
                                }
                            }
                        }
                        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 3.5) {
                            let (claimed, fallback) = state.claimFallback()
                            if claimed {
                                imageManager.cancelImageRequest(reqID)
                                cont.resume(returning: SendableImageBox(image: fallback))
                            }
                        }
                    }

                    guard let image = box.image else { return nil }
                    return (
                        wrapped.index,
                        PhotoContextItem(
                            id: wrapped.asset.localIdentifier,
                            asset: wrapped.asset,
                            thumbnail: image,
                            creationDate: wrapped.asset.creationDate
                        )
                    )
                }
            }

            var results: [(Int, PhotoContextItem)] = []
            for await item in group {
                if let item { results.append(item) }
            }
            return results
        }

        return fetchedPairs.sorted { $0.0 < $1.0 }.map(\.1)
    }

    /// Exports full-resolution photo bytes + actual file extension (e.g. `heic`, `jpg`, `png`) with a timeout safeguard.
    public func exportPhotoData(for asset: PHAsset) async -> ExportedPhotoPayload? {
        guard hasPhotosPrivacyKey else { return nil }
        let options = PHImageRequestOptions()
        options.isNetworkAccessAllowed = true
        options.deliveryMode = .highQualityFormat

        return await withCheckedContinuation { cont in
            let state = ResumeOnceState()
            let reqID = PHImageManager.default().requestImageDataAndOrientation(for: asset, options: options) { data, dataUTI, _, _ in
                if state.claim() {
                    guard let data else {
                        cont.resume(returning: nil)
                        return
                    }
                    let ext: String
                    if let uti = dataUTI,
                       let type = UTType(uti),
                       let preferred = type.preferredFilenameExtension,
                       !preferred.isEmpty {
                        ext = preferred.lowercased()
                    } else {
                        ext = "jpg"
                    }
                    cont.resume(returning: ExportedPhotoPayload(data: data, fileExtension: ext))
                }
            }
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 12.0) {
                if state.claim() {
                    PHImageManager.default().cancelImageRequest(reqID)
                    cont.resume(returning: nil)
                }
            }
        }
    }
}
