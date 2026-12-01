import Foundation
import AppIntents

public struct CaptureThoughtIntent: AppIntent {
    public static let title: LocalizedStringResource = "Capture Thought in Mate"
    public static let description = IntentDescription("Extracts tasks and deadlines from natural language using on-device intelligence.")
    public static let openAppWhenRun: Bool = false

    @Parameter(title: "Text", description: "What do you need to do?")
    public var text: String

    public init() {
        self.text = ""
    }

    public init(text: String) {
        self.text = text
    }

    public func perform() async throws -> some ProvidesDialog & ReturnsValue<Int> {
        let parser = DeterministicCaptureParser()
        let items = parser.parse(text: text)

        await MainActor.run {
            for item in items {
                let task = TaskItem(
                    title: item.title,
                    category: item.category,
                    deadline: item.deadline,
                    estimatedDuration: item.estimatedDuration,
                    priority: item.priority
                )
                DataManager.shared.addTask(task)
            }
        }

        let summary: String
        if items.isEmpty {
            summary = "No tasks recognized."
        } else if items.count == 1 {
            summary = "Captured in Mate: \(items[0].title)"
        } else {
            summary = "Captured \(items.count) tasks in Mate: " + items.map { $0.title }.joined(separator: ", ")
        }

        return .result(value: items.count, dialog: IntentDialog(stringLiteral: summary))
    }
}

public struct PlanMyDayIntent: AppIntent {
    public static let title: LocalizedStringResource = "Plan My Day with Mate"
    public static let description = IntentDescription("Schedules pending tasks into available calendar gaps respecting working hours.")
    public static let openAppWhenRun: Bool = false

    public init() {}

    public func perform() async throws -> some ProvidesDialog & ReturnsValue<Int> {
        let count = await MainActor.run { () -> Int in
            let store = DataManager.shared
            let engine = SmartSchedulingEngine()
            let proposal = engine.schedule(
                tasks: store.tasks.filter { $0.status != .completed },
                existingCommitments: store.scheduledBlocks,
                preferences: store.preferences,
                targetDate: Date()
            )
            store.applyProposal(proposal)
            return proposal.scheduledBlocks.count
        }

        let message = "Mate optimized your schedule with \(count) focus blocks."
        return .result(value: count, dialog: IntentDialog(stringLiteral: message))
    }
}

public struct GetNextCommitmentIntent: AppIntent {
    public static let title: LocalizedStringResource = "Next Commitment in Mate"
    public static let description = IntentDescription("Retrieves your next upcoming scheduled commitment.")
    public static let openAppWhenRun: Bool = false

    public init() {}

    public func perform() async throws -> some ProvidesDialog & ReturnsValue<String> {
        let next = await MainActor.run { () -> String in
            let now = Date()
            if let upcoming = DataManager.shared.scheduledBlocks
                .filter({ $0.startTime > now && !$0.isAllDay })
                .sorted(by: { $0.startTime < $1.startTime })
                .first {
                let timeStr = upcoming.startTime.formatted(date: .omitted, time: .shortened)
                return "\(upcoming.title) at \(timeStr)"
            }
            return "No upcoming commitments for today."
        }
        return .result(value: next, dialog: IntentDialog(stringLiteral: next))
    }
}

public struct CollectNotificationIntent: AppIntent {
    public static let title: LocalizedStringResource = "Collect Notification in Mate"
    public static let description = IntentDescription("Turns an incoming notification, email, or message from Siri or Shortcuts into a scheduled follow-up task.")
    public static let openAppWhenRun: Bool = false

    @Parameter(title: "Source App", description: "Where this notification came from (e.g., Mail, Messages, Slack)", default: "Notification")
    public var sourceApp: String

    @Parameter(title: "Sender", description: "Who sent it (optional)")
    public var sender: String?

    @Parameter(title: "Message", description: "Notification content, email subject, or action needed")
    public var message: String

    public init() {
        self.sourceApp = "Notification"
        self.sender = nil
        self.message = ""
    }

    public init(sourceApp: String = "Notification", sender: String? = nil, message: String) {
        self.sourceApp = sourceApp
        self.sender = sender
        self.message = message
    }

    public func perform() async throws -> some ProvidesDialog & ReturnsValue<String> {
        let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return .result(value: "No content", dialog: IntentDialog("No notification content provided."))
        }

        let isMailSource = sourceApp.localizedCaseInsensitiveContains("mail") ||
            trimmed.localizedCaseInsensitiveContains("email") ||
            trimmed.localizedCaseInsensitiveContains("reply")

        let parser = DeterministicCaptureParser()
        let parsed = parser.parse(text: trimmed)

        let createdTitle = await MainActor.run { () -> String in
            let store = DataManager.shared
            if let first = parsed.first, parsed.count == 1 {
                let prefix = (isMailSource && !first.title.lowercased().hasPrefix("reply"))
                    ? (sender.map { "Reply to \($0): \(first.title)" } ?? "Reply: \(first.title)")
                    : (sender.map { "\($0): \(first.title)" } ?? first.title)
                let task = TaskItem(
                    title: prefix,
                    category: isMailSource ? "Email Reply" : (first.category ?? sourceApp),
                    deadline: first.deadline,
                    estimatedDuration: isMailSource ? 15 * 60 : first.estimatedDuration,
                    priority: isMailSource ? .high : first.priority
                )
                store.addTask(task)
                return task.title
            } else if parsed.count > 1 {
                for item in parsed {
                    let task = TaskItem(
                        title: item.title,
                        category: isMailSource ? "Email Reply" : (item.category ?? sourceApp),
                        deadline: item.deadline,
                        estimatedDuration: isMailSource ? 15 * 60 : item.estimatedDuration,
                        priority: isMailSource ? .high : item.priority
                    )
                    store.addTask(task)
                }
                return "\(parsed.count) items from \(sourceApp)"
            } else {
                let fallbackTitle = sender.map { "Follow up with \($0): \(trimmed)" } ?? trimmed
                let task = TaskItem(
                    title: fallbackTitle,
                    category: isMailSource ? "Email Reply" : sourceApp,
                    estimatedDuration: 15 * 60,
                    priority: isMailSource ? .high : .medium
                )
                store.addTask(task)
                return task.title
            }
        }

        return .result(
            value: createdTitle,
            dialog: IntentDialog(stringLiteral: "Saved to Mate: \(createdTitle)")
        )
    }
}

public struct LogEmailFollowUpIntent: AppIntent {
    public static let title: LocalizedStringResource = "Remind to Reply Email in Mate"
    public static let description = IntentDescription("Creates a 15-minute email reply task, slots it into your next free window, and schedules a reminder.")
    public static let openAppWhenRun: Bool = false

    @Parameter(title: "Sender", description: "Email sender name or address")
    public var sender: String

    @Parameter(title: "Subject", description: "Email subject or summary")
    public var subject: String

    public init() {
        self.sender = ""
        self.subject = ""
    }

    public init(sender: String, subject: String) {
        self.sender = sender
        self.subject = subject
    }

    public func perform() async throws -> some ProvidesDialog & ReturnsValue<String> {
        let cleanSender = sender.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanSubject = subject.trimmingCharacters(in: .whitespacesAndNewlines)
        let title: String
        if !cleanSender.isEmpty && !cleanSubject.isEmpty {
            title = "Reply to \(cleanSender): \(cleanSubject)"
        } else if !cleanSender.isEmpty {
            title = "Reply to email from \(cleanSender)"
        } else if !cleanSubject.isEmpty {
            title = "Reply to email: \(cleanSubject)"
        } else {
            title = "Reply to email"
        }

        let summary = await MainActor.run { () -> String in
            let store = DataManager.shared
            let engine = AvailabilityEngine()
            let slots = engine.findAvailableSlots(
                durationMinutes: 15,
                existingCommitments: store.scheduledBlocks,
                preferences: store.preferences,
                targetDate: Date(),
                maxSlots: 1
            )

            let task = TaskItem(
                title: title,
                category: "Email Reply",
                deadline: slots.first?.startTime,
                estimatedDuration: 15 * 60,
                priority: .high
            )
            store.addTask(task)

            if let slot = slots.first {
                let end = slot.startTime.addingTimeInterval(15 * 60)
                let block = TimeBlock(
                    taskId: task.id,
                    title: task.title,
                    startTime: slot.startTime,
                    endTime: end,
                    isLocked: false,
                    category: "Email Reply"
                )
                store.addBlock(block)
                let timeStr = slot.startTime.formatted(date: .omitted, time: .shortened)
                return "Scheduled '\(title)' at \(timeStr) with reminder."
            }
            return "Added '\(title)' with a 15-minute reminder."
        }

        return .result(value: summary, dialog: IntentDialog(stringLiteral: summary))
    }
}

public struct MateShortcutsProvider: AppShortcutsProvider {
    public static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: CaptureThoughtIntent(),
            phrases: [
                "Capture in \(.applicationName)",
                "Add task in \(.applicationName)",
                "Note to \(.applicationName)"
            ],
            shortTitle: "Capture in Mate",
            systemImageName: "plus.bubble"
        )
        AppShortcut(
            intent: CollectNotificationIntent(),
            phrases: [
                "Collect notification in \(.applicationName)",
                "Save notification to \(.applicationName)"
            ],
            shortTitle: "Collect Notification",
            systemImageName: "bell.badge"
        )
        AppShortcut(
            intent: LogEmailFollowUpIntent(),
            phrases: [
                "Remind me to reply email in \(.applicationName)",
                "Email follow up in \(.applicationName)"
            ],
            shortTitle: "Reply Email Reminder",
            systemImageName: "envelope.badge"
        )
        AppShortcut(
            intent: PlanMyDayIntent(),
            phrases: [
                "Plan my day in \(.applicationName)",
                "Schedule my day with \(.applicationName)"
            ],
            shortTitle: "Plan My Day",
            systemImageName: "calendar.badge.clock"
        )
        AppShortcut(
            intent: GetNextCommitmentIntent(),
            phrases: [
                "What's next in \(.applicationName)?",
                "Next commitment in \(.applicationName)"
            ],
            shortTitle: "Next Commitment",
            systemImageName: "clock.arrow.circlepath"
        )
    }
}
