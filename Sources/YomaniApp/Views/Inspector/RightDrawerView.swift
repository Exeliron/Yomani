import SwiftUI
import YomaniCore

/// Collapsible right-hand inspector drawer displaying Daily Habits, Mood & Custom Properties,
/// Entry Metadata, and macOS "Today's Context" (Calendar events & Photos).
public struct RightDrawerView: View {
    @Bindable var appState: AppState
    let palette: YomaniPalette

    @State private var isEditingPlace: Bool = false
    @State private var placeQuery: String = ""
    @State private var placeResults: [EntryLocation] = []
    @State private var isSearchingPlaces: Bool = false
    @State private var sidePrompts: [DiaryPrompt] = []
    @State private var sidePromptsLighterOnly: Bool = false

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let entry = appState.selectedEntry {
                    // 0. Always-Handy Side Prompts (click any to append right into your entry)
                    sidePromptsSection(for: entry)

                    Divider().overlay(palette.border)

                    // 1. Primary-Journal Habits Checklist
                    habitsSection(for: entry.day)

                    Divider().overlay(palette.border)

                    // 2. Mood & Custom Daily Properties (Primary Journal)
                    if entry.journalID == appState.primaryJournal.id {
                        moodAndPropertiesSection(for: entry)
                        Divider().overlay(palette.border)
                    }

                    // 3. Today's Context (EventKit Calendar + PhotoKit Daily Photos)
                    todaysContextSection(for: entry.day)

                    Divider().overlay(palette.border)

                    // 4. Entry Context Metadata
                    metadataSection(for: entry)
                }
            }
            .padding(14)
        }
        .background(palette.sidebarBackground)
        .onAppear {
            if sidePrompts.isEmpty {
                refreshSidePrompts()
            }
        }
    }

    private func refreshSidePrompts() {
        let moodScore = appState.selectedEntry?.mood?.score
        var picks: [DiaryPrompt] = []
        var usedIDs: Set<String> = []
        for _ in 0..<3 {
            let pick = appState.promptEngine.randomPrompt(
                effort: sidePromptsLighterOnly ? .low : nil,
                moodScore: moodScore,
                state: appState.promptState,
                excludingID: usedIDs.first
            )
            if !usedIDs.contains(pick.id) {
                picks.append(pick)
                usedIDs.insert(pick.id)
            }
        }
        sidePrompts = picks
    }

    private func sidePromptsSection(for entry: JournalEntry) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text("PROMPTS")
                    .font(.system(size: 10.5, weight: .semibold))
                    .tracking(0.8)
                    .foregroundStyle(palette.mutedText)
                Spacer()
                Button {
                    sidePromptsLighterOnly.toggle()
                    refreshSidePrompts()
                } label: {
                    Label("Lighter", systemImage: "feather")
                        .font(.system(size: 10.5, weight: sidePromptsLighterOnly ? .semibold : .medium))
                        .foregroundStyle(sidePromptsLighterOnly ? palette.accent : palette.secondaryText)
                }
                .buttonStyle(.plain)
                .help("Show only low-energy lists and sentence stems")

                Button {
                    refreshSidePrompts()
                } label: {
                    Image(systemName: "shuffle")
                        .font(.system(size: 11))
                        .foregroundStyle(palette.secondaryText)
                }
                .buttonStyle(.plain)
                .help("Shuffle side prompts")
            }

            ForEach(sidePrompts) { prompt in
                Button {
                    appState.insertPrompt(prompt)
                    // Replace only the clicked prompt with a fresh one
                    let replacement = appState.promptEngine.randomPrompt(
                        effort: sidePromptsLighterOnly ? .low : nil,
                        moodScore: entry.mood?.score,
                        state: appState.promptState,
                        excludingID: prompt.id
                    )
                    if let idx = sidePrompts.firstIndex(where: { $0.id == prompt.id }),
                       !sidePrompts.contains(where: { $0.id == replacement.id }) {
                        sidePrompts[idx] = replacement
                    }
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 4) {
                            Image(systemName: prompt.category.iconName)
                                .font(.system(size: 9.5))
                                .foregroundStyle(palette.warmGold)
                            Text(prompt.category.rawValue.uppercased())
                                .font(.system(size: 9, weight: .semibold))
                                .tracking(0.5)
                                .foregroundStyle(palette.mutedText)
                            Spacer()
                            Image(systemName: "plus.circle")
                                .font(.system(size: 11))
                                .foregroundStyle(palette.accent)
                        }
                        Text(prompt.text)
                            .font(.system(size: 12, design: .serif))
                            .foregroundStyle(palette.primaryText)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(9)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(palette.surfaceBackground)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(palette.border, lineWidth: 1))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Click to insert into your entry")
            }
        }
    }

    private func habitsSection(for day: LocalDay) -> some View {
        let scheduled = appState.habits.filter { $0.isScheduled(on: day) }
        let primaryEntry = appState.entries.first(where: { $0.journalID == appState.primaryJournal.id && $0.day == day })
        let completedCount = scheduled.filter { primaryEntry?.habits[$0.id] == true }.count

        return VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("HABITS (\(completedCount)/\(scheduled.count))")
                    .font(.system(size: 10.5, weight: .semibold))
                    .tracking(0.8)
                    .foregroundStyle(palette.mutedText)
                Spacer()
                Button("Manage") {
                    appState.isHabitManagerPresented = true
                }
                .font(.system(size: 11, weight: .medium))
                .buttonStyle(.plain)
                .foregroundStyle(palette.accent)
            }

            if scheduled.isEmpty {
                Text("No habits scheduled for this day.")
                    .font(.system(size: 12))
                    .foregroundStyle(palette.mutedText)
            } else {
                ForEach(scheduled) { habit in
                    let isDone = primaryEntry?.habits[habit.id] == true
                    Button {
                        appState.toggleHabit(habitID: habit.id, on: day)
                    } label: {
                        HStack(spacing: 9) {
                            Image(systemName: isDone ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 15))
                                .foregroundStyle(isDone ? Color(hex: habit.colorHex) : palette.mutedText)
                            Text(habit.title)
                                .font(.system(size: 13))
                                .strikethrough(isDone, color: palette.mutedText)
                                .foregroundStyle(isDone ? palette.mutedText : palette.primaryText)
                            Spacer()
                            if let time = habit.formattedReminderTime {
                                Text(time)
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundStyle(palette.mutedText)
                            }
                        }
                        .padding(.vertical, 3)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func moodAndPropertiesSection(for entry: JournalEntry) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("MOOD & DAILY CHECK-IN")
                .font(.system(size: 10.5, weight: .semibold))
                .tracking(0.8)
                .foregroundStyle(palette.mutedText)

            HStack(spacing: 6) {
                ForEach(1...5, id: \.self) { score in
                    let m = MoodCheckIn(score: score)
                    let active = entry.mood?.score == score
                    Button {
                        appState.setMood(score: score)
                    } label: {
                        VStack(spacing: 2) {
                            Text(m.emoji).font(.system(size: 16))
                            Text("\(score)")
                                .font(.system(size: 10, weight: active ? .bold : .regular))
                                .foregroundStyle(active ? palette.accent : palette.mutedText)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .background(active ? palette.accent.opacity(0.15) : palette.surfaceBackground)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(active ? palette.accent : palette.border, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }

            // Emotion Tags
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 72), spacing: 5)], alignment: .leading, spacing: 5) {
                ForEach(MoodCheckIn.defaultEmotionLabels, id: \.self) { label in
                    let selected = entry.mood?.labels.contains(label) == true
                    Button {
                        appState.toggleMoodLabel(label)
                    } label: {
                        Text(label)
                            .font(.system(size: 11))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(selected ? palette.accent.opacity(0.16) : palette.surfaceBackground)
                            .foregroundStyle(selected ? palette.accent : palette.secondaryText)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }

            // Custom Daily Properties (e.g., energy, sleep_hours)
            ForEach(appState.settings.customPropertyKeys, id: \.self) { propKey in
                HStack {
                    Text(propKey.replacingOccurrences(of: "_", with: " ").capitalized)
                        .font(.system(size: 12))
                        .foregroundStyle(palette.secondaryText)
                    Spacer()
                    TextField(
                        "—",
                        value: Binding(
                            get: { entry.properties[propKey] },
                            set: { appState.setDailyProperty(key: propKey, value: $0) }
                        ),
                        format: .number
                    )
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 68)
                    .multilineTextAlignment(.trailing)
                }
            }
        }
    }

    private func todaysContextSection(for day: LocalDay) -> some View {
        let hasAppleCalendar = appState.contextService.calendarAuthorizationStatus() == .fullAccess
        let hasGoogleCalendar = !appState.settings.googleCalendarFeeds.filter(\.isEnabled).isEmpty

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("DAY'S CONTEXT")
                    .font(.system(size: 10.5, weight: .semibold))
                    .tracking(0.8)
                    .foregroundStyle(palette.mutedText)
                Spacer()
                if appState.isLoadingCalendars {
                    ProgressView().scaleEffect(0.55)
                }
                Button {
                    appState.refreshContextForSelectedEntry(forceRefreshGoogle: true)
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11))
                        .foregroundStyle(palette.mutedText)
                }
                .buttonStyle(.plain)
                .help("Refresh Apple & Google Calendar events and photos")
            }

            // Combined Apple + Google Calendar Events
            if hasAppleCalendar || hasGoogleCalendar {
                if appState.contextEvents.isEmpty && !appState.isLoadingCalendars {
                    Text("No calendar events on \(day.isoString).")
                        .font(.system(size: 11.5))
                        .foregroundStyle(palette.mutedText)
                } else {
                    VStack(alignment: .leading, spacing: 5) {
                        ForEach(appState.contextEvents) { event in
                            Button {
                                appState.appendTextToSelectedEntry(event.markdownLine)
                            } label: {
                                HStack(spacing: 6) {
                                    Circle()
                                        .fill(Color(hex: event.colorHex))
                                        .frame(width: 6, height: 6)
                                    Text(event.timeLabel)
                                        .font(.system(size: 10.5, design: .monospaced))
                                        .foregroundStyle(palette.accent)
                                    Text(event.title)
                                        .font(.system(size: 12))
                                        .foregroundStyle(palette.primaryText)
                                        .lineLimit(1)
                                    Spacer()
                                    Image(systemName: "plus.circle")
                                        .font(.system(size: 11))
                                        .foregroundStyle(palette.mutedText)
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                                .background(palette.surfaceBackground)
                                .clipShape(RoundedRectangle(cornerRadius: 7))
                            }
                            .buttonStyle(.plain)
                            .help("\(event.calendarName) — Click to insert into entry")
                        }
                    }
                }
            }

            // Calendar Connection Buttons (Apple Calendar + Direct Google Calendar)
            VStack(spacing: 6) {
                if !hasAppleCalendar {
                    Button {
                        if !appState.contextService.hasCalendarPrivacyKey {
                            appState.showToast("Rebuild via XcodeGen (Yomani.app) so macOS Calendar permissions are embedded.")
                            return
                        }
                        Task {
                            if await appState.contextService.requestCalendarAccess() {
                                appState.refreshContextForSelectedEntry()
                            } else {
                                appState.showToast("Enable Calendar access for Yomani in System Settings → Privacy & Security.")
                            }
                        }
                    } label: {
                        Label("Connect Apple Calendar", systemImage: "calendar.badge.plus")
                            .font(.system(size: 12))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 5)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                Button {
                    appState.isGoogleCalendarSheetPresented = true
                } label: {
                    Label(
                        hasGoogleCalendar ? "Manage Google Calendars (\(appState.settings.googleCalendarFeeds.count))" : "Connect Google Calendar",
                        systemImage: "globe"
                    )
                    .font(.system(size: 12))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 5)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            // Photos Taken on Selected Date
            let photoAuth = appState.contextService.photosAuthorizationStatus()
            if photoAuth == .authorized || photoAuth == .limited {
                if appState.isLoadingContext {
                    HStack(spacing: 6) {
                        ProgressView().scaleEffect(0.65)
                        Text("Loading photos from this day…")
                            .font(.system(size: 11))
                            .foregroundStyle(palette.mutedText)
                    }
                } else if !appState.contextPhotos.isEmpty {
                    Text("PHOTOS FROM THIS DAY (\(appState.contextPhotos.count))")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(palette.mutedText)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(appState.contextPhotos) { photo in
                                Button {
                                    appState.insertContextPhoto(photo)
                                } label: {
                                    Image(nsImage: photo.thumbnail)
                                        .resizable()
                                        .scaledToFill()
                                        .frame(width: 64, height: 64)
                                        .clipShape(RoundedRectangle(cornerRadius: 7))
                                        .overlay(
                                            Image(systemName: "plus.circle.fill")
                                                .font(.system(size: 14))
                                                .foregroundStyle(.white)
                                                .shadow(radius: 2)
                                                .padding(3),
                                            alignment: .bottomTrailing
                                        )
                                }
                                .buttonStyle(.plain)
                                .help("Copy photo into vault and insert into entry")
                            }
                        }
                    }
                } else {
                    Text("No photos taken on \(day.isoString).")
                        .font(.system(size: 11.5))
                        .foregroundStyle(palette.mutedText)
                }
            } else {
                Button {
                    if !appState.contextService.hasPhotosPrivacyKey {
                        appState.showToast("Rebuild via XcodeGen (Yomani.app) so macOS Photos permissions are embedded.")
                        return
                    }
                    Task {
                        if await appState.contextService.requestPhotosAccess() {
                            appState.refreshContextForSelectedEntry()
                        } else {
                            appState.showToast("Enable Photos access for Yomani in System Settings → Privacy & Security.")
                        }
                    }
                } label: {
                    Label("Connect Apple Photos", systemImage: "photo.badge.plus")
                        .font(.system(size: 12))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
    }

    private func metadataSection(for entry: JournalEntry) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("PLACE & METADATA")
                    .font(.system(size: 10.5, weight: .semibold))
                    .tracking(0.8)
                    .foregroundStyle(palette.mutedText)
                Spacer()
                Button("Set Place") {
                    placeQuery = entry.location?.name ?? ""
                    placeResults = []
                    isEditingPlace = true
                }
                .font(.system(size: 11))
                .buttonStyle(.plain)
                .foregroundStyle(palette.accent)
                .popover(isPresented: $isEditingPlace) {
                    placePickerPopover
                }

                Button("Refresh") {
                    Task { await appState.captureMetadataForEntry(entryID: entry.id) }
                }
                .font(.system(size: 11))
                .buttonStyle(.plain)
                .foregroundStyle(palette.mutedText)
            }

            if let loc = entry.location {
                VStack(alignment: .leading, spacing: 6) {
                    // Embedded Interactive Google Maps Mini Preview
                    GoogleMapsWebView(location: loc, zoom: 14)
                        .frame(height: 132)
                        .clipShape(RoundedRectangle(cornerRadius: 9))
                        .overlay(RoundedRectangle(cornerRadius: 9).stroke(palette.border, lineWidth: 1))

                    HStack(spacing: 5) {
                        Image(systemName: "mappin.and.ellipse")
                            .font(.system(size: 11))
                            .foregroundStyle(palette.accent)
                        Text(loc.name)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(palette.primaryText)
                            .lineLimit(2)
                    }

                    HStack(spacing: 6) {
                        Button {
                            appState.openLocationOnMap(entryID: entry.id)
                        } label: {
                            Label("Full Map", systemImage: "map")
                                .font(.system(size: 11))
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        if let url = LocationMetadataService.googleMapsURL(for: loc) {
                            Button {
                                NSWorkspace.shared.open(url)
                            } label: {
                                Label("Google Maps", systemImage: "arrow.up.right.square")
                                    .font(.system(size: 11))
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }
                }
            } else {
                Button {
                    placeQuery = ""
                    placeResults = []
                    isEditingPlace = true
                } label: {
                    Label("Add Place on Map", systemImage: "mappin.and.ellipse")
                        .font(.system(size: 12))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            if let weather = entry.weather {
                Label(
                    "\(weather.condition), \(weather.formattedTemperature(useFahrenheit: appState.settings.useFahrenheit))",
                    systemImage: weather.symbol
                )
                .font(.system(size: 12))
                .foregroundStyle(palette.secondaryText)
            }
            if let music = entry.music {
                Label("\(music.title) — \(music.artist)", systemImage: "music.note")
                    .font(.system(size: 12))
                    .foregroundStyle(palette.secondaryText)
            } else {
                Button {
                    appState.captureNowPlayingManually()
                } label: {
                    Label("Attach Currently Playing Track", systemImage: "music.note.list")
                        .font(.system(size: 11.5))
                }
                .buttonStyle(.link)
            }

            Text(entry.relativePath)
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(palette.mutedText)
                .lineLimit(2)
        }
    }

    private var placePickerPopover: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Set Entry Place")
                .font(.headline)
            HStack(spacing: 6) {
                TextField("Search city, cafe, neighborhood…", text: $placeQuery)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit {
                        Task { await runPlaceSearch() }
                    }
                Button("Search") {
                    Task { await runPlaceSearch() }
                }
                .buttonStyle(.borderedProminent)
                .disabled(placeQuery.trimmingCharacters(in: .whitespaces).isEmpty || isSearchingPlaces)
            }

            if isSearchingPlaces {
                ProgressView().scaleEffect(0.7)
            } else if !placeResults.isEmpty {
                ScrollView {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(placeResults, id: \.self) { loc in
                            Button {
                                appState.setSelectedEntryLocation(loc)
                                isEditingPlace = false
                            } label: {
                                HStack {
                                    Image(systemName: "mappin.circle.fill")
                                        .foregroundStyle(palette.accent)
                                    Text(loc.name)
                                        .font(.system(size: 12.5))
                                        .lineLimit(2)
                                    Spacer()
                                }
                                .padding(6)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(maxHeight: 190)
            }

            if appState.selectedEntry?.location != nil {
                Divider()
                Button("Remove Location", role: .destructive) {
                    appState.setSelectedEntryLocation(nil)
                    isEditingPlace = false
                }
                .font(.caption)
            }
        }
        .padding(14)
        .frame(width: 300)
    }

    private func runPlaceSearch() async {
        isSearchingPlaces = true
        placeResults = await appState.locationService.searchPlaces(query: placeQuery)
        isSearchingPlaces = false
    }
}
