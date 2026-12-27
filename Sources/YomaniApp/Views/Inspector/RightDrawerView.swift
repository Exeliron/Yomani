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
    @State private var showAllFeelings: Bool = false

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if let entry = appState.selectedEntry {
                    // 1. Primary-Journal Habits Checklist
                    habitsSection(for: entry.day)

                    // 2. Mood & Custom Daily Properties (Primary Journal)
                    if entry.journalID == appState.primaryJournal.id {
                        moodAndPropertiesSection(for: entry)
                    }

                    // 3. Today's Context (EventKit Calendar + PhotoKit Daily Photos)
                    todaysContextSection(for: entry.day)

                    // 4. Entry Context Metadata
                    metadataSection(for: entry)
                }
            }
            .padding(16)
        }
        .background(palette.sidebarBackground)
    }

    private func habitsSection(for day: LocalDay) -> some View {
        let scheduled = appState.habits.filter { $0.isScheduled(on: day) }
        let primaryEntry = appState.entries.first(where: { $0.journalID == appState.primaryJournal.id && $0.day == day })
        let completedCount = scheduled.filter { primaryEntry?.habits[$0.id] == true }.count

        return VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("HABITS · \(completedCount)/\(scheduled.count)")
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(1.0)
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
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func moodAndPropertiesSection(for entry: JournalEntry) -> some View {
        let selectedLabels = entry.mood?.labels ?? []

        return VStack(alignment: .leading, spacing: 11) {
            HStack {
                Text("CHECK-IN")
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(1.0)
                    .foregroundStyle(palette.mutedText)
                Spacer()
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        showAllFeelings.toggle()
                    }
                } label: {
                    HStack(spacing: 3) {
                        Text(showAllFeelings ? "Hide feelings" : "Feelings")
                        Image(systemName: showAllFeelings ? "chevron.up" : "chevron.down")
                            .font(.system(size: 9, weight: .semibold))
                    }
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(palette.mutedText)
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 6) {
                ForEach(1...5, id: \.self) { score in
                    let m = MoodCheckIn(score: score)
                    let active = entry.mood?.score == score
                    Button {
                        appState.setMood(score: score)
                    } label: {
                        Text(m.emoji)
                            .font(.system(size: 16))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                            .background(active ? palette.accent.opacity(0.16) : palette.surfaceBackground)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                            .opacity(entry.mood == nil || active ? 1.0 : 0.5)
                    }
                    .buttonStyle(.plain)
                    .help(m.title)
                }
            }

            // Show selected emotion chips cleanly, or full picker when expanded
            if showAllFeelings || !selectedLabels.isEmpty {
                let labelsToShow = showAllFeelings ? MoodCheckIn.defaultEmotionLabels : selectedLabels
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 72), spacing: 5)], alignment: .leading, spacing: 5) {
                    ForEach(labelsToShow, id: \.self) { label in
                        let selected = selectedLabels.contains(label)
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
                    .frame(width: 64)
                    .multilineTextAlignment(.trailing)
                }
            }
        }
    }

    private func todaysContextSection(for day: LocalDay) -> some View {
        let showCalendars = appState.settings.showCalendarContext
        let showPhotos = appState.settings.showPhotosContext
        let hasAppleCalendar = showCalendars && appState.contextService.calendarAuthorizationStatus() == .fullAccess
        let hasGoogleCalendar = showCalendars && !appState.settings.googleCalendarFeeds.filter(\.isEnabled).isEmpty
        let photoAuth = appState.contextService.photosAuthorizationStatus()
        let hasPhotos = showPhotos && (photoAuth == .authorized || photoAuth == .limited)
        let hasAnyContextSource = hasAppleCalendar || hasGoogleCalendar || hasPhotos

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("DAY'S CONTEXT")
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(1.0)
                    .foregroundStyle(palette.mutedText)
                Spacer()
                if appState.isLoadingCalendars || appState.isLoadingContext {
                    ProgressView().scaleEffect(0.55)
                }
                Menu {
                    if showCalendars && !hasAppleCalendar {
                        Button("Connect Apple Calendar") {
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
                        }
                    }
                    if showCalendars {
                        Button(hasGoogleCalendar ? "Manage Google Calendars…" : "Connect Google Calendar…") {
                            appState.isGoogleCalendarSheetPresented = true
                        }
                    }
                    if showPhotos && !hasPhotos {
                        Button("Connect Apple Photos") {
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
                        }
                    }
                    if hasAnyContextSource {
                        Divider()
                        Button("Refresh Context") {
                            appState.refreshContextForSelectedEntry(forceRefreshGoogle: true)
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.system(size: 12))
                        .foregroundStyle(palette.mutedText)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("Connect or refresh Calendar & Photos")
            }

            if !showCalendars && !showPhotos {
                Text("Calendar and Photos context are turned off in Settings → General.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(palette.mutedText)
                    .fixedSize(horizontal: false, vertical: true)
            } else if !hasAnyContextSource {
                Text("Connect Calendar or Photos from the menu above to pull events and photos into your entries.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(palette.mutedText)
                    .fixedSize(horizontal: false, vertical: true)
            }

            // Combined Apple + Google Calendar Events
            if showCalendars && (hasAppleCalendar || hasGoogleCalendar) {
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
                                    Image(systemName: "plus")
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(palette.mutedText)
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                                .background(palette.surfaceBackground)
                                .clipShape(RoundedRectangle(cornerRadius: 7))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .help("\(event.calendarName) — Click to insert into entry")
                        }
                    }
                }
            }

            // Photos Taken on Selected Date
            if showPhotos && hasPhotos && !appState.contextPhotos.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(appState.contextPhotos) { photo in
                            Button {
                                appState.insertContextPhoto(photo)
                            } label: {
                                Image(nsImage: photo.thumbnail)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 60, height: 60)
                                    .clipShape(RoundedRectangle(cornerRadius: 7))
                                    .overlay(
                                        Image(systemName: "plus.circle.fill")
                                            .font(.system(size: 13))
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
            }
        }
    }

    private func metadataSection(for entry: JournalEntry) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Text("PLACE & DETAILS")
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(1.0)
                    .foregroundStyle(palette.mutedText)
                Spacer()
                Button(entry.location == nil ? "Add Place" : "Change") {
                    placeQuery = entry.location?.name ?? ""
                    placeResults = []
                    isEditingPlace = true
                }
                .font(.system(size: 11, weight: .medium))
                .buttonStyle(.plain)
                .foregroundStyle(palette.accent)
                .popover(isPresented: $isEditingPlace) {
                    placePickerPopover
                }

                Button {
                    Task { await appState.captureMetadataForEntry(entryID: entry.id, forceRefresh: true) }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 10.5))
                        .foregroundStyle(palette.mutedText)
                }
                .buttonStyle(.plain)
                .help("Refresh location & weather")
            }

            if let loc = entry.location {
                VStack(alignment: .leading, spacing: 7) {
                    GoogleMapsWebView(location: loc, zoom: 14)
                        .frame(height: 124)
                        .clipShape(RoundedRectangle(cornerRadius: 9))

                    HStack(spacing: 6) {
                        Image(systemName: "mappin.and.ellipse")
                            .font(.system(size: 11))
                            .foregroundStyle(palette.accent)
                        Text(loc.name)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(palette.primaryText)
                            .lineLimit(2)
                        Spacer()
                        Button {
                            appState.openLocationOnMap(entryID: entry.id)
                        } label: {
                            Image(systemName: "map")
                                .font(.system(size: 11))
                                .foregroundStyle(palette.mutedText)
                        }
                        .buttonStyle(.plain)
                        .help("Open in full map")

                        if let url = LocationMetadataService.googleMapsURL(for: loc) {
                            Button {
                                NSWorkspace.shared.open(url)
                            } label: {
                                Image(systemName: "arrow.up.right.square")
                                    .font(.system(size: 11))
                                    .foregroundStyle(palette.mutedText)
                            }
                            .buttonStyle(.plain)
                            .help("Open in Google Maps")
                        }
                    }
                }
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
                    Label("Attach Now Playing", systemImage: "music.note")
                        .font(.system(size: 11.5))
                        .foregroundStyle(palette.mutedText)
                }
                .buttonStyle(.plain)
            }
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
