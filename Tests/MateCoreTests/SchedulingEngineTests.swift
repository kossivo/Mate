import Testing
import Foundation
@testable import MateCore

@Suite("SmartSchedulingEngineTests")
struct SmartSchedulingEngineTests {

    @Test func testSchedulingAroundExistingMeeting() {
        let engine = SmartSchedulingEngine()
        let calendar = Calendar(identifier: .gregorian)

        var comp = DateComponents()
        comp.year = 2026
        comp.month = 11
        comp.day = 26 // Thursday
        comp.hour = 9
        comp.minute = 0
        let targetDate = calendar.date(from: comp)!

        // Existing meeting 10:00 - 11:00
        let meetingStart = calendar.date(bySettingHour: 10, minute: 0, second: 0, of: targetDate)!
        let meetingEnd = calendar.date(bySettingHour: 11, minute: 0, second: 0, of: targetDate)!
        let existingMeeting = TimeBlock(
            title: "Team Standup",
            startTime: meetingStart,
            endTime: meetingEnd,
            isLocked: true
        )

        // Task to schedule: 45 minutes
        let task = TaskItem(
            title: "Prepare Slide Deck",
            estimatedDuration: 45 * 60,
            priority: .high
        )

        let prefs = UserPreference(
            workStartHour: 9,
            workEndHour: 17,
            meetingBufferMinutes: 10
        )

        let proposal = engine.schedule(
            tasks: [task],
            existingCommitments: [existingMeeting],
            preferences: prefs,
            targetDate: targetDate
        )

        #expect(proposal.scheduledBlocks.count == 1)
        #expect(proposal.unscheduledTasks.isEmpty)

        let scheduled = proposal.scheduledBlocks[0]
        #expect(scheduled.title == "Prepare Slide Deck")
        // Available slot before meeting: 09:00 to 09:50 (due to 10 min buffer before 10:00).
        // 45 min task fits from 09:00 to 09:45!
        #expect(scheduled.startTime == targetDate) // 09:00
        #expect(scheduled.endTime <= meetingStart)
    }

    @Test func testInsufficientTimeReportsExplicitReason() {
        let engine = SmartSchedulingEngine()
        let calendar = Calendar(identifier: .gregorian)

        var comp = DateComponents()
        comp.year = 2026
        comp.month = 11
        comp.day = 26
        comp.hour = 9
        let targetDate = calendar.date(from: comp)!

        // Huge meeting taking almost whole day: 09:30 to 16:30
        let bigMeetingStart = calendar.date(bySettingHour: 9, minute: 30, second: 0, of: targetDate)!
        let bigMeetingEnd = calendar.date(bySettingHour: 16, minute: 30, second: 0, of: targetDate)!
        let bigMeeting = TimeBlock(title: "All Day Workshop", startTime: bigMeetingStart, endTime: bigMeetingEnd, isLocked: true)

        // Task needs 2 hours (120 min)
        let largeTask = TaskItem(
            title: "Write Architecture Spec",
            estimatedDuration: 120 * 60,
            priority: .urgent
        )

        let prefs = UserPreference(workStartHour: 9, workEndHour: 17, meetingBufferMinutes: 10)

        let proposal = engine.schedule(
            tasks: [largeTask],
            existingCommitments: [bigMeeting],
            preferences: prefs,
            targetDate: targetDate
        )

        #expect(proposal.scheduledBlocks.isEmpty)
        #expect(proposal.unscheduledTasks.count == 1)
        #expect(proposal.unscheduledTasks[0].reason.contains("No available time slot"))
    }

    @Test func testConflictDetectionBetweenExistingEvents() {
        let engine = SmartSchedulingEngine()
        let calendar = Calendar(identifier: .gregorian)

        let targetDate = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: Date())!
        let event1 = TimeBlock(title: "Meeting A", startTime: targetDate, endTime: targetDate.addingTimeInterval(3600))
        let event2 = TimeBlock(title: "Meeting B", startTime: targetDate.addingTimeInterval(1800), endTime: targetDate.addingTimeInterval(5400))

        let proposal = engine.schedule(
            tasks: [],
            existingCommitments: [event1, event2],
            preferences: UserPreference(),
            targetDate: targetDate
        )

        #expect(!proposal.conflictsDetected.isEmpty)
    }

    @Test func testReallocateTasksByPriority() {
        let engine = SmartSchedulingEngine()
        let calendar = Calendar(identifier: .gregorian)
        let targetDate = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: Date())!

        let lowTask = TaskItem(title: "Check social media", priority: .low)
        let mediumTask = TaskItem(title: "Follow up email", priority: .medium)
        let urgentTask = TaskItem(title: "Fix critical production bug", priority: .urgent)
        let highTask = TaskItem(title: "Finish client presentation", priority: .high)

        let result = engine.reallocateTasksByPriority(
            tasks: [lowTask, mediumTask, urgentTask, highTask],
            existingCommitments: [],
            preferences: UserPreference(),
            targetDate: targetDate
        )

        // Urgent should be first, followed by High, Medium, Low
        #expect(result.reallocatedTasks.count == 4)
        #expect(result.reallocatedTasks[0].title == "Fix critical production bug")
        #expect(result.reallocatedTasks[1].title == "Finish client presentation")
        #expect(result.reallocatedTasks[2].title == "Follow up email")
        #expect(result.reallocatedTasks[3].title == "Check social media")

        // First scheduled block should be the urgent task
        #expect(!result.proposal.scheduledBlocks.isEmpty)
        #expect(result.proposal.scheduledBlocks[0].title == "Fix critical production bug")
    }

    @Test func testStoreKitDeviceWhitelisting() async {
        let storeKit = StoreKitManager.shared
        storeKit.setWhitelisted(true)
        #expect(storeKit.isWhitelisted == true)
        #expect(storeKit.isPro == true)
        let unlocked = await storeKit.isPremiumUnlocked()
        #expect(unlocked == true)
    }

    @Test func testAllDayHolidayDoesNotBlockDailyTaskScheduling() {
        let engine = SmartSchedulingEngine()
        let calendar = Calendar(identifier: .gregorian)
        let targetDate = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: Date())!

        // All-day holiday covering 00:00 to 24:00
        let holidayStart = calendar.startOfDay(for: targetDate)
        let holidayEnd = calendar.date(byAdding: .day, value: 1, to: holidayStart)!
        let holidayBlock = TimeBlock(
            title: "National Holiday",
            startTime: holidayStart,
            endTime: holidayEnd,
            isLocked: true,
            category: "Holiday",
            isAllDay: true
        )

        let task = TaskItem(title: "Complete report draft", estimatedDuration: 1800, priority: .high)

        let proposal = engine.schedule(
            tasks: [task],
            existingCommitments: [holidayBlock],
            preferences: UserPreference(),
            targetDate: targetDate
        )

        // The all-day holiday must NOT block the schedule
        #expect(proposal.scheduledBlocks.count == 1)
        #expect(proposal.scheduledBlocks[0].title == "Complete report draft")
        #expect(proposal.unscheduledTasks.isEmpty)
    }

    @Test func testTaskPriorityOrderingAndManualRanking() {
        let engine = SmartSchedulingEngine()
        let lowTask = TaskItem(title: "Low Task", estimatedDuration: 1800, priority: .low)
        let medTask = TaskItem(title: "Med Task", estimatedDuration: 1800, priority: .medium)
        let highTask = TaskItem(title: "High Task", estimatedDuration: 1800, priority: .high)
        let urgentTask = TaskItem(title: "Urgent Task", estimatedDuration: 1800, priority: .urgent)

        let unordered = [lowTask, medTask, highTask, urgentTask]
        let result = engine.reallocateTasksByPriority(tasks: unordered, existingCommitments: [])

        #expect(result.reallocatedTasks[0].priority == .urgent)
        #expect(result.reallocatedTasks[1].priority == .high)
        #expect(result.reallocatedTasks[2].priority == .medium)
        #expect(result.reallocatedTasks[3].priority == .low)

        // Verify TaskPriority properties
        #expect(TaskPriority.urgent.title == "Urgent")
        #expect(TaskPriority.high.title == "High")
        #expect(TaskPriority.allCases.count == 4)
    }

    @Test func testFifteenMinuteGridSnapping() {
        let engine = SmartSchedulingEngine()
        let calendar = Calendar(identifier: .gregorian)

        var comp = DateComponents()
        comp.year = 2026
        comp.month = 11
        comp.day = 27
        comp.hour = 9
        comp.minute = 7 // Odd minute input
        let oddStartDate = calendar.date(from: comp)!

        let task1 = TaskItem(title: "Task 1", estimatedDuration: 1300, priority: .high) // ~21 min -> snap to >=15m (30m)
        let task2 = TaskItem(title: "Task 2", estimatedDuration: 2500, priority: .medium) // ~41 min -> snap to >=15m (45m)

        let prefs = UserPreference(workStartHour: 9, workStartMinute: 0, workEndHour: 17, workEndMinute: 0)

        let proposal = engine.schedule(
            tasks: [task1, task2],
            existingCommitments: [],
            preferences: prefs,
            targetDate: oddStartDate
        )

        let allowedMinutes = [0, 15, 30, 45]
        for block in proposal.scheduledBlocks {
            let startMin = calendar.component(.minute, from: block.startTime)
            let endMin = calendar.component(.minute, from: block.endTime)
            #expect(allowedMinutes.contains(startMin), "Block start minute \(startMin) must be 00, 15, 30, or 45")
            #expect(allowedMinutes.contains(endMin), "Block end minute \(endMin) must be 00, 15, 30, or 45")
        }
    }

    @Test func testMiddayRescueSchedulingDoesNotScheduleInPast() {
        let engine = SmartSchedulingEngine()
        let calendar = Calendar(identifier: .gregorian)

        var comp = DateComponents()
        comp.year = 2026
        comp.month = 11
        comp.day = 27
        comp.hour = 13
        comp.minute = 10 // 1:10 PM
        let midday = calendar.date(from: comp)!

        let task = TaskItem(title: "Urgent afternoon task", estimatedDuration: 1800, priority: .urgent)
        let prefs = UserPreference(workStartHour: 9, workStartMinute: 0, workEndHour: 18, workEndMinute: 0)

        let proposal = engine.schedule(
            tasks: [task],
            existingCommitments: [],
            preferences: prefs,
            targetDate: midday,
            referenceDate: midday
        )

        #expect(proposal.scheduledBlocks.count == 1)
        let block = proposal.scheduledBlocks[0]
        // Must start at or after 13:15, NOT at 09:00 AM!
        #expect(block.startTime >= midday)
        let startHour = calendar.component(.hour, from: block.startTime)
        let startMin = calendar.component(.minute, from: block.startTime)
        #expect(startHour == 13)
        #expect(startMin == 15)
    }

    @Test func testSmartSchedulingExcludesTasksDueOnFutureDays() {
        let engine = SmartSchedulingEngine()
        let calendar = Calendar(identifier: .gregorian)

        var todayComp = DateComponents()
        todayComp.year = 2026
        todayComp.month = 11
        todayComp.day = 27
        todayComp.hour = 9
        todayComp.minute = 0
        let today = calendar.date(from: todayComp)!

        var tomorrowComp = DateComponents()
        tomorrowComp.year = 2026
        tomorrowComp.month = 11
        tomorrowComp.day = 28
        tomorrowComp.hour = 14
        tomorrowComp.minute = 0
        let tomorrow = calendar.date(from: tomorrowComp)!

        let todayTask = TaskItem(title: "Task Due Today", estimatedDuration: 1800, priority: .high)
        let floatingTask = TaskItem(title: "Floating Backlog Task", estimatedDuration: 1800, priority: .medium)
        var tomorrowTask = TaskItem(title: "Task Due Tomorrow", estimatedDuration: 1800, priority: .urgent)
        tomorrowTask.deadline = tomorrow

        let prefs = UserPreference(workStartHour: 9, workStartMinute: 0, workEndHour: 17, workEndMinute: 0)

        // Schedule for today
        let proposal = engine.schedule(
            tasks: [todayTask, floatingTask, tomorrowTask],
            existingCommitments: [],
            preferences: prefs,
            targetDate: today
        )

        // Only todayTask and floatingTask should be scheduled today!
        // tomorrowTask belongs strictly to tomorrow and must NOT be scheduled today!
        #expect(proposal.scheduledBlocks.contains(where: { $0.title == "Task Due Today" }))
        #expect(proposal.scheduledBlocks.contains(where: { $0.title == "Floating Backlog Task" }))
        #expect(!proposal.scheduledBlocks.contains(where: { $0.title == "Task Due Tomorrow" }))
    }

    @Test func testOverdueTaskIsStillScheduledInEarliestSlot() {
        let engine = SmartSchedulingEngine()
        let calendar = Calendar(identifier: .gregorian)
        var comp = DateComponents()
        comp.year = 2026
        comp.month = 12
        comp.day = 3
        comp.hour = 14
        comp.minute = 0
        let now = calendar.date(from: comp)!

        let overdueDeadline = calendar.date(bySettingHour: 10, minute: 0, second: 0, of: now)!
        var overdueTask = TaskItem(title: "Overdue Client Proposal", estimatedDuration: 30 * 60, priority: .high)
        overdueTask.deadline = overdueDeadline

        let prefs = UserPreference(workStartHour: 9, workEndHour: 17, meetingBufferMinutes: 0)
        let proposal = engine.schedule(
            tasks: [overdueTask],
            existingCommitments: [],
            preferences: prefs,
            targetDate: now,
            referenceDate: now
        )

        #expect(proposal.scheduledBlocks.count == 1)
        #expect(proposal.unscheduledTasks.isEmpty)
        #expect(proposal.scheduledBlocks[0].startTime == now)
    }

    @Test func testLowPriorityShortTaskUsesBestFitOutsideFocusWindow() {
        let engine = SmartSchedulingEngine()
        let calendar = Calendar(identifier: .gregorian)
        var comp = DateComponents()
        comp.year = 2026
        comp.month = 12
        comp.day = 3
        comp.hour = 9
        comp.minute = 0
        let targetDate = calendar.date(from: comp)!

        // Meeting 09:00 - 10:00 and 12:00 - 16:30, leaving:
        // 1) Prime Focus Window: 10:00 - 12:00 (2 hours)
        // 2) Small Gap: 16:30 - 17:00 (30 mins)
        let m1 = TimeBlock(
            title: "Morning Sync",
            startTime: calendar.date(bySettingHour: 9, minute: 0, second: 0, of: targetDate)!,
            endTime: calendar.date(bySettingHour: 10, minute: 0, second: 0, of: targetDate)!,
            isLocked: true
        )
        let m2 = TimeBlock(
            title: "Afternoon Workshop",
            startTime: calendar.date(bySettingHour: 12, minute: 0, second: 0, of: targetDate)!,
            endTime: calendar.date(bySettingHour: 16, minute: 30, second: 0, of: targetDate)!,
            isLocked: true
        )

        let lowQuickTask = TaskItem(title: "Tidy inbox", estimatedDuration: 15 * 60, priority: .low)
        let prefs = UserPreference(workStartHour: 9, workEndHour: 17, meetingBufferMinutes: 0, focusStartHour: 10, focusEndHour: 12)

        let proposal = engine.schedule(
            tasks: [lowQuickTask],
            existingCommitments: [m1, m2],
            preferences: prefs,
            targetDate: targetDate
        )

        #expect(proposal.scheduledBlocks.count == 1)
        let hour = calendar.component(.hour, from: proposal.scheduledBlocks[0].startTime)
        #expect(hour == 16, "Low-priority 15m task should use the 16:30 gap instead of fragmenting the 10-12 focus window")
    }

    @Test func testLunchBreakIsProtectedDuringScheduling() {
        let engine = SmartSchedulingEngine()
        let calendar = Calendar(identifier: .gregorian)
        var comp = DateComponents()
        comp.year = 2026
        comp.month = 12
        comp.day = 3
        comp.hour = 9
        comp.minute = 0
        let targetDate = calendar.date(from: comp)!

        // Morning busy 09:00 - 12:00, so next open slot with Lunch Break (12:00 - 13:00) must be 13:00!
        let morningBlock = TimeBlock(
            title: "Morning Deep Work",
            startTime: calendar.date(bySettingHour: 9, minute: 0, second: 0, of: targetDate)!,
            endTime: calendar.date(bySettingHour: 12, minute: 0, second: 0, of: targetDate)!,
            isLocked: true
        )

        let task = TaskItem(title: "Review PRs", estimatedDuration: 30 * 60, priority: .high)
        let prefs = UserPreference(workStartHour: 9, workEndHour: 17, meetingBufferMinutes: 0, breakStartHour: 12, breakEndHour: 13)

        let proposal = engine.schedule(
            tasks: [task],
            existingCommitments: [morningBlock],
            preferences: prefs,
            targetDate: targetDate
        )

        #expect(proposal.scheduledBlocks.count == 1)
        let startHour = calendar.component(.hour, from: proposal.scheduledBlocks[0].startTime)
        #expect(startHour == 13, "Lunch break 12:00-13:00 must be protected, scheduling task at 13:00")
    }
}
