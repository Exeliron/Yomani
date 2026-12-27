import Foundation
@preconcurrency import UserNotifications
import YomaniCore

/// Manages native macOS habit reminders (with Mark Done & Snooze actions) and the Smart Evening Nudge.
@MainActor
public final class NotificationManager: NSObject, UNUserNotificationCenterDelegate {
    nonisolated public static let habitCategoryID = "YOMANI_HABIT_REMINDER"
    nonisolated public static let markDoneActionID = "YOMANI_MARK_DONE"
    nonisolated public static let snoozeActionID = "YOMANI_SNOOZE_30"
    nonisolated public static let eveningNudgeID = "com.yomani.smartEveningNudge"
    nonisolated public static let eveningNudgeTomorrowID = "com.yomani.smartEveningNudge.tomorrow"

    public var onMarkHabitDoneFromNotification: ((String) -> Void)?
    public var onOpenTodayFromNotification: (() -> Void)?

    /// `UNUserNotificationCenter.current()` throws an Obj-C exception when run outside an `.app` bundle (e.g. `swift run`).
    private var notificationCenter: UNUserNotificationCenter? {
        guard Bundle.main.bundleURL.pathExtension == "app" else { return nil }
        return UNUserNotificationCenter.current()
    }

    public override init() {
        super.init()
        if let center = notificationCenter {
            center.delegate = self
            registerCategories(center: center)
        }
    }

    public func requestPermission() async -> Bool {
        guard let center = notificationCenter else { return false }
        return (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    private func registerCategories(center: UNUserNotificationCenter) {
        let markDone = UNNotificationAction(
            identifier: Self.markDoneActionID,
            title: "Mark Done",
            options: []
        )
        let snooze = UNNotificationAction(
            identifier: Self.snoozeActionID,
            title: "Snooze 30 min",
            options: []
        )
        let habitCategory = UNNotificationCategory(
            identifier: Self.habitCategoryID,
            actions: [markDone, snooze],
            intentIdentifiers: [],
            options: []
        )
        center.setNotificationCategories([habitCategory])
    }

    /// Rebuilds all scheduled habit notifications cleanly whenever habits change.
    /// Uses a single repeating trigger for `.daily` habits to stay well within macOS's 64-notification cap.
    public func syncHabitReminders(habits: [HabitDefinition]) {
        guard let center = notificationCenter else { return }
        Task {
            let requests = await center.pendingNotificationRequests()
            let habitIDs = requests
                .map(\.identifier)
                .filter { $0.hasPrefix("com.yomani.habit.") }
            center.removePendingNotificationRequests(withIdentifiers: habitIDs)

            for habit in habits where !habit.isArchived {
                guard let hour = habit.reminderHour, let minute = habit.reminderMinute else { continue }

                let content = UNMutableNotificationContent()
                content.title = "Yomani Habit Reminder"
                content.body = habit.title
                content.sound = .default
                content.categoryIdentifier = Self.habitCategoryID
                content.userInfo = ["habitID": habit.id, "habitTitle": habit.title]

                if habit.scheduleKind == .daily {
                    var comps = DateComponents()
                    comps.hour = hour
                    comps.minute = minute
                    let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: true)
                    let id = "com.yomani.habit.\(habit.id).daily"
                    try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
                    continue
                }

                let weekdays: [Int]
                switch habit.scheduleKind {
                case .daily: weekdays = []
                case .weekdays: weekdays = [1, 2, 3, 4, 5]
                case .weekends: weekdays = [6, 7]
                case .customDays: weekdays = habit.customWeekdays
                }

                for weekday in weekdays {
                    var comps = DateComponents()
                    comps.weekday = weekday
                    comps.hour = hour
                    comps.minute = minute

                    let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: true)
                    let id = "com.yomani.habit.\(habit.id).wd\(weekday)"
                    try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
                }
            }
        }
    }

    /// Schedules or cancels today's Smart Evening Nudge based on real-time word count progress,
    /// and keeps a fresh generic nudge queued for tomorrow so reaching today's goal never silences tomorrow.
    public func updateSmartEveningNudge(
        settings: AppSettings,
        today: LocalDay = LocalDay.logicalToday(),
        todayWordCount: Int,
        currentGoalStreak: Int
    ) {
        guard let center = notificationCenter else { return }
        center.removePendingNotificationRequests(withIdentifiers: [Self.eveningNudgeID, Self.eveningNudgeTomorrowID])

        guard settings.eveningNudgeEnabled else {
            return
        }

        let cal = Calendar.current
        let now = Date()

        // 1. Today's date-specific nudge (only if under goal and evening nudge time hasn't passed yet today).
        if todayWordCount < settings.dailyWordGoal {
            var todayComps = DateComponents()
            todayComps.year = today.year
            todayComps.month = today.month
            todayComps.day = today.day
            todayComps.hour = settings.eveningNudgeHour
            todayComps.minute = settings.eveningNudgeMinute

            if let fireDate = cal.date(from: todayComps), fireDate > now {
                let remaining = max(0, settings.dailyWordGoal - todayWordCount)
                let content = UNMutableNotificationContent()
                content.title = "Yomani — Finish Your Page"
                content.sound = .default

                if todayWordCount == 0 {
                    if currentGoalStreak > 1 {
                        content.body = "0 / \(settings.dailyWordGoal) words so far — a 5-minute Flow Sprint will keep your \(currentGoalStreak)-day streak alive."
                    } else {
                        content.body = "0 / \(settings.dailyWordGoal) words written today. Open Yomani for a quick 5-minute Flow Sprint."
                    }
                } else {
                    let streakTail = currentGoalStreak > 1 ? " to keep your \(currentGoalStreak)-day streak alive." : " to close today's page."
                    content.body = "\(todayWordCount) / \(settings.dailyWordGoal) words written — just \(remaining) more\(streakTail)"
                }

                let trigger = UNCalendarNotificationTrigger(dateMatching: todayComps, repeats: false)
                let request = UNNotificationRequest(identifier: Self.eveningNudgeID, content: content, trigger: trigger)
                center.add(request)
            }
        }

        // 2. Tomorrow's fresh nudge so tomorrow is never skipped if the app isn't reopened earlier in the day.
        let tomorrow = today.adding(days: 1, calendar: cal)
        var tomorrowComps = DateComponents()
        tomorrowComps.year = tomorrow.year
        tomorrowComps.month = tomorrow.month
        tomorrowComps.day = tomorrow.day
        tomorrowComps.hour = settings.eveningNudgeHour
        tomorrowComps.minute = settings.eveningNudgeMinute

        let tomorrowContent = UNMutableNotificationContent()
        tomorrowContent.title = "Yomani — Evening Page"
        tomorrowContent.body = "A fresh \(settings.dailyWordGoal)-word page is waiting. Open Yomani for a quick 5-minute Flow Sprint."
        tomorrowContent.sound = .default
        let tomorrowTrigger = UNCalendarNotificationTrigger(dateMatching: tomorrowComps, repeats: false)
        center.add(UNNotificationRequest(identifier: Self.eveningNudgeTomorrowID, content: tomorrowContent, trigger: tomorrowTrigger))
    }

    // MARK: - UNUserNotificationCenterDelegate

    public nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let userInfo = response.notification.request.content.userInfo
        let habitID = userInfo["habitID"] as? String
        let habitTitle = userInfo["habitTitle"] as? String ?? "Habit"
        let actionID = response.actionIdentifier

        await MainActor.run {
            if actionID == Self.markDoneActionID, let habitID {
                self.onMarkHabitDoneFromNotification?(habitID)
            } else if actionID == UNNotificationDefaultActionIdentifier {
                self.onOpenTodayFromNotification?()
            }
        }

        if actionID == Self.snoozeActionID, let habitID {
            let snoozeContent = UNMutableNotificationContent()
            snoozeContent.title = "Yomani Habit Reminder (Snoozed)"
            snoozeContent.body = habitTitle
            snoozeContent.sound = .default
            snoozeContent.categoryIdentifier = Self.habitCategoryID
            snoozeContent.userInfo = ["habitID": habitID, "habitTitle": habitTitle]
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 30 * 60, repeats: false)
            let id = "com.yomani.snooze.\(habitID).\(Int(Date().timeIntervalSince1970))"
            try? await center.add(
                UNNotificationRequest(identifier: id, content: snoozeContent, trigger: trigger)
            )
        }
    }

    public nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}
