import SwiftUI
import YomaniCore

private enum PromptSpreadFilter: Hashable, Identifiable {
    case all
    case lowEnergy
    case deep
    case favorites
    case category(PromptCategory)

    var id: String {
        switch self {
        case .all: return "all"
        case .lowEnergy: return "lowEnergy"
        case .deep: return "deep"
        case .favorites: return "favorites"
        case .category(let cat): return "cat-\(cat.rawValue)"
        }
    }

    var title: String {
        switch self {
        case .all: return "Curated Mix"
        case .lowEnergy: return "Low Energy"
        case .deep: return "Deep"
        case .favorites: return "Favorites"
        case .category(let cat): return cat.rawValue
        }
    }

    var iconName: String {
        switch self {
        case .all: return "sparkles"
        case .lowEnergy: return "feather"
        case .deep: return "scope"
        case .favorites: return "star.fill"
        case .category(let cat): return cat.iconName
        }
    }

    static var allFilters: [PromptSpreadFilter] {
        var list: [PromptSpreadFilter] = [.all, .lowEnergy, .deep, .favorites]
        list.append(contentsOf: PromptCategory.allCases.map { .category($0) })
        return list
    }
}

/// Editorial on-demand "Index Card Spread" prompt browser.
/// Opens over the current page without pulling the user out of their writing context:
/// deals 3 tactile stationery cards at a time, with instant filtering, shuffle, and browse-all search.
public struct PromptSpreadOverlayView: View {
    @Bindable var appState: AppState
    let palette: YomaniPalette

    @State private var selectedFilter: PromptSpreadFilter = .all
    @State private var searchText: String = ""
    @State private var isBrowsingAll: Bool = false
    @State private var dealtCards: [DiaryPrompt] = []
    @State private var dealGeneration: Int = 0
    @State private var hasIncludedTomorrowOpener: Bool = false

    public init(appState: AppState, palette: YomaniPalette) {
        self.appState = appState
        self.palette = palette
    }

    private var matchingPool: [DiaryPrompt] {
        let all = appState.promptEngine.allVisiblePrompts(state: appState.promptState)
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        return all.filter { prompt in
            switch selectedFilter {
            case .all:
                break
            case .lowEnergy:
                if prompt.effort != .low { return false }
            case .deep:
                if prompt.effort != .deep { return false }
            case .favorites:
                if !appState.promptState.favoriteIDs.contains(prompt.id) { return false }
            case .category(let cat):
                if prompt.category != cat { return false }
            }

            if !q.isEmpty {
                let matches = prompt.text.lowercased().contains(q)
                    || prompt.category.rawValue.lowercased().contains(q)
                    || prompt.format.rawValue.lowercased().contains(q)
                    || prompt.effort.rawValue.lowercased().contains(q)
                if !matches { return false }
            }
            return true
        }
    }

    private var isShowingListView: Bool {
        isBrowsingAll || !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public var body: some View {
        VStack(spacing: 0) {
            headerBar
            filterStrip
            Divider().overlay(palette.border.opacity(0.75))

            if isShowingListView {
                browseAllGrid
            } else {
                threeCardSpread
            }

            Divider().overlay(palette.border.opacity(0.75))
            footerBar
        }
        .frame(width: 840, height: 540)
        .background(palette.canvasBackground)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(palette.border, lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.24), radius: 32, y: 14)
        .background {
            Button("") {
                appState.isPromptBrowserPresented = false
            }
            .keyboardShortcut(.cancelAction)
            .opacity(0)
            .allowsHitTesting(false)
        }
        .onAppear {
            dealSpread(animated: false, includeTomorrowOpener: true)
        }
        .onChange(of: selectedFilter) { _, _ in
            dealSpread(animated: true, includeTomorrowOpener: false)
        }
        .onExitCommand {
            appState.isPromptBrowserPresented = false
        }
    }

    // MARK: - Header & Filter Strip

    private var headerBar: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Need a spark?")
                    .font(.system(size: 22, weight: .semibold, design: .serif))
                    .foregroundStyle(palette.primaryText)
                Text("Pick an index card to drop onto your page — or deal a fresh three.")
                    .font(.system(size: 12.5))
                    .foregroundStyle(palette.mutedText)
            }

            Spacer()

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12))
                    .foregroundStyle(palette.mutedText)
                TextField("Search prompts…", text: $searchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5))
                    .frame(width: 170)
                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 11.5))
                            .foregroundStyle(palette.mutedText)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(palette.surfaceBackground)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(palette.border, lineWidth: 1)
            )

            Button {
                appState.isPromptBrowserPresented = false
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(palette.mutedText)
                    .frame(width: 28, height: 28)
                    .background(palette.surfaceBackground.opacity(0.8))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .help("Close (Esc)")
        }
        .padding(.horizontal, 24)
        .padding(.top, 20)
        .padding(.bottom, 12)
    }

    private var filterStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7) {
                ForEach(PromptSpreadFilter.allFilters) { filter in
                    let active = selectedFilter == filter
                    Button {
                        withAnimation(.easeInOut(duration: 0.16)) {
                            selectedFilter = filter
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: filter.iconName)
                                .font(.system(size: 10.5))
                            Text(filter.title)
                                .font(.system(size: 11.5, weight: active ? .semibold : .medium))
                        }
                        .padding(.horizontal, 11)
                        .padding(.vertical, 5.5)
                        .background(active ? palette.accent : palette.surfaceBackground)
                        .foregroundStyle(active ? .white : palette.secondaryText)
                        .clipShape(Capsule())
                        .overlay(
                            Capsule()
                                .stroke(active ? Color.clear : palette.border.opacity(0.8), lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 14)
        }
    }

    // MARK: - 3-Card Stationery Spread

    private var threeCardSpread: some View {
        Group {
            if dealtCards.isEmpty {
                emptyFilterState
            } else {
                HStack(alignment: .top, spacing: 16) {
                    ForEach(Array(dealtCards.enumerated()), id: \.element.id) { index, prompt in
                        PromptIndexCardView(
                            prompt: prompt,
                            isFromYesterday: prompt.id.hasPrefix("tomorrow-opener-"),
                            isFavorite: appState.promptState.favoriteIDs.contains(prompt.id),
                            palette: palette,
                            onSelect: {
                                selectAndInsert(prompt)
                            },
                            onToggleFavorite: {
                                appState.toggleFavoritePrompt(prompt.id)
                            },
                            onHide: {
                                appState.hidePrompt(prompt.id)
                                replaceCard(at: index)
                            }
                        )
                    }
                }
                .id(dealGeneration)
                .transition(.opacity.combined(with: .scale(scale: 0.985)))
                .padding(.horizontal, 24)
                .padding(.vertical, 22)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    // MARK: - Browse All Grid

    private var browseAllGrid: some View {
        let pool = matchingPool
        return Group {
            if pool.isEmpty {
                emptyFilterState
            } else {
                ScrollView {
                    LazyVGrid(
                        columns: [
                            GridItem(.flexible(), spacing: 14),
                            GridItem(.flexible(), spacing: 14)
                        ],
                        spacing: 14
                    ) {
                        ForEach(pool) { prompt in
                            compactPromptCard(prompt)
                        }
                    }
                    .padding(22)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private func compactPromptCard(_ prompt: DiaryPrompt) -> some View {
        let isFav = appState.promptState.favoriteIDs.contains(prompt.id)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: prompt.category.iconName)
                    .font(.system(size: 10))
                    .foregroundStyle(palette.accent)
                Text(prompt.category.rawValue.uppercased())
                    .font(.system(size: 9.5, weight: .semibold))
                    .tracking(0.7)
                    .foregroundStyle(palette.mutedText)
                    .lineLimit(1)
                Spacer()
                Text(prompt.effort.rawValue)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(palette.mutedText)
            }

            Text("“\(prompt.text)”")
                .font(.system(size: 14, weight: .regular, design: .serif))
                .foregroundStyle(palette.primaryText)
                .lineSpacing(3)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 4)

            HStack {
                Text(prompt.format.rawValue)
                    .font(.system(size: 10.5))
                    .foregroundStyle(palette.mutedText)
                Spacer()
                Button {
                    appState.toggleFavoritePrompt(prompt.id)
                } label: {
                    Image(systemName: isFav ? "star.fill" : "star")
                        .font(.system(size: 11))
                        .foregroundStyle(isFav ? palette.warmGold : palette.mutedText)
                }
                .buttonStyle(.plain)

                Button("Use") {
                    selectAndInsert(prompt)
                }
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(palette.accent)
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.surfaceBackground)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(palette.border, lineWidth: 1)
        )
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .onTapGesture {
            selectAndInsert(prompt)
        }
    }

    private var emptyFilterState: some View {
        VStack(spacing: 10) {
            Image(systemName: selectedFilter == .favorites ? "star" : "rectangle.stack")
                .font(.system(size: 28))
                .foregroundStyle(palette.mutedText)
            Text(selectedFilter == .favorites ? "No favorite prompts yet" : "No matching prompts")
                .font(.system(size: 16, weight: .semibold, design: .serif))
                .foregroundStyle(palette.primaryText)
            Text(selectedFilter == .favorites
                 ? "Star any index card to keep your favorite sparks close at hand."
                 : "Try clearing your search or switching to Curated Mix.")
                .font(.system(size: 12.5))
                .foregroundStyle(palette.mutedText)
            if selectedFilter != .all || !searchText.isEmpty {
                Button("Show Curated Mix") {
                    searchText = ""
                    selectedFilter = .all
                    isBrowsingAll = false
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Footer Bar

    private var footerBar: some View {
        HStack(spacing: 12) {
            if !isShowingListView {
                Button {
                    dealSpread(animated: true, includeTomorrowOpener: false)
                } label: {
                    Label("Deal 3 New", systemImage: "shuffle")
                        .font(.system(size: 12.5, weight: .semibold))
                }
                .buttonStyle(.borderedProminent)
                .tint(palette.accent)
                .keyboardShortcut("r", modifiers: .command)
                .disabled(matchingPool.isEmpty)
            }

            Button {
                withAnimation(.easeInOut(duration: 0.18)) {
                    if !searchText.isEmpty {
                        searchText = ""
                        isBrowsingAll = false
                    } else {
                        isBrowsingAll.toggle()
                    }
                }
            } label: {
                Label(
                    isShowingListView ? "Back to 3-Card Spread" : "Browse All (\(matchingPool.count))",
                    systemImage: isShowingListView ? "rectangle.split.3x1" : "square.grid.2x2"
                )
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(palette.secondaryText)
            }
            .buttonStyle(.plain)

            Spacer()

            Button {
                appState.isPromptBrowserPresented = false
                appState.selectedDestination = .promptBank
            } label: {
                HStack(spacing: 4) {
                    Text("Manage Prompt Bank")
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 10))
                }
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(palette.mutedText)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 14)
    }

    // MARK: - Dealing & Selection Logic

    private func dealSpread(animated: Bool, includeTomorrowOpener: Bool) {
        let pool = matchingPool
        let previousIDs = Set(dealtCards.map(\.id))

        let freshCandidates: [DiaryPrompt]
        if pool.count > 3 {
            let unseen = pool.filter { !previousIDs.contains($0.id) }
            freshCandidates = unseen.count >= 3 ? unseen : pool
        } else {
            freshCandidates = pool
        }

        var chosen: [DiaryPrompt] = []
        var usedIDs: Set<String> = []
        var usedCategories: Set<PromptCategory> = []

        if selectedFilter == .all && includeTomorrowOpener && !hasIncludedTomorrowOpener && appState.isShowingTomorrowOpener {
            let opener = appState.activeDailyPrompt
            chosen.append(opener)
            usedIDs.insert(opener.id)
            usedCategories.insert(opener.category)
            hasIncludedTomorrowOpener = true
        }

        if selectedFilter == .all {
            // Balance the 3-card spread across Low Energy, Standard, and Deep when possible.
            let targetEfforts: [PromptEffort] = [.low, .medium, .deep]
            for effort in targetEfforts where chosen.count < 3 {
                let bucket = freshCandidates.filter {
                    $0.effort == effort && !usedIDs.contains($0.id)
                }
                let distinctCat = bucket.filter { !usedCategories.contains($0.category) }
                if let pick = (distinctCat.isEmpty ? bucket : distinctCat).randomElement() {
                    chosen.append(pick)
                    usedIDs.insert(pick.id)
                    usedCategories.insert(pick.category)
                }
            }
        }

        // Fill any remaining slots up to 3, preferring distinct categories.
        let remaining = freshCandidates.filter { !usedIDs.contains($0.id) }.shuffled()
        for candidate in remaining where chosen.count < 3 {
            if !usedCategories.contains(candidate.category) || remaining.count <= (3 - chosen.count) {
                chosen.append(candidate)
                usedIDs.insert(candidate.id)
                usedCategories.insert(candidate.category)
            }
        }
        if chosen.count < 3 {
            for candidate in remaining where chosen.count < 3 && !usedIDs.contains(candidate.id) {
                chosen.append(candidate)
                usedIDs.insert(candidate.id)
            }
        }

        if animated {
            withAnimation(.spring(response: 0.34, dampingFraction: 0.84)) {
                dealtCards = chosen
                dealGeneration += 1
            }
        } else {
            dealtCards = chosen
            dealGeneration += 1
        }
    }

    private func replaceCard(at index: Int) {
        guard dealtCards.indices.contains(index) else { return }
        let currentIDs = Set(dealtCards.map(\.id))
        let replacement = matchingPool
            .filter { !currentIDs.contains($0.id) }
            .randomElement()

        withAnimation(.easeInOut(duration: 0.22)) {
            if let replacement {
                dealtCards[index] = replacement
            } else {
                dealtCards.remove(at: index)
            }
        }
    }

    private func selectAndInsert(_ prompt: DiaryPrompt) {
        appState.isPromptBrowserPresented = false
        appState.selectedDestination = .timeline
        appState.insertPrompt(prompt)
    }
}

/// A single tactile stationery index card in the 3-card spread.
private struct PromptIndexCardView: View {
    let prompt: DiaryPrompt
    let isFromYesterday: Bool
    let isFavorite: Bool
    let palette: YomaniPalette
    let onSelect: () -> Void
    let onToggleFavorite: () -> Void
    let onHide: () -> Void

    @State private var isHovered: Bool = false

    private var accentRuleColor: Color {
        if isFromYesterday { return palette.warmGold }
        switch prompt.effort {
        case .low: return palette.warmGold.opacity(0.85)
        case .medium: return palette.accent.opacity(0.65)
        case .deep: return palette.accent
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Subtle top stationery stripe
            Rectangle()
                .fill(accentRuleColor)
                .frame(height: 3)

            VStack(alignment: .leading, spacing: 14) {
                // Category & effort header
                HStack(spacing: 6) {
                    Image(systemName: isFromYesterday ? "arrow.uturn.right.circle.fill" : prompt.category.iconName)
                        .font(.system(size: 10.5))
                        .foregroundStyle(isFromYesterday ? palette.warmGold : palette.accent)

                    Text(isFromYesterday ? "FROM YESTERDAY" : prompt.category.rawValue.uppercased())
                        .font(.system(size: 9.5, weight: .bold))
                        .tracking(0.8)
                        .foregroundStyle(palette.mutedText)
                        .lineLimit(1)

                    Spacer(minLength: 4)
                }

                // Editorial serif prompt text
                Text("“\(prompt.text)”")
                    .font(.system(size: 16.5, weight: .regular, design: .serif))
                    .foregroundStyle(palette.primaryText)
                    .lineSpacing(4.5)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)

                Spacer(minLength: 10)

                // Subtle metadata tags (effort + format)
                HStack(spacing: 6) {
                    Label(prompt.effort.rawValue, systemImage: prompt.effort.iconName)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(palette.secondaryText)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(palette.canvasBackground.opacity(0.85))
                        .clipShape(Capsule())

                    Text(prompt.format.rawValue)
                        .font(.system(size: 10.5))
                        .foregroundStyle(palette.mutedText)
                }

                Divider().overlay(palette.border.opacity(0.65))

                // Card actions
                HStack(spacing: 6) {
                    if !isFromYesterday {
                        Button(action: onToggleFavorite) {
                            Image(systemName: isFavorite ? "star.fill" : "star")
                                .font(.system(size: 12))
                                .foregroundStyle(isFavorite ? palette.warmGold : palette.mutedText)
                                .padding(4)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(isFavorite ? "Remove from Favorites" : "Save to Favorites")

                        Button(action: onHide) {
                            Image(systemName: "eye.slash")
                                .font(.system(size: 11.5))
                                .foregroundStyle(palette.mutedText)
                                .padding(4)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("Hide prompt and deal another")
                    }

                    Spacer()

                    Button(action: onSelect) {
                        HStack(spacing: 4) {
                            Text("Use Card")
                            Image(systemName: "arrow.turn.down.right")
                                .font(.system(size: 9.5, weight: .semibold))
                        }
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(isHovered ? .white : palette.accent)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(isHovered ? palette.accent : palette.accent.opacity(0.12))
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(18)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(palette.surfaceBackground)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(isHovered ? palette.accent.opacity(0.65) : palette.border, lineWidth: isHovered ? 1.5 : 1)
        )
        .shadow(
            color: .black.opacity(isHovered ? 0.12 : 0.05),
            radius: isHovered ? 14 : 6,
            y: isHovered ? 6 : 2
        )
        .offset(y: isHovered ? -3 : 0)
        .animation(.easeOut(duration: 0.16), value: isHovered)
        .onHover { hovering in
            isHovered = hovering
        }
        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .onTapGesture {
            onSelect()
        }
    }
}
