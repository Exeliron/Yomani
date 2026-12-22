import SwiftUI
import YomaniCore

public struct PromptBankView: View {
    @Bindable var appState: AppState
    let palette: YomaniPalette

    @State private var searchText: String = ""
    @State private var selectedCategory: PromptCategory? = nil
    @State private var selectedEffort: PromptEffort? = nil
    @State private var selectedFormat: PromptFormat? = nil
    @State private var favoritesOnly: Bool = false
    @State private var showHiddenOnly: Bool = false
    @State private var isAddingCustom: Bool = false
    @State private var customPromptText: String = ""
    @State private var customCategory: PromptCategory = .blindSpots

    private var hiddenCount: Int {
        appState.promptEngine.allHiddenPrompts(state: appState.promptState).count
    }

    private var visiblePrompts: [DiaryPrompt] {
        let all = showHiddenOnly
            ? appState.promptEngine.allHiddenPrompts(state: appState.promptState)
            : appState.promptEngine.allVisiblePrompts(state: appState.promptState)
        return all.filter { prompt in
            if let cat = selectedCategory, prompt.category != cat { return false }
            if let eff = selectedEffort, prompt.effort != eff { return false }
            if let fmt = selectedFormat, prompt.format != fmt { return false }
            if !showHiddenOnly && favoritesOnly && !appState.promptState.favoriteIDs.contains(prompt.id) { return false }
            let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if !q.isEmpty
                && !prompt.text.lowercased().contains(q)
                && !prompt.category.rawValue.lowercased().contains(q)
                && !prompt.format.rawValue.lowercased().contains(q) {
                return false
            }
            return true
        }
    }

    public var body: some View {
        VStack(spacing: 0) {
            // Header + Search + Category / Effort / Format Filters
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Diary Prompt Bank")
                            .font(.system(size: 28, weight: .semibold, design: .serif))
                            .foregroundStyle(palette.primaryText)
                        Text("\(appState.promptEngine.allVisiblePrompts(state: appState.promptState).count) high-signal prompts ready 100% offline — click any prompt to start writing.")
                            .font(.system(size: 13.5))
                            .foregroundStyle(palette.secondaryText)
                    }
                    Spacer()
                    if showHiddenOnly && hiddenCount > 0 {
                        Button("Restore All Hidden") {
                            appState.unhideAllPrompts()
                            showHiddenOnly = false
                        }
                        .buttonStyle(.bordered)
                    }
                    Button {
                        let pick = appState.promptEngine.randomPrompt(
                            in: selectedCategory,
                            effort: selectedEffort,
                            format: selectedFormat,
                            state: appState.promptState
                        )
                        appState.insertPrompt(pick)
                        appState.selectedDestination = .timeline
                    } label: {
                        Label("Surprise Me", systemImage: "shuffle")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(palette.accent)

                    Button {
                        isAddingCustom.toggle()
                    } label: {
                        Label("Add Prompt", systemImage: "plus")
                    }
                    .buttonStyle(.bordered)
                }

                if isAddingCustom {
                    HStack(spacing: 8) {
                        Picker("Category", selection: $customCategory) {
                            ForEach(PromptCategory.allCases) { cat in
                                Text(cat.rawValue).tag(cat)
                            }
                        }
                        .frame(width: 210)
                        TextField("Write your own recurring diary prompt…", text: $customPromptText)
                            .textFieldStyle(.roundedBorder)
                        Button("Save") {
                            appState.addCustomPrompt(category: customCategory, text: customPromptText)
                            customPromptText = ""
                            isAddingCustom = false
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(customPromptText.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                    .padding(10)
                    .background(palette.surfaceBackground)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                }

                HStack(spacing: 10) {
                    TextField("Search prompts…", text: $searchText)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 260)

                    // Effort quick filter
                    HStack(spacing: 5) {
                        ForEach(PromptEffort.allCases) { effort in
                            categoryChip(
                                title: effort.rawValue,
                                icon: effort.iconName,
                                active: selectedEffort == effort
                            ) {
                                selectedEffort = (selectedEffort == effort) ? nil : effort
                            }
                        }
                    }

                    Menu {
                        Button("All Formats") { selectedFormat = nil }
                        Divider()
                        ForEach(PromptFormat.allCases) { fmt in
                            Button(fmt.rawValue) {
                                selectedFormat = (selectedFormat == fmt) ? nil : fmt
                            }
                        }
                    } label: {
                        Label(selectedFormat?.rawValue ?? "Format", systemImage: "line.3.horizontal.decrease.circle")
                            .font(.system(size: 11.5))
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()

                    Toggle("Favorites", isOn: $favoritesOnly)
                        .toggleStyle(.checkbox)

                    if hiddenCount > 0 || showHiddenOnly {
                        categoryChip(
                            title: "Hidden (\(hiddenCount))",
                            icon: "eye.slash",
                            active: showHiddenOnly
                        ) {
                            showHiddenOnly.toggle()
                        }
                    }

                    Spacer()
                    Text("Showing \(visiblePrompts.count)")
                        .font(.caption)
                        .foregroundStyle(palette.mutedText)
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        categoryChip(title: "All Categories", icon: "sparkles", active: selectedCategory == nil) {
                            selectedCategory = nil
                        }
                        ForEach(PromptCategory.allCases) { cat in
                            categoryChip(title: cat.rawValue, icon: cat.iconName, active: selectedCategory == cat) {
                                selectedCategory = (selectedCategory == cat) ? nil : cat
                            }
                        }
                    }
                }
            }
            .padding(24)

            Divider().overlay(palette.border)

            // Prompt List
            ScrollView {
                LazyVStack(spacing: 10) {
                    ForEach(visiblePrompts) { prompt in
                        promptRow(prompt)
                    }
                }
                .padding(24)
            }
        }
        .background(palette.canvasBackground)
    }

    private func categoryChip(title: String, icon: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.system(size: 11.5, weight: active ? .semibold : .regular))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(active ? palette.accent.opacity(0.16) : palette.surfaceBackground)
                .foregroundStyle(active ? palette.accent : palette.secondaryText)
                .clipShape(Capsule())
                .overlay(Capsule().stroke(active ? palette.accent.opacity(0.4) : palette.border, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func promptRow(_ prompt: DiaryPrompt) -> some View {
        let isFav = appState.promptState.favoriteIDs.contains(prompt.id)
        let answeredCount = appState.promptState.answeredByEntry[prompt.id]?.count ?? 0

        return HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Image(systemName: prompt.category.iconName)
                        .font(.system(size: 10.5))
                        .foregroundStyle(palette.warmGold)
                    Text(prompt.category.rawValue.uppercased())
                        .font(.system(size: 10, weight: .semibold))
                        .tracking(0.5)
                        .foregroundStyle(palette.mutedText)
                    if prompt.effort == .low {
                        Text("• Low Energy")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(palette.secondaryText)
                    }
                    if prompt.format != .question {
                        Text("• \(prompt.format.rawValue)")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(palette.secondaryText)
                    }
                    if answeredCount > 0 {
                        Text("• Answered \(answeredCount)×")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(palette.successGreen)
                    }
                    if prompt.isCustom {
                        Text("• Custom")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(palette.accent)
                    }
                }

                Text(prompt.text)
                    .font(.system(size: 14.5, design: .serif))
                    .foregroundStyle(palette.primaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer()

            HStack(spacing: 8) {
                Button {
                    appState.toggleFavoritePrompt(prompt.id)
                } label: {
                    Image(systemName: isFav ? "heart.fill" : "heart")
                        .foregroundStyle(isFav ? palette.accent : palette.mutedText)
                }
                .buttonStyle(.plain)
                .help("Favorite prompt")

                if showHiddenOnly {
                    Button {
                        appState.unhidePrompt(prompt.id)
                        if hiddenCount == 0 {
                            showHiddenOnly = false
                        }
                    } label: {
                        Label("Restore", systemImage: "eye")
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .tint(palette.accent)
                } else {
                    Button {
                        appState.hidePrompt(prompt.id)
                    } label: {
                        Image(systemName: "eye.slash")
                            .foregroundStyle(palette.mutedText)
                    }
                    .buttonStyle(.plain)
                    .help("Hide prompt")

                    Button("Write on This") {
                        appState.insertPrompt(prompt)
                        appState.selectedDestination = .timeline
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .tint(palette.accent)
                }
            }
        }
        .padding(14)
        .background(palette.surfaceBackground)
        .clipShape(RoundedRectangle(cornerRadius: 11))
        .overlay(RoundedRectangle(cornerRadius: 11).stroke(palette.border, lineWidth: 1))
    }
}
