import Foundation
import UserNotifications

public final class NotificationManager: @unchecked Sendable {
    public static let shared = NotificationManager()

    public init() {}

    private var isSupportedEnvironment: Bool {
        guard Bundle.main.bundleIdentifier != nil else { return false }
        guard NSClassFromString("XCTestCase") == nil else { return false }
        return true
    }

    public func requestNotificationPermission() async throws -> Bool {
        guard isSupportedEnvironment else { return false }
        let center = UNUserNotificationCenter.current()
        let granted = try await center.requestAuthorization(options: [.alert, .badge, .sound])
        return granted
    }

    /// Schedules a follow-up action trigger 5 minutes after a meeting finishes.
    public func schedulePostMeetingFollowUp(meetingTitle: String, meetingEndTime: Date, locale: String = "en") {
        guard isSupportedEnvironment else { return }
        let center = UNUserNotificationCenter.current()

        let content = UNMutableNotificationContent()
        if locale == "vi" {
            content.title = "Cuộc họp vừa kết thúc"
            content.body = "Bạn vừa hoàn thành '\(meetingTitle)'. Chạm để lưu lại việc cần làm tiếp theo!"
        } else {
            content.title = "Meeting Ended"
            content.body = "You wrapped up '\(meetingTitle)'. Tap to capture action items or follow-ups!"
        }
        content.sound = .default

        let triggerDate = meetingEndTime.addingTimeInterval(5 * 60) // 5 mins after
        let comp = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: triggerDate)
        let trigger = UNCalendarNotificationTrigger(dateMatching: comp, repeats: false)

        let request = UNNotificationRequest(
            identifier: "followup-\(meetingTitle.hashValue)-\(meetingEndTime.timeIntervalSince1970)",
            content: content,
            trigger: trigger
        )

        center.add(request) { _ in }
    }

    /// Schedules a reminder alert for a task at its specified deadline/time.
    public func scheduleTaskReminder(title: String, reminderDate: Date, id: UUID = UUID()) {
        guard reminderDate > Date(), isSupportedEnvironment else { return }
        let center = UNUserNotificationCenter.current()

        let content = UNMutableNotificationContent()
        content.title = "Reminder: \(title)"
        content.body = "Time to complete: \(title)"
        content.sound = .default

        let comp = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: reminderDate)
        let trigger = UNCalendarNotificationTrigger(dateMatching: comp, repeats: false)

        let request = UNNotificationRequest(
            identifier: "task-\(id.uuidString)",
            content: content,
            trigger: trigger
        )

        center.add(request) { _ in }
    }

    /// Sets the app badge count showing remaining incomplete tasks for today.
    public func updateBadgeCount(_ count: Int) {
        guard isSupportedEnvironment else { return }
        if #available(iOS 16.0, macOS 13.0, *) {
            UNUserNotificationCenter.current().setBadgeCount(count) { _ in }
        }
    }

    /// Schedules a daily Morning Briefing notification summarizing today's priorities and commitments.
    public func scheduleDailyMorningBriefing(hour: Int = 8, minute: Int = 30, taskCount: Int, meetingCount: Int) {
        guard isSupportedEnvironment else { return }
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ["mate-morning-briefing"])

        let content = UNMutableNotificationContent()
        content.title = "Good Morning — Today's Mate Briefing"
        if meetingCount == 0 && taskCount == 0 {
            content.body = "Your schedule is clear today. Tap to capture your top priorities."
        } else {
            content.body = "You have \(taskCount) tasks and \(meetingCount) commitments today. Tap to review your plan."
        }
        content.sound = .default

        var dateComponents = DateComponents()
        dateComponents.hour = hour
        dateComponents.minute = minute
        let trigger = UNCalendarNotificationTrigger(dateMatching: dateComponents, repeats: true)
        let request = UNNotificationRequest(identifier: "mate-morning-briefing", content: content, trigger: trigger)
        center.add(request) { _ in }
    }

    public func cancelMorningBriefing() {
        guard isSupportedEnvironment else { return }
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["mate-morning-briefing"])
    }

    /// Schedules a 15-minute pre-meeting prep alert before a locked calendar commitment.
    public func schedulePreMeetingPrep(meetingTitle: String, startTime: Date, id: UUID) {
        let alertTime = startTime.addingTimeInterval(-15 * 60)
        guard alertTime > Date(), isSupportedEnvironment else { return }
        let center = UNUserNotificationCenter.current()

        let content = UNMutableNotificationContent()
        content.title = "In 15 mins: \(meetingTitle)"
        content.body = "Wrap up your current focus block and prep for \(meetingTitle)."
        content.sound = .default

        let comp = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: alertTime)
        let trigger = UNCalendarNotificationTrigger(dateMatching: comp, repeats: false)
        let request = UNNotificationRequest(identifier: "prep-\(id.uuidString)", content: content, trigger: trigger)
        center.add(request) { _ in }
    }
}
