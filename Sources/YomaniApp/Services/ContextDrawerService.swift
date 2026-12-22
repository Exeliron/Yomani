import Foundation
import EventKit
import Photos
import AppKit
import YomaniCore

public struct CalendarContextItem: Identifiable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let timeLabel: String
    public let isAllDay: Bool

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

/// Powers the collapsible "Today's Context" drawer (macOS Calendar events + Apple Photos from the selected date).
@MainActor
public final class ContextDrawerService {
    private let eventStore = EKEventStore()

    public init() {}

    // MARK: - Calendar Events (EventKit)

    public func calendarAuthorizationStatus() -> EKAuthorizationStatus {
        EKEventStore.authorizationStatus(for: .event)
    }

    public func requestCalendarAccess() async -> Bool {
        let store = EKEventStore()
        return (try? await store.requestFullAccessToEvents()) ?? false
    }

    public func fetchEvents(for day: LocalDay) -> [CalendarContextItem] {
        let status = calendarAuthorizationStatus()
        guard status == .fullAccess else { return [] }

        let cal = Calendar.current
        let startOfDay = cal.startOfDay(for: day.toDate(calendar: cal))
        guard let endOfDay = cal.date(byAdding: .day, value: 1, to: startOfDay) else { return [] }

        let predicate = eventStore.predicateForEvents(withStart: startOfDay, end: endOfDay, calendars: nil)
        let events = eventStore.events(matching: predicate)
            .sorted { ($0.startDate ?? startOfDay) < ($1.startDate ?? startOfDay) }

        let timeFormatter = DateFormatter()
        timeFormatter.dateFormat = "HH:mm"

        return events.map { event in
            let label = event.isAllDay ? "All day" : timeFormatter.string(from: event.startDate)
            return CalendarContextItem(
                id: event.eventIdentifier ?? UUID().uuidString,
                title: event.title ?? "Untitled Event",
                timeLabel: label,
                isAllDay: event.isAllDay
            )
        }
    }

    // MARK: - Photos Library (PhotoKit)

    public func photosAuthorizationStatus() -> PHAuthorizationStatus {
        PHPhotoLibrary.authorizationStatus(for: .readWrite)
    }

    public func requestPhotosAccess() async -> Bool {
        let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        return status == .authorized || status == .limited
    }

    private struct SendableImageBox: @unchecked Sendable {
        let image: NSImage?
    }

    public func fetchPhotos(for day: LocalDay, limit: Int = 16) async -> [PhotoContextItem] {
        let status = photosAuthorizationStatus()
        guard status == .authorized || status == .limited else { return [] }

        let cal = Calendar.current
        let startOfDay = cal.startOfDay(for: day.toDate(calendar: cal))
        guard let endOfDay = cal.date(byAdding: .day, value: 1, to: startOfDay) else { return [] }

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
        var assets: [PHAsset] = []
        fetchResult.enumerateObjects { asset, _, _ in
            assets.append(asset)
        }

        let imageManager = PHImageManager.default()
        let requestOptions = PHImageRequestOptions()
        requestOptions.deliveryMode = .highQualityFormat
        requestOptions.resizeMode = .fast
        requestOptions.isSynchronous = false
        requestOptions.isNetworkAccessAllowed = true

        var items: [PhotoContextItem] = []
        for asset in assets {
            let box: SendableImageBox = await withCheckedContinuation { cont in
                var resumed = false
                imageManager.requestImage(
                    for: asset,
                    targetSize: CGSize(width: 240, height: 240),
                    contentMode: .aspectFill,
                    options: requestOptions
                ) { img, _ in
                    if !resumed {
                        resumed = true
                        cont.resume(returning: SendableImageBox(image: img))
                    }
                }
            }
            if let image = box.image {
                items.append(PhotoContextItem(
                    id: asset.localIdentifier,
                    asset: asset,
                    thumbnail: image,
                    creationDate: asset.creationDate
                ))
            }
        }
        return items
    }

    /// Exports a full-resolution JPEG Data representation of a PhotoKit asset for copying into the vault's media folder.
    public func exportPhotoData(for asset: PHAsset) async -> Data? {
        let options = PHImageRequestOptions()
        options.isNetworkAccessAllowed = true
        options.deliveryMode = .highQualityFormat

        return await withCheckedContinuation { cont in
            PHImageManager.default().requestImageDataAndOrientation(for: asset, options: options) { data, _, _, _ in
                cont.resume(returning: data)
            }
        }
    }
}
