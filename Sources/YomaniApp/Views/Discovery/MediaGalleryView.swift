import SwiftUI
import AppKit
import ImageIO
import YomaniCore

/// Shared thumbnail cache so Media Gallery and Weekly Review never decode full-res photos on the main thread.
@MainActor
final class VaultThumbnailCache {
    static let shared = VaultThumbnailCache()
    private let cache: NSCache<NSString, NSImage> = {
        let c = NSCache<NSString, NSImage>()
        c.countLimit = 250
        return c
    }()

    func image(forKey key: String) -> NSImage? {
        cache.object(forKey: key as NSString)
    }

    func setImage(_ image: NSImage, forKey key: String) {
        cache.setObject(image, forKey: key as NSString)
    }

    func loadOrFetchImage(at url: URL, maxPixelSize: CGFloat) -> NSImage? {
        let key = "\(url.path)::\(Int(maxPixelSize))"
        if let cached = image(forKey: key) {
            return cached
        }
        guard let cgImage = Self.loadDownsampledCGImage(at: url, maxPixelSize: maxPixelSize) else {
            return nil
        }
        let img = NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
        setImage(img, forKey: key)
        return img
    }

    nonisolated static func loadDownsampledCGImage(at url: URL, maxPixelSize: CGFloat) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            return nil
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
            kCGImageSourceCreateThumbnailWithTransform: true
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}

/// Async downsampled thumbnail view for vault media items (images and non-image attachments).
public struct VaultMediaThumbnailView: View {
    let url: URL
    let maxPixelSize: CGFloat
    let palette: YomaniPalette

    @State private var loadedImage: NSImage?
    @State private var didFinishLoading: Bool = false

    public init(url: URL, maxPixelSize: CGFloat = 480, palette: YomaniPalette) {
        self.url = url
        self.maxPixelSize = maxPixelSize
        self.palette = palette
    }

    public var body: some View {
        Group {
            if let img = loadedImage {
                Image(nsImage: img)
                    .resizable()
                    .scaledToFill()
            } else if didFinishLoading {
                Rectangle()
                    .fill(palette.surfaceBackground)
                    .overlay(
                        Label(url.lastPathComponent, systemImage: "doc.fill")
                            .font(.caption)
                            .foregroundStyle(palette.secondaryText)
                            .lineLimit(2)
                            .padding(8)
                    )
            } else {
                Rectangle()
                    .fill(palette.surfaceBackground.opacity(0.7))
            }
        }
        .task(id: url) {
            let key = "\(url.path)::\(Int(maxPixelSize))"
            if let cached = VaultThumbnailCache.shared.image(forKey: key) {
                loadedImage = cached
                didFinishLoading = true
                return
            }
            let targetURL = url
            let targetSize = maxPixelSize
            let cgImage: CGImage? = await Task.detached(priority: .utility) {
                VaultThumbnailCache.loadDownsampledCGImage(at: targetURL, maxPixelSize: targetSize)
            }.value
            guard !Task.isCancelled else { return }
            if let cgImage {
                let img = NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
                VaultThumbnailCache.shared.setImage(img, forKey: key)
                loadedImage = img
            } else {
                loadedImage = nil
            }
            didFinishLoading = true
        }
    }
}

public struct MediaGalleryView: View {
    @Bindable var appState: AppState
    let palette: YomaniPalette

    @State private var selectedItem: EntryMediaItem?

    private let columns = [GridItem(.adaptive(minimum: 170, maximum: 240), spacing: 12)]

    public var body: some View {
        let mediaItems = appState.allMediaItems

        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Media Gallery")
                            .font(.system(size: 28, weight: .semibold, design: .serif))
                            .foregroundStyle(palette.primaryText)
                        Text("\(mediaItems.count) photos & attachments stored locally inside your vault.")
                            .font(.system(size: 13.5))
                            .foregroundStyle(palette.secondaryText)
                    }
                    Spacer()
                }

                if mediaItems.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "photo.on.rectangle.angled")
                            .font(.system(size: 36))
                            .foregroundStyle(palette.mutedText)
                        Text("No media attachments yet.")
                            .font(.system(size: 15, weight: .medium, design: .serif))
                            .foregroundStyle(palette.primaryText)
                        Text("Drag photos directly into any entry or click a photo in the Today's Context drawer.")
                            .font(.system(size: 13))
                            .foregroundStyle(palette.secondaryText)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(44)
                    .background(palette.surfaceBackground)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                } else {
                    LazyVGrid(columns: columns, spacing: 12) {
                        ForEach(mediaItems) { item in
                            Button {
                                selectedItem = item
                            } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    VaultMediaThumbnailView(url: item.fileURL, maxPixelSize: 480, palette: palette)
                                        .frame(height: 150)
                                        .frame(maxWidth: .infinity)
                                        .clipped()
                                        .clipShape(RoundedRectangle(cornerRadius: 10))

                                    Text(item.day.isoString)
                                        .font(.system(size: 11, weight: .medium))
                                        .foregroundStyle(palette.mutedText)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(32)
            .frame(maxWidth: 1020, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background(palette.canvasBackground)
        .sheet(item: $selectedItem) { item in
            VStack(spacing: 14) {
                HStack {
                    Text(item.day.isoString)
                        .font(.headline)
                    Spacer()
                    Button("Jump to Entry") {
                        if let entry = appState.entries.first(where: { $0.id == item.entryID }) {
                            appState.selectEntry(entry)
                            appState.selectedDestination = .timeline
                        }
                        selectedItem = nil
                    }
                    .buttonStyle(.borderedProminent)
                    Button("Close") { selectedItem = nil }
                }
                if let img = VaultThumbnailCache.shared.loadOrFetchImage(at: item.fileURL, maxPixelSize: 1600) ?? NSImage(contentsOf: item.fileURL) {
                    Image(nsImage: img)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: 760, maxHeight: 540)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                } else {
                    VStack(spacing: 14) {
                        Image(systemName: "doc.richtext.fill")
                            .font(.system(size: 46))
                            .foregroundStyle(palette.accent)
                        Text(item.fileURL.lastPathComponent)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(palette.primaryText)
                        HStack(spacing: 10) {
                            Button("Open in Default App") {
                                NSWorkspace.shared.open(item.fileURL)
                            }
                            .buttonStyle(.borderedProminent)
                            Button("Reveal in Finder") {
                                NSWorkspace.shared.activateFileViewerSelecting([item.fileURL])
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(32)
                    .background(palette.surfaceBackground)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                }
            }
            .padding(20)
            .frame(minWidth: 540, minHeight: 440)
        }
    }
}
