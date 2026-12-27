import SwiftUI
import YomaniCore

/// Visual Shelf of Bound Monthly Volumes + Expanded 9-Tier Literary Milestones.
/// Each calendar month with entries becomes a physical cloth-bound book spine whose
/// thickness reflects word volume, color reflects average mood, and gold band marks prolific months.
public struct LivingBookshelfView: View {
    let volumes: [BoundVolume]
    let status: BookMilestoneStatus
    let palette: YomaniPalette
    let onOpenVolume: (BoundVolume) -> Void

    @State private var inspectedVolume: BoundVolume?

    public init(
        volumes: [BoundVolume],
        status: BookMilestoneStatus,
        palette: YomaniPalette,
        onOpenVolume: @escaping (BoundVolume) -> Void
    ) {
        self.volumes = volumes
        self.status = status
        self.palette = palette
        self.onOpenVolume = onOpenVolume
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            // Header
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("LIVING BOOKSHELF · LITERARY MILESTONES")
                        .font(.system(size: 10.5, weight: .semibold))
                        .tracking(0.8)
                        .foregroundStyle(palette.mutedText)
                    Text("\(volumes.count) bound \(volumes.count == 1 ? "volume" : "volumes") · \(status.unlocked.count) of \(BookMilestone.all.count) literary tiers unlocked")
                        .font(.system(size: 12))
                        .foregroundStyle(palette.secondaryText)
                }
                Spacer()
                if let next = status.nextMilestone {
                    Text("\(status.totalWords.formatted()) / \(next.targetWords.formatted()) words toward \(next.title)")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(palette.warmGold)
                } else {
                    Text("All literary tiers unlocked!")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(palette.successGreen)
                }
            }

            // Physical Shelf of Bound Monthly Spines
            if volumes.isEmpty {
                HStack(spacing: 12) {
                    Image(systemName: "books.vertical")
                        .font(.system(size: 22))
                        .foregroundStyle(palette.mutedText)
                    Text("Your first bound volume will appear on this shelf as soon as you write your first entry.")
                        .font(.system(size: 13))
                        .foregroundStyle(palette.secondaryText)
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(palette.canvasBackground)
                .clipShape(RoundedRectangle(cornerRadius: 10))
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(alignment: .bottom, spacing: 7) {
                            ForEach(volumes) { volume in
                                bookSpineButton(volume)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 12)
                        .padding(.bottom, 6)
                    }

                    // Warm wooden/editorial shelf ledge
                    RoundedRectangle(cornerRadius: 3)
                        .fill(
                            LinearGradient(
                                colors: [palette.border, palette.border.opacity(0.65)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .frame(height: 8)
                        .shadow(color: .black.opacity(0.08), radius: 4, y: 3)
                }
                .padding(.vertical, 4)
            }

            // Expanded 9-Tier Literary Milestone Strip
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(BookMilestone.all) { milestone in
                        let unlocked = status.totalWords >= milestone.targetWords
                        let isNext = status.nextMilestone?.id == milestone.id
                        VStack(alignment: .leading, spacing: 5) {
                            HStack {
                                Image(systemName: milestone.iconName)
                                    .font(.system(size: 15))
                                    .foregroundStyle(unlocked ? palette.warmGold : palette.mutedText)
                                Spacer()
                                if unlocked {
                                    Image(systemName: "checkmark.seal.fill")
                                        .font(.system(size: 12))
                                        .foregroundStyle(palette.successGreen)
                                } else if isNext {
                                    Text("\(Int((status.progressToNext * 100).rounded()))%")
                                        .font(.system(size: 10, weight: .bold))
                                        .foregroundStyle(palette.warmGold)
                                }
                            }
                            Text(milestone.title)
                                .font(.system(size: 13, weight: .semibold, design: .serif))
                                .foregroundStyle(unlocked || isNext ? palette.primaryText : palette.mutedText)
                                .lineLimit(1)
                            Text("\(milestone.targetWords.formatted())w")
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(palette.mutedText)
                        }
                        .padding(12)
                        .frame(width: 126, alignment: .leading)
                        .background(unlocked ? palette.warmGold.opacity(0.12) : palette.canvasBackground)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10)
                                .stroke(isNext ? palette.warmGold : palette.border.opacity(0.6), lineWidth: isNext ? 1.5 : 1)
                        )
                        .help(milestone.tagline)
                    }
                }
                .padding(.vertical, 2)
            }
        }
        .padding(20)
        .background(palette.surfaceBackground)
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private func bookSpineButton(_ volume: BoundVolume) -> some View {
        let width = spineWidth(for: volume.totalWords)
        let height = spineHeight(for: volume)
        let cloth = Color(hex: volume.spineColorHex)

        return Button {
            inspectedVolume = volume
        } label: {
            ZStack {
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [cloth.opacity(0.92), cloth, cloth.opacity(0.84)],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )

                // Subtle cloth highlight on left spine edge
                HStack(spacing: 0) {
                    Rectangle()
                        .fill(.white.opacity(0.18))
                        .frame(width: 2)
                    Spacer()
                    Rectangle()
                        .fill(.black.opacity(0.16))
                        .frame(width: 1.5)
                }
                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))

                VStack(spacing: 0) {
                    if volume.hasGoldBand {
                        Rectangle()
                            .fill(Color(hex: "#E8C36A").opacity(0.85))
                            .frame(height: 3)
                            .padding(.top, 10)
                    } else {
                        Spacer().frame(height: 13)
                    }

                    Spacer()

                    Text(volume.shortMonthLabel.uppercased())
                        .font(.system(size: 10, weight: .bold, design: .serif))
                        .tracking(0.8)
                        .foregroundStyle(.white.opacity(0.94))

                    Text(String(format: "%02d", volume.year % 100))
                        .font(.system(size: 9, weight: .medium, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.72))

                    Spacer()

                    if volume.hasGoldBand {
                        Rectangle()
                            .fill(Color(hex: "#E8C36A").opacity(0.85))
                            .frame(height: 2)
                            .padding(.bottom, 10)
                    } else {
                        Text("\(volume.entryCount)d")
                            .font(.system(size: 8.5, weight: .medium))
                            .foregroundStyle(.white.opacity(0.65))
                            .padding(.bottom, 8)
                    }
                }
            }
            .frame(width: width, height: height)
            .shadow(color: .black.opacity(0.14), radius: 3, x: 1, y: 2)
        }
        .buttonStyle(.plain)
        .help("\(volume.monthLabel): \(volume.totalWords.formatted()) words across \(volume.entryCount) days")
        .popover(
            isPresented: Binding(
                get: { inspectedVolume?.id == volume.id },
                set: { if !$0 { inspectedVolume = nil } }
            ),
            arrowEdge: .top
        ) {
            volumePopover(volume)
        }
    }

    private func volumePopover(_ volume: BoundVolume) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 3)
                    .fill(Color(hex: volume.spineColorHex))
                    .frame(width: 10, height: 24)
                VStack(alignment: .leading, spacing: 1) {
                    Text(volume.monthLabel)
                        .font(.system(size: 15, weight: .semibold, design: .serif))
                        .foregroundStyle(palette.primaryText)
                    Text("\(volume.totalWords.formatted()) words · \(volume.entryCount) \(volume.entryCount == 1 ? "day" : "days") written")
                        .font(.system(size: 11.5))
                        .foregroundStyle(palette.secondaryText)
                }
            }

            HStack(spacing: 14) {
                if volume.goalDaysCount > 0 {
                    Label("\(volume.goalDaysCount) full pages", systemImage: "checkmark.circle.fill")
                        .font(.system(size: 11.5))
                        .foregroundStyle(palette.successGreen)
                }
                if let avg = volume.averageMood {
                    Label(String(format: "Avg mood %.1f/5", avg), systemImage: "sun.max.fill")
                        .font(.system(size: 11.5))
                        .foregroundStyle(palette.warmGold)
                }
            }

            if !volume.topTags.isEmpty {
                HStack(spacing: 6) {
                    ForEach(volume.topTags, id: \.self) { tag in
                        Text("#\(tag)")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(palette.secondaryText)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(palette.surfaceBackground)
                            .clipShape(Capsule())
                    }
                }
            }

            Divider()

            HStack {
                Spacer()
                Button("Read This Month") {
                    inspectedVolume = nil
                    onOpenVolume(volume)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .tint(palette.accent)
            }
        }
        .padding(16)
        .frame(width: 260)
        .background(palette.canvasBackground)
    }

    private func spineWidth(for wordCount: Int) -> CGFloat {
        let clamped = min(max(Double(wordCount), 500), 18_000)
        let ratio = (clamped - 500) / (18_000 - 500)
        return CGFloat(32.0 + ratio * 24.0)
    }

    private func spineHeight(for volume: BoundVolume) -> CGFloat {
        let bonus = min(22.0, Double(volume.entryCount) * 0.8)
        let wobble = Double((volume.month * 7 + volume.year) % 9)
        return CGFloat(126.0 + bonus + wobble)
    }
}
