import SwiftUI
import AppKit
import YomaniCore

public struct MediaGalleryView: View {
    @Bindable var appState: AppState
    let palette: YomaniPalette

    @State private var selectedItem: EntryMediaItem?

    private let columns = [GridItem(.adaptive(minimum: 170, maximum: 240), spacing: 12)]

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Media Gallery")
                            .font(.system(size: 28, weight: .semibold, design: .serif))
                            .foregroundStyle(palette.primaryText)
                        Text("\(appState.allMediaItems.count) photos & attachments stored locally inside your vault.")
                            .font(.system(size: 13.5))
                            .foregroundStyle(palette.secondaryText)
                    }
                    Spacer()
                }

                if appState.allMediaItems.isEmpty {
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
                        ForEach(appState.allMediaItems) { item in
                            Button {
                                selectedItem = item
                            } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    if let img = NSImage(contentsOf: item.fileURL) {
                                        Image(nsImage: img)
                                            .resizable()
                                            .scaledToFill()
                                            .frame(height: 150)
                                            .frame(maxWidth: .infinity)
                                            .clipped()
                                            .clipShape(RoundedRectangle(cornerRadius: 10))
                                    } else {
                                        RoundedRectangle(cornerRadius: 10)
                                            .fill(palette.surfaceBackground)
                                            .frame(height: 150)
                                            .overlay(
                                                Label(item.fileURL.lastPathComponent, systemImage: "doc.fill")
                                                    .font(.caption)
                                                    .foregroundStyle(palette.secondaryText)
                                                    .padding(8)
                                            )
                                    }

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
                if let img = NSImage(contentsOf: item.fileURL) {
                    Image(nsImage: img)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: 760, maxHeight: 540)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                }
            }
            .padding(20)
            .frame(minWidth: 540, minHeight: 440)
        }
    }
}
