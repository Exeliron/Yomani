import Foundation
@preconcurrency import UserNotifications
import YomaniCore

/// Manages native macOS habit reminders (with Mark Done & Snooze actions) and the Smart Evening Nudge.
@MainActor
public final class NotificationManager: NSObject, UNUserNotificationCenterDelegate {
    public static let habitCategoryID = "YOMANI_HABIT_REMINDER"
    public static let markDoneActionID = "YOMANI_MARK_DONE"
    public static let snoozeActionID = "YOMANI_SNOOZE_30"
    public static let eveningNudgeID = "com.yomani.smartEveningNudge"

    public var onMarkHabitDoneFromNotification: ((String) -> Void)?
    public var onOpenTodayFromNotification: (() -> Void)?

    public override init() {
        super.init()
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        registerCategories()
    }

    public func requestPermission() async -> Bool {
        let center = UNUserNotificationCenter.current()
        return (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    private func registerCategories() {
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
        UNUserNotificationCenter.current().setNotificationCategories([habitCategory])
    }

    /// Rebuilds all scheduled habit notifications cleanly whenever habits change.
    public func syncHabitReminders(habits: [HabitDefinition]) {
        let center = UNUserNotificationCenter.current()
        center.getPendingNotificationRequests { requests in
            let habitIDs = requests
                .map(\.identifier)
                .filter { $0.hasPrefix("com.yomani.habit.") }
            center.removePendingNotificationRequests(withIdentifiers: habitIDs)

            for habit in habits where !habit.isArchived {
                guard let hour = habit.reminderHour, let minute = habit.reminderMinute else { continue }
                let weekdays: [Int]
                switch habit.scheduleKind {
                case .daily: weekdays = [1, 2, 3, 4, 5, 6, 7]
                case .weekdays: weekdays = [1, 2, 3, 4, 5]
                case .weekends: weekdays = [6, 7]
                case .customDays: weekdays = habit.customWeekdays
                }

                for weekday in weekdays {
                    var comps = DateComponents()
                    comps.weekday = weekday
                    comps.hour = hour
                    comps.minute = minute

                    let content = UNMutableNotificationContent()
                    content.title = "Yomani Habit Reminder"
                    content.body = habit.title
                    content.sound = .default
                    content.categoryIdentifier = Self.habitCategoryID
                    content.userInfo = ["habitID": habit.id, "habitTitle": habit.title]

                    let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: true)
                    let id = "com.yomani.habit.\(habit.id).wd\(weekday)"
                    center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
                }
            }
        }
    }

    /// Schedules or cancels today's Smart Evening Nudge based on real-time word count progress.
    /// Automatically suppressed once `wordCount >= wordGoal`.
    public func updateSmartEveningNudge(
        settings: AppSettings,
        todayWordCount: Int,
        currentGoalStreak: Int
    ) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [Self.eveningNudgeID])

        guard settings.eveningNudgeEnabled, todayWordCount < settings.dailyWordGoal else {
            return
        }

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

        var comps = DateComponents()
        comps.hour = settings.eveningNudgeHour
        comps.minute = settings.eveningNudgeMinute

        let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
        let request = UNNotificationRequest(identifier: Self.eveningNudgeID, content: content, trigger: trigger)
        center.add(request)
    }

    // MARK: - UNUserNotificationCenterDelegate

    public nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let userInfo = response.notification.request.content.userInfo
        let habitID = userInfo["habitID"] as? String
        let habitTitle = userInfo["habitTitle"] as? String ?? "Habit"
        let actionID = response.actionIdentifier

        Task { @MainActor in
            if actionID == Self.markDoneActionID, let habitID {
                self.onMarkHabitDoneFromNotification?(habitID)
            } else if actionID == Self.snoozeActionID, let habitID {
                let snoozeContent = UNMutableNotificationContent()
                snoozeContent.title = "Yomani Habit Reminder (Snoozed)"
                snoozeContent.body = habitTitle
                snoozeContent.sound = .default
                snoozeContent.categoryIdentifier = Self.habitCategoryID
                snoozeContent.userInfo = ["habitID": habitID, "habitTitle": habitTitle]
                let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 30 * 60, repeats: false)
                let id = "com.yomani.snooze.\(habitID).\(Int(Date().timeIntervalSince1970))"
                UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: snoozeContent, trigger: trigger))
            } else {
                self.onOpenTodayFromNotification?()
            }
            completionHandler()
        }
    }

    public nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound])
    }
}
