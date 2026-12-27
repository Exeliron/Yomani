import XCTest
@testable import YomaniCore

final class YomaniCoreTests: XCTestCase {
    func testFrontmatterCodecRoundTripPreservesAllFieldsAndExtraKeys() {
        let day = LocalDay(year: 2026, month: 12, day: 21)
        let original = JournalEntry(
            day: day,
            journalID: "personal",
            title: "Quiet Winter Morning — בוקר שקט",
            body: """
            ### 07:42
            Started the morning early before the house woke up.

            הבוקר התחיל בשקט נפלא עם כוס קפה חם.
            """,
            starred: true,
            pinned: true,
            tags: ["reflection", "winter"],
            mood: MoodCheckIn(score: 4, labels: ["calm", "grateful"]),
            wordGoal: 750,
            habits: ["meditate": true, "exercise": false],
            properties: ["sleep_hours": 7.5],
            location: EntryLocation(name: "Tel Aviv, Israel", place: "Home", latitude: 32.0853, longitude: 34.7818),
            weather: EntryWeather(condition: "Clear", symbol: "sun.max.fill", tempC: 19.4),
            music: EntryMusic(title: "Experience", artist: "Ludovico Einaudi"),
            promptUsed: EntryPromptUsed(id: "stoic-001", text: "Separate worries into two columns."),
            saturdayReviewCompleted: true,
            extraFrontmatter: ["obsidian_custom": "\"preserved\""],
            relativePath: "Personal/2026/12/2026-12-21.md"
        )

        let serialized = FrontmatterCodec.serialize(original)
        let parsed = FrontmatterCodec.parse(
            markdown: serialized,
            fallbackDay: day,
            fallbackJournalID: "personal",
            relativePath: original.relativePath
        )

        XCTAssertEqual(parsed.id, original.id)
        XCTAssertEqual(parsed.day, original.day)
        XCTAssertEqual(parsed.title, original.title)
        XCTAssertEqual(parsed.starred, true)
        XCTAssertEqual(parsed.pinned, true)
        XCTAssertEqual(Set(parsed.tags), Set(original.tags))
        XCTAssertEqual(parsed.mood?.score, 4)
        XCTAssertEqual(parsed.habits["meditate"], true)
        XCTAssertEqual(parsed.habits["exercise"], false)
        XCTAssertEqual(parsed.properties["sleep_hours"], 7.5)
        XCTAssertEqual(parsed.location?.name, "Tel Aviv, Israel")
        XCTAssertEqual(parsed.weather?.condition, "Clear")
        XCTAssertEqual(parsed.music?.artist, "Ludovico Einaudi")
        XCTAssertEqual(parsed.saturdayReviewCompleted, true)
        XCTAssertEqual(parsed.extraFrontmatter["obsidian_custom"], "\"preserved\"")
        XCTAssertEqual(parsed.body, original.body)
    }

    func testMixedHebrewAndEnglishWordCountExcludesTimestampsAndImages() {
        let md = """
        ### 07:42
        Hello world today
        שלום עולם יפה מאוד
        ![](../../../media/2026/12/2026-12-21_abc.jpg)
        """
        // 3 English words + 4 Hebrew words = 7 words
        XCTAssertEqual(WordCountEngine.countWords(in: md), 7)
    }

    func testThreeSteppingStonesAndBookMilestones() {
        XCTAssertEqual(WordCountEngine.progress(wordCount: 100, goal: 750).steppingStone, .starting)
        XCTAssertEqual(WordCountEngine.progress(wordCount: 250, goal: 750).steppingStone, .warmUp)
        XCTAssertEqual(WordCountEngine.progress(wordCount: 500, goal: 750).steppingStone, .inFlow)
        XCTAssertEqual(WordCountEngine.progress(wordCount: 750, goal: 750).steppingStone, .complete)

        let e1 = JournalEntry(day: LocalDay(year: 2026, month: 1, day: 1), journalID: "personal", wordCount: 55_000)
        let status = WordCountEngine.bookMilestoneStatus(entries: [e1], currentYear: 2026)
        XCTAssertEqual(status.unlocked.map(\.id), ["essay", "letter", "chapbook", "short_story", "novelette", "novella"])
        XCTAssertEqual(status.nextMilestone?.id, "full_novel")
    }

    func testLateNightCutoffKeepsLogicalDayOnPreviousEvening() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        var comps = DateComponents(year: 2026, month: 12, day: 21, hour: 1, minute: 30)
        let earlyMorning = cal.date(from: comps)!
        let logical = LocalDay.logicalToday(now: earlyMorning, cutoffHour: 3, calendar: cal)
        XCTAssertEqual(logical, LocalDay(year: 2026, month: 12, day: 20))

        comps.hour = 7
        let normalMorning = cal.date(from: comps)!
        let logicalNormal = LocalDay.logicalToday(now: normalMorning, cutoffHour: 3, calendar: cal)
        XCTAssertEqual(logicalNormal, LocalDay(year: 2026, month: 12, day: 21))
    }

    func testForgivingStreakAndSaturdayReviewDigest() {
        let saturday = LocalDay(year: 2026, month: 12, day: 26) // Saturday
        let habits = HabitDefinition.starterHabits
        let entries: [JournalEntry] = [
            JournalEntry(day: saturday.adding(days: -6), journalID: "personal", wordCount: 800, wordGoalMet: true, habits: ["meditate": true]),
            JournalEntry(day: saturday.adding(days: -5), journalID: "personal", wordCount: 780, wordGoalMet: true, habits: ["meditate": true]),
            // 1 rest day skipped (-4)
            JournalEntry(day: saturday.adding(days: -3), journalID: "personal", starred: true, mood: MoodCheckIn(score: 5), wordCount: 900, wordGoalMet: true, habits: ["meditate": true]),
            JournalEntry(day: saturday, journalID: "personal", mood: MoodCheckIn(score: 4), wordCount: 760, wordGoalMet: true, habits: ["meditate": true])
        ]

        let digest = SaturdayReviewEngine.buildDigest(
            reviewDay: saturday,
            primaryEntries: entries,
            habits: habits,
            mediaResolver: { _, _ in nil }
        )
        XCTAssertEqual(digest.weekStart, saturday.adding(days: -6))
        XCTAssertEqual(digest.weekEnd, saturday)
        XCTAssertEqual(digest.daysWritten, 4)
        XCTAssertEqual(digest.goalDaysHit, 4)
        XCTAssertEqual(digest.starredHighlights.count, 1)
        XCTAssertEqual(digest.totalWords, 3240)
    }

    func testCuratedPromptBankLoadsAndCoversAllCategoriesAndEfforts() {
        let engine = PromptAndTemplateEngine()
        XCTAssertGreaterThanOrEqual(engine.builtInPrompts.count, 150)
        let uniqueIDs = Set(engine.builtInPrompts.map(\.id))
        XCTAssertEqual(uniqueIDs.count, engine.builtInPrompts.count)
        let categories = Set(engine.builtInPrompts.map(\.category))
        XCTAssertEqual(categories.count, PromptCategory.allCases.count)
        XCTAssertTrue(engine.builtInPrompts.contains { $0.effort == .low })
        XCTAssertTrue(engine.builtInPrompts.contains { $0.format == .stem })
        XCTAssertTrue(engine.builtInPrompts.contains { $0.format == .list })
        XCTAssertTrue(engine.builtInPrompts.contains { $0.format == .split })
    }

    func testContextAwarePromptSelectionAndTomorrowOpener() throws {
        let engine = PromptAndTemplateEngine()
        let state = PromptUserState()
        let weekday = LocalDay(year: 2026, month: 12, day: 22) // Tuesday

        let morningPick = engine.promptOfTheDay(for: weekday, state: state, hour: 8)
        XCTAssertTrue(morningPick.timeWindows.contains(.morning))

        let eveningPick = engine.promptOfTheDay(for: weekday, state: state, hour: 21)
        XCTAssertTrue(eveningPick.timeWindows.contains(.evening))

        let lowMoodPick = engine.promptOfTheDay(for: weekday, state: state, hour: 9, moodScore: 1)
        XCTAssertTrue(lowMoodPick.matchesMood(1))

        let stem = DiaryPrompt(id: "s1", category: .quickStarts, text: "I remember…", effort: .low, format: .stem)
        XCTAssertEqual(stem.renderedInsertionMarkdown(), "I remember ")

        let opener = PromptAndTemplateEngine.extractTomorrowOpener(from: """
        ### 21:15 — Evening Check-In
        Good walk after dinner.

        **Tomorrow:** Finish the onboarding screen before noon.
        """)
        XCTAssertEqual(opener, "Finish the onboarding screen before noon.")

        // Backwards compatibility for legacy custom prompts
        let legacyJSON = #"{"id":"custom-1","category":"Deep Self-Reflection","text":"Old custom","isCustom":true}"#
        let decoded = try JSONDecoder().decode(DiaryPrompt.self, from: Data(legacyJSON.utf8))
        XCTAssertEqual(decoded.category, .blindSpots)
        XCTAssertEqual(decoded.effort, .medium)
        XCTAssertEqual(decoded.format, .question)
    }

    func testSQLiteFTS5Search() throws {
        let tempDB = FileManager.default.temporaryDirectory
            .appendingPathComponent("yomani_test_\(UUID().uuidString).sqlite")
        defer { try? FileManager.default.removeItem(at: tempDB) }

        let store = try SQLiteIndexStore(databaseURL: tempDB)
        let entry = JournalEntry(
            day: LocalDay(year: 2026, month: 12, day: 21),
            journalID: "personal",
            title: "Tel Aviv Sea Walk",
            body: "Walked along the boardwalk at sunset listening to Ludovico Einaudi.",
            tags: ["sea", "calm"]
        )
        store.upsert(entry)
        let hits = store.search(query: "boardwalk sunset")
        XCTAssertEqual(hits.count, 1)
        XCTAssertEqual(hits.first?.id, entry.id)
    }

    func testGoogleCalendarICSParsingAndRecurrence() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Jerusalem")!

        let sampleICS = """
        BEGIN:VCALENDAR
        VERSION:2.0
        BEGIN:VEVENT
        UID:all-day-1
        DTSTART;VALUE=DATE:20261222
        SUMMARY:Hanukkah Candle Lighting
        END:VEVENT
        BEGIN:VEVENT
        UID:recurring-standup
        DTSTART;TZID=Asia/Jerusalem:20261201T100000
        RRULE:FREQ=WEEKLY;BYDAY=TU,TH
        EXDATE;TZID=Asia/Jerusalem:20261224T100000
        SUMMARY:Product Sync\\, Team
         Morning
        END:VEVENT
        BEGIN:VEVENT
        UID:cancelled-1
        DTSTART;TZID=Asia/Jerusalem:20261222T150000
        STATUS:CANCELLED
        SUMMARY:Cancelled Meeting
        END:VEVENT
        END:VCALENDAR
        """

        // Dec 22, 2026 is Tuesday -> should match all-day event + recurring TU/TH standup, exclude cancelled.
        let tuesday = LocalDay(year: 2026, month: 12, day: 22)
        let tuesdayEvents = GoogleCalendarService.events(fromICS: sampleICS, on: tuesday, calendar: cal)
        XCTAssertEqual(tuesdayEvents.count, 2)
        XCTAssertTrue(tuesdayEvents[0].isAllDay)
        XCTAssertEqual(tuesdayEvents[0].title, "Hanukkah Candle Lighting")
        XCTAssertEqual(tuesdayEvents[1].title, "Product Sync, TeamMorning")

        // Dec 24, 2026 is Thursday, but excluded via EXDATE -> should have 0 events.
        let thursdayExcluded = LocalDay(year: 2026, month: 12, day: 24)
        let thursdayEvents = GoogleCalendarService.events(fromICS: sampleICS, on: thursdayExcluded, calendar: cal)
        XCTAssertEqual(thursdayEvents.count, 0)
    }

    func testAppUpdaterVersionComparisonAndReleaseParsing() throws {
        XCTAssertTrue(AppUpdaterService.isVersion("v1.0.12", newerThan: "1.0.3"))
        XCTAssertTrue(AppUpdaterService.isVersion("1.1.0", newerThan: "1.0.9"))
        XCTAssertFalse(AppUpdaterService.isVersion("v1.0.5", newerThan: "1.0.5"))
        XCTAssertFalse(AppUpdaterService.isVersion("1.0.4", newerThan: "1.0.5"))

        let json = """
        {
          "tag_name": "v1.0.8",
          "name": "Yomani v1.0.8",
          "body": "Added in-app self-updater and Google Calendar support.",
          "html_url": "https://github.com/Exeliron/Yomani/releases/tag/v1.0.8",
          "published_at": "2026-12-22T07:50:00Z",
          "assets": [
            {
              "name": "Yomani-macOS.zip",
              "size": 4521000,
              "url": "https://api.github.com/repos/Exeliron/Yomani/releases/assets/12345",
              "browser_download_url": "https://github.com/Exeliron/Yomani/releases/download/v1.0.8/Yomani-macOS.zip"
            }
          ]
        }
        """
        let release = try AppUpdaterService.parseReleaseJSON(Data(json.utf8))
        XCTAssertEqual(release.tagName, "v1.0.8")
        XCTAssertEqual(release.versionString, "1.0.8")
        XCTAssertEqual(release.assetAPIURL.absoluteString, "https://api.github.com/repos/Exeliron/Yomani/releases/assets/12345")
    }

    func testNextLogicalDayBoundaryRespectsCutoffHour() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!

        // 2026-12-22 22:00 UTC with 3 AM cutoff -> next boundary is 2026-12-23 03:00:01 UTC.
        let evening = cal.date(from: DateComponents(year: 2026, month: 12, day: 22, hour: 22, minute: 0))!
        let eveningBoundary = LocalDay.nextLogicalDayBoundary(after: evening, cutoffHour: 3, calendar: cal)
        XCTAssertEqual(LocalDay.logicalToday(now: evening, cutoffHour: 3, calendar: cal), LocalDay(year: 2026, month: 12, day: 22))
        XCTAssertEqual(LocalDay.logicalToday(now: eveningBoundary, cutoffHour: 3, calendar: cal), LocalDay(year: 2026, month: 12, day: 23))
        XCTAssertEqual(cal.component(.hour, from: eveningBoundary), 3)

        // 2026-12-23 01:30 UTC (still logical Dec 22) -> next boundary is still 2026-12-23 03:00:01 UTC.
        let lateNight = cal.date(from: DateComponents(year: 2026, month: 12, day: 23, hour: 1, minute: 30))!
        let lateNightBoundary = LocalDay.nextLogicalDayBoundary(after: lateNight, cutoffHour: 3, calendar: cal)
        XCTAssertEqual(LocalDay.logicalToday(now: lateNight, cutoffHour: 3, calendar: cal), LocalDay(year: 2026, month: 12, day: 22))
        XCTAssertEqual(LocalDay.logicalToday(now: lateNightBoundary, cutoffHour: 3, calendar: cal), LocalDay(year: 2026, month: 12, day: 23))

        // 2026-12-23 09:00 UTC -> next boundary is 2026-12-24 03:00:01 UTC.
        let morning = cal.date(from: DateComponents(year: 2026, month: 12, day: 23, hour: 9, minute: 0))!
        let morningBoundary = LocalDay.nextLogicalDayBoundary(after: morning, cutoffHour: 3, calendar: cal)
        XCTAssertEqual(LocalDay.logicalToday(now: morning, cutoffHour: 3, calendar: cal), LocalDay(year: 2026, month: 12, day: 23))
        XCTAssertEqual(LocalDay.logicalToday(now: morningBoundary, cutoffHour: 3, calendar: cal), LocalDay(year: 2026, month: 12, day: 24))
    }

    func testSealPageFrontmatterRoundTrip() {
        let day = LocalDay(year: 2026, month: 12, day: 24)
        let sealedDate = ISO8601DateFormatter().date(from: "2026-12-24T21:15:00Z")!
        let note = "You kept circling back to stillness today.\nThe noise faded once you named what actually mattered."
        let entry = JournalEntry(
            day: day,
            journalID: "personal",
            title: "Winter Evening",
            body: "A quiet evening reflection with enough words to seal.",
            sealedAt: sealedDate,
            mirrorNote: note,
            relativePath: "Personal/2026/12/2026-12-24.md"
        )

        let serialized = FrontmatterCodec.serialize(entry)
        XCTAssertTrue(serialized.contains("sealed_at:"))
        XCTAssertTrue(serialized.contains("mirror_note:"))

        let parsed = FrontmatterCodec.parse(
            markdown: serialized,
            fallbackDay: day,
            fallbackJournalID: "personal",
            relativePath: entry.relativePath
        )
        XCTAssertEqual(parsed.sealedAt, sealedDate)
        XCTAssertEqual(parsed.mirrorNote, note)
    }

    func testLivingBookshelfBoundVolumesGroupingAndGoldBand() {
        let entries: [JournalEntry] = [
            JournalEntry(day: LocalDay(year: 2026, month: 10, day: 2), journalID: "personal", tags: ["focus", "coffee"], mood: MoodCheckIn(score: 4), wordCount: 800, wordGoalMet: true),
            JournalEntry(day: LocalDay(year: 2026, month: 10, day: 5), journalID: "personal", tags: ["focus"], mood: MoodCheckIn(score: 5), wordCount: 10_200, wordGoalMet: true),
            JournalEntry(day: LocalDay(year: 2026, month: 11, day: 3), journalID: "personal", tags: ["travel"], mood: MoodCheckIn(score: 2), wordCount: 400, wordGoalMet: false)
        ]

        let volumes = WordCountEngine.buildBoundVolumes(entries: entries)
        XCTAssertEqual(volumes.count, 2)
        XCTAssertEqual(volumes[0].id, "2026-10")
        XCTAssertEqual(volumes[0].totalWords, 11_000)
        XCTAssertEqual(volumes[0].entryCount, 2)
        XCTAssertTrue(volumes[0].hasGoldBand)
        XCTAssertEqual(volumes[0].topTags.first, "focus")
        XCTAssertEqual(volumes[1].id, "2026-11")
        XCTAssertFalse(volumes[1].hasGoldBand)
    }

    func testDailyWinsAndCraftMarksEvaluation() {
        let day = LocalDay(year: 2026, month: 12, day: 24)
        let entry = JournalEntry(
            day: day,
            journalID: "personal",
            title: "Mixed Entry — רשימה",
            body: """
            ### 08:00
            Morning thoughts in English.
            ### 13:15
            מחשבות בעברית באמצע היום.
            ### 21:40
            Evening wrap-up.
            ![](../../../media/2026/12/photo.jpg)
            """,
            mood: MoodCheckIn(score: 2),
            wordCount: 800,
            wordGoal: 750,
            wordGoalMet: true,
            saturdayReviewCompleted: true,
            sealedAt: Date()
        )

        let wins = CraftMarksEngine.dailyWins(for: entry)
        XCTAssertEqual(Set(wins), Set([.fullPage, .honestCheckIn, .memoryAnchor, .weeklySynthesis]))

        var flowStats = FlowStats()
        flowStats.longestOpenFlowSeconds = 650 // > 10 min
        flowStats.openFlow5MinCount = 5
        flowStats.openFlow10MinCount = 1
        flowStats.bestOpenFlowWords = 520
        flowStats.totalSprintSessions = 5
        flowStats.unfilteredSessionsCount = 1

        let streaks = StreakSummary(
            currentWritingStreak: 7,
            longestWritingStreak: 7,
            currentGoalStreak: 3,
            longestGoalStreak: 3,
            totalEntries: 1,
            totalGoalDays: 1,
            averageWordCount: 800
        )
        let volumes = WordCountEngine.buildBoundVolumes(entries: [entry])
        let marks = CraftMarksEngine.evaluateAll(
            allEntries: [entry],
            primaryJournalID: "personal",
            habits: [],
            streaks: streaks,
            boundVolumes: volumes,
            flowStats: flowStats
        )

        XCTAssertEqual(marks.count, 26)
        let unlockedIDs = Set(marks.filter(\.isUnlocked).map(\.id))
        XCTAssertTrue(unlockedIDs.contains("first_page"))
        XCTAssertTrue(unlockedIDs.contains("flow_5m"))
        XCTAssertTrue(unlockedIDs.contains("flow_10m"))
        XCTAssertFalse(unlockedIDs.contains("flow_20m"))
        XCTAssertTrue(unlockedIDs.contains("flow_5m_x5"))
        XCTAssertFalse(unlockedIDs.contains("flow_5m_x10"))
        XCTAssertTrue(unlockedIDs.contains("flow_500w"))
        XCTAssertTrue(unlockedIDs.contains("sprint_x5"))
        XCTAssertTrue(unlockedIDs.contains("weathering_storm"))
        XCTAssertTrue(unlockedIDs.contains("unfiltered"))
        XCTAssertTrue(unlockedIDs.contains("wax_and_paper"))
        XCTAssertTrue(unlockedIDs.contains("bilingual_weaver"))
        XCTAssertTrue(unlockedIDs.contains("moment_keeper"))
        XCTAssertTrue(unlockedIDs.contains("seven_day_cadence"))
    }

    func testMirrorInsightEnginePrioritizesOnThisDayEcho() {
        let today = LocalDay(year: 2026, month: 12, day: 24)
        let lastYear = LocalDay(year: 2025, month: 12, day: 24)
        let taggedOlder = LocalDay(year: 2026, month: 11, day: 1)

        let current = JournalEntry(
            day: today,
            journalID: "personal",
            body: "Today felt clear and calm after a long week of building.",
            tags: ["clarity"],
            mood: MoodCheckIn(score: 4),
            wordCount: 320
        )
        let echoPastYear = JournalEntry(
            day: lastYear,
            journalID: "personal",
            title: "Last December",
            body: "One year ago I wondered whether this path would feel right, and tonight the quiet rain answered.",
            wordCount: 45
        )
        let echoTagged = JournalEntry(
            day: taggedOlder,
            journalID: "personal",
            title: "November Note",
            body: "Finding clarity in small routines made all the difference this week.",
            tags: ["clarity"],
            wordCount: 40
        )

        let milestones = WordCountEngine.bookMilestoneStatus(entries: [current, echoPastYear, echoTagged], currentYear: 2026)
        let card = MirrorInsightEngine.buildMirrorCard(
            for: current,
            allEntries: [current, echoPastYear, echoTagged],
            bookMilestones: milestones
        )

        XCTAssertEqual(card.vaultEcho?.entryID, echoPastYear.id)
        XCTAssertEqual(card.vaultEcho?.reason, "On this day 1 year ago")
        XCTAssertEqual(card.dailyWins, [.honestCheckIn])
    }

    func testAppSettingsDecodesLegacyJSONWithNewFlowDefaults() throws {
        let legacyJSON = """
        {
          "themeMode": "warmLight",
          "fontFamily": "editorialSerif",
          "fontSize": 16.5,
          "lineSpacing": 7.0,
          "maxEditorWidth": 680.0,
          "typewriterScrolling": false,
          "dailyWordGoal": 750,
          "endOfDayCutoffHour": 3,
          "forgivingRestDaysPerWeek": 1,
          "playMilestoneChime": true,
          "eveningNudgeEnabled": true,
          "eveningNudgeHour": 20,
          "eveningNudgeMinute": 30,
          "weeklyReviewWeekday": 7,
          "autoCaptureLocation": true,
          "autoCaptureWeather": true,
          "useFahrenheit": false,
          "autoCaptureMusic": false,
          "showCalendarContext": true,
          "showPhotosContext": true,
          "googleCalendarFeeds": [],
          "appLockEnabled": false,
          "autoLockTimeout": 300,
          "blurInAppSwitcher": true,
          "customPropertyKeys": ["energy", "sleep_hours"],
          "aiProvider": "claude",
          "aiModelOverride": "",
          "autoCheckForUpdates": true,
          "updateRepoSlug": "Exeliron/Yomani"
        }
        """
        let decoded = try JSONDecoder().decode(AppSettings.self, from: Data(legacyJSON.utf8))
        XCTAssertEqual(decoded.openFlowPauseSeconds, 15)
        XCTAssertEqual(decoded.flowStats.totalOpenFlowSessions, 0)
        XCTAssertEqual(decoded.flowStats.longestOpenFlowSeconds, 0)
        XCTAssertEqual(decoded.modelOverride(for: .claude), "")
    }

    func testLocalDayRejectsInvalidCalendarDates() {
        XCTAssertNil(LocalDay(isoString: "2026-02-31"))
        XCTAssertNil(LocalDay(isoString: "2026-04-31"))
        XCTAssertNil(LocalDay(isoString: "2026-02-29")) // 2026 is not a leap year
        XCTAssertNotNil(LocalDay(isoString: "2024-02-29")) // 2024 is a leap year
    }

    func testFrontmatterCodecEscapesBackslashesAndPreservesMultilineExtraYAML() {
        let day = LocalDay(year: 2026, month: 12, day: 25)
        let original = JournalEntry(
            day: day,
            journalID: "personal",
            title: #"Path C:\notes\new and "quoted""#,
            body: "Body text.",
            extraFrontmatter: [
                "aliases": "  - First Alias\n  - Second Alias",
                "single_block": "  - Only Item"
            ],
            relativePath: "Personal/2026/12/2026-12-25.md"
        )

        let serialized = FrontmatterCodec.serialize(original)
        let parsed = FrontmatterCodec.parse(
            markdown: serialized,
            fallbackDay: day,
            fallbackJournalID: "personal",
            relativePath: original.relativePath
        )

        XCTAssertEqual(parsed.title, original.title)
        XCTAssertEqual(parsed.extraFrontmatter["aliases"], "  - First Alias\n  - Second Alias")
        XCTAssertEqual(parsed.extraFrontmatter["single_block"], "  - Only Item")
    }

    func testSaturdayReviewDigestHandlesDuplicateDayEntriesWithoutCrashing() {
        let saturday = LocalDay(year: 2026, month: 12, day: 26)
        let older = JournalEntry(
            id: "dup-1",
            day: saturday,
            journalID: "personal",
            body: "Older copy",
            updatedAt: Date(timeIntervalSince1970: 1000),
            wordCount: 200
        )
        let newer = JournalEntry(
            id: "dup-2",
            day: saturday,
            journalID: "personal",
            body: "Newer copy",
            updatedAt: Date(timeIntervalSince1970: 2000),
            wordCount: 800,
            wordGoalMet: true
        )
        let digest = SaturdayReviewEngine.buildDigest(
            reviewDay: saturday,
            primaryEntries: [older, newer],
            habits: [],
            mediaResolver: { _, _ in nil }
        )
        XCTAssertEqual(digest.entries.count, 1)
        XCTAssertEqual(digest.totalWords, 800)
        XCTAssertEqual(digest.goalDaysHit, 1)
    }

    func testForgivingStreakEnforcesRollingSevenDayRestBudget() {
        let today = LocalDay(year: 2026, month: 12, day: 27)
        // Missing 3 days inside one 7-day span (every other day) should NOT maintain a streak with 1 rest day/week.
        let alternating: Set<LocalDay> = [
            today,
            today.adding(days: -2),
            today.adding(days: -4),
            today.adding(days: -6)
        ]
        let (curAlt, _) = StreakAndInsightsEngine.computeForgivingStreak(
            activeDays: alternating,
            today: today,
            restDaysPerWeek: 1
        )
        XCTAssertEqual(curAlt, 2) // today + day -2 (1 miss allowed), then day -3 is 2nd miss inside 7-day window -> breaks

        // 1 rest day per 7 days SHOULD maintain full streak
        let healthy: Set<LocalDay> = [
            today,
            today.adding(days: -1),
            today.adding(days: -2),
            // -3 is 1 rest day
            today.adding(days: -4),
            today.adding(days: -5),
            today.adding(days: -6),
            today.adding(days: -7)
        ]
        let (curHealthy, _) = StreakAndInsightsEngine.computeForgivingStreak(
            activeDays: healthy,
            today: today,
            restDaysPerWeek: 1
        )
        XCTAssertEqual(curHealthy, 7)
    }

    func testGoogleCalendarIgnoresVALARMAndSupportsMultiDayAndMonthlyByDay() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Jerusalem")!

        let ics = """
        BEGIN:VCALENDAR
        VERSION:2.0
        BEGIN:VEVENT
        UID:alarm-test
        DTSTART;TZID=Asia/Jerusalem:20261222T090000
        SUMMARY:Real Meeting Title
        BEGIN:VALARM
        ACTION:DISPLAY
        SUMMARY:Alarm Notification
        TRIGGER:-PT10M
        END:VALARM
        END:VEVENT
        BEGIN:VEVENT
        UID:multiday-trip
        DTSTART;VALUE=DATE:20261221
        DTEND;VALUE=DATE:20261224
        SUMMARY:Winter Trip
        END:VEVENT
        BEGIN:VEVENT
        UID:monthly-byday
        DTSTART;TZID=Asia/Jerusalem:20261013T110000
        RRULE:FREQ=MONTHLY;BYDAY=2TU
        SUMMARY:Second Tuesday Sync
        END:VEVENT
        END:VCALENDAR
        """

        // Dec 22, 2026: should keep Real Meeting Title (not VALARM summary) AND include Winter Trip day 2
        let dec22 = GoogleCalendarService.events(fromICS: ics, on: LocalDay(year: 2026, month: 12, day: 22), calendar: cal)
        XCTAssertTrue(dec22.contains { $0.title == "Real Meeting Title" })
        XCTAssertFalse(dec22.contains { $0.title == "Alarm Notification" })
        XCTAssertTrue(dec22.contains { $0.title == "Winter Trip" })

        // Dec 24 is exclusive DTEND -> Winter Trip should NOT appear
        let dec24 = GoogleCalendarService.events(fromICS: ics, on: LocalDay(year: 2026, month: 12, day: 24), calendar: cal)
        XCTAssertFalse(dec24.contains { $0.title == "Winter Trip" })

        // 2nd Tuesday of Dec 2026 is Dec 8, 2026
        let dec8 = GoogleCalendarService.events(fromICS: ics, on: LocalDay(year: 2026, month: 12, day: 8), calendar: cal)
        XCTAssertTrue(dec8.contains { $0.title == "Second Tuesday Sync" })
    }

    func testSQLiteFTS5HandlesContractionsAndPunctuation() throws {
        let tempDB = FileManager.default.temporaryDirectory
            .appendingPathComponent("yomani_fts_punct_\(UUID().uuidString).sqlite")
        defer { try? FileManager.default.removeItem(at: tempDB) }

        let store = try SQLiteIndexStore(databaseURL: tempDB)
        let entry = JournalEntry(
            day: LocalDay(year: 2026, month: 12, day: 21),
            journalID: "personal",
            title: "Notes",
            body: "I don't want to rush through quiet mornings."
        )
        store.upsert(entry)
        XCTAssertEqual(store.search(query: "don't").count, 1)
        XCTAssertEqual(store.search(query: "quiet - mornings").count, 1)
        XCTAssertEqual(store.search(query: "---").count, 0)
    }

    func testPerProviderAIModelOverridesRemainIsolated() {
        var settings = AppSettings()
        settings.setModelOverride("claude-custom", for: .claude)
        settings.setModelOverride("gpt-custom", for: .openAI)
        XCTAssertEqual(settings.modelOverride(for: .claude), "claude-custom")
        XCTAssertEqual(settings.modelOverride(for: .openAI), "gpt-custom")
        XCTAssertEqual(settings.modelOverride(for: .gemini), "")
    }
}
