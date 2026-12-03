import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

public struct TodayView: View {
    @ObservedObject private var store = DataManager.shared
    @State private var showingCaptureSheet: Bool = false
    @State private var showingPlanSheet: Bool = false
    @State private var showingSuggestFreeTimeSheet: Bool = false
    @State private var showingShareAvailabilitySheet: Bool = false
    @State private var showingScannerSheet: Bool = false
    @State private var showingNotesSheet: Bool = false
    @State private var showingCompletedTasks: Bool = false
    @State private var showingPaywallSheet: Bool = false
    @State private var paywallFeatureContext: String? = nil
    @State private var showingWeeklyInsightsSheet: Bool = false
    @State private var availabilityMessage: String = ""
    @State private var toastBanner: String? = nil
    @State private var activeFocusTaskId: UUID? = nil
    @State private var focusEndTime: Date? = nil

    private let availabilityEngine = AvailabilityEngine()
    private let schedulingEngine = SmartSchedulingEngine()

    private var tasks: [TaskItem] {
        get { store.tasks }
        nonmutating set { store.tasks = newValue }
    }
    private var scheduledBlocks: [TimeBlock] {
        get { store.scheduledBlocks }
        nonmutating set { store.scheduledBlocks = newValue }
    }

    private var calendar: Calendar { Calendar.current }
    private var startOfToday: Date { calendar.startOfDay(for: Date()) }
    private var endOfToday: Date { calendar.date(byAdding: .day, value: 1, to: startOfToday) ?? Date() }

    /// All scheduled blocks occurring strictly today
    private var todayScheduledBlocks: [TimeBlock] {
        store.scheduledBlocks.filter { block in
            block.endTime > startOfToday && block.startTime < endOfToday
        }
    }

    /// Timed commitments strictly for today (meetings + focus sessions)
    private var timedCommitments: [TimeBlock] {
        todayScheduledBlocks
            .filter { !$0.isAllDay }
            .sorted { $0.startTime < $1.startTime }
    }

    /// All-day events / holidays occurring strictly today
    private var allDayBlocks: [TimeBlock] {
        todayScheduledBlocks.filter { $0.isAllDay }
    }

    /// Tasks that belong strictly to Today's view:
    /// - Due today
    /// - Overdue (due before today and not yet completed)
    /// - Unscheduled floating tasks (no deadline)
    /// - Tasks explicitly scheduled in a time block today
    /// Excludes tasks whose deadline is tomorrow or further in the future!
    private var todayTasks: [TaskItem] {
        let scheduledTodayTaskIds = Set(todayScheduledBlocks.compactMap { $0.taskId })
        return store.tasks.filter { task in
            if scheduledTodayTaskIds.contains(task.id) {
                return true
            }
            guard let deadline = task.deadline else {
                return true // Floating task active for today
            }
            if calendar.isDateInToday(deadline) {
                return true
            }
            if deadline < startOfToday && task.status != .completed {
                return true
            }
            return false
        }
    }

    private var pendingTasks: [TaskItem] {
        todayTasks.filter { $0.status != .completed }
    }

    private var completedTasks: [TaskItem] {
        todayTasks.filter { $0.status == .completed }
    }

    public init(
        initialTasks: [TaskItem] = [],
        initialBlocks: [TimeBlock] = []
    ) {
        if !initialTasks.isEmpty {
            DataManager.shared.tasks = initialTasks
        }
        if !initialBlocks.isEmpty {
            DataManager.shared.scheduledBlocks = initialBlocks
        }
    }

    public var body: some View {
        NavigationStack {
            ZStack(alignment: .bottomTrailing) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        headerSection
                        assistantFocusCard.padding(.horizontal)
                        todayPlanSection.padding(.horizontal)
                    }
                    .padding(.bottom, 88)
                }

                // Floating Bottom Trailing Capture Orb
                VStack(alignment: .trailing, spacing: 12) {
                    if let toast = toastBanner {
                        HStack(spacing: 8) {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                            Text(toast)
                                .font(.caption.bold())
                                .foregroundStyle(MateTheme.opticWhite)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(MateTheme.elevatedCard)
                        .clipShape(Capsule())
                        .overlay(Capsule().stroke(MateTheme.microBorder, lineWidth: 1))
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                    }

                    captureOrb
                }
                .padding(.trailing, 20)
                .padding(.bottom, 16)
            }
            .background(MateTheme.pureBlack.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    toolbarMenu
                }
            }
            .sheet(isPresented: $showingNotesSheet) {
                NotesView(
                    onAddTask: { newTask in
                        store.addTask(newTask)
                    },
                    onAddEvent: { newBlock in
                        store.addBlock(newBlock)
                    }
                )
            }
            .sheet(isPresented: $showingCaptureSheet) {
                UniversalCaptureView(
                    onSaveTask: { newTask in
                        store.addTask(newTask)
                    },
                    onSaveEvent: { newEvent in
                        store.addBlock(newEvent)
                    }
                )
            }
            .sheet(isPresented: $showingPlanSheet) {
                PlanView(tasks: todayTasks, existingBlocks: todayScheduledBlocks, targetDate: Date()) { proposal in
                    StoreKitManager.shared.recordFreeOptimizeRun()
                    store.applyProposal(proposal, targetDate: Date())
                    showToast("✓ Schedule optimized (\(proposal.scheduledBlocks.count) tasks planned)")
                }
            }
            .sheet(isPresented: $showingScannerSheet) {
                DocumentScannerView(
                    onAddContactOrTask: { scannedTask in
                        store.addTask(scannedTask)
                    },
                    onAddEvent: { scannedEvent in
                        store.addBlock(scannedEvent)
                    }
                )
            }
            .sheet(isPresented: $showingSuggestFreeTimeSheet) {
                SuggestFreeTimeSheet(
                    tasks: $store.tasks,
                    scheduledBlocks: $store.scheduledBlocks,
                    targetDate: Date(),
                    onScheduleMeeting: { newBlock in
                        store.addBlock(newBlock)
                    }
                )
            }
            .sheet(isPresented: $showingShareAvailabilitySheet) {
                ShareAvailabilitySheet(message: availabilityMessage)
            }
            .sheet(isPresented: $showingPaywallSheet) {
                PaywallView(featureContext: paywallFeatureContext)
            }
            .sheet(isPresented: $showingWeeklyInsightsSheet) {
                WeeklyInsightsSheet(tasks: store.tasks, scheduledBlocks: store.scheduledBlocks)
            }
            .task {
                await syncWithCalendarAndReminders(promptIfNeeded: false)
            }
            .refreshable {
                await syncWithCalendarAndReminders(promptIfNeeded: true)
            }
        }
    }

    // MARK: - Subviews

    private var toolbarMenu: some View {
        Menu {
            Button {
                showingNotesSheet = true
            } label: {
                Label("Quick Notes & Scratchpad", systemImage: "note.text")
            }
            Button {
                openOptimizeSchedule()
            } label: {
                Label("Optimize Schedule", systemImage: "sparkles")
            }
            Button {
                rescueMyDayFromNow()
            } label: {
                Label("Rescue My Day (Re-Plan Now)", systemImage: "bolt.badge.clock")
            }
            Button {
                showingSuggestFreeTimeSheet = true
            } label: {
                Label("Suggest Free Time", systemImage: "clock.badge.checkmark")
            }
            Button {
                if StoreKitManager.shared.isPro {
                    showingScannerSheet = true
                } else {
                    presentPaywall(context: "Unlock Mate Pro to scan business cards & documents with on-device OCR.")
                }
            } label: {
                Label("Scan Card / Document", systemImage: "doc.viewfinder")
            }
            Button {
                showingWeeklyInsightsSheet = true
            } label: {
                Label("Weekly Insights", systemImage: "chart.bar.xaxis")
            }
            Button {
                generateAvailability()
                showingShareAvailabilitySheet = true
            } label: {
                Label("Share Free Time", systemImage: "square.and.arrow.up")
            }
        } label: {
            Image(systemName: "note.text")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(MateTheme.opticWhite)
        } primaryAction: {
            showingNotesSheet = true
        }
        .accessibilityLabel("Assistant Menu")
    }

    private var captureOrb: some View {
        Button {
            #if canImport(UIKit)
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            #endif
            showingCaptureSheet = true
        } label: {
            Image(systemName: "plus")
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(MateTheme.pureBlack)
                .frame(width: 52, height: 52)
                .background(MateTheme.opticWhite)
                .clipShape(Circle())
                .shadow(color: Color.black.opacity(0.4), radius: 8, x: 0, y: 4)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Quick Capture")
    }

    private var headerSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(Date().formatted(.dateTime.weekday(.wide).month().day().locale(Locale(identifier: "en_US"))).uppercased())
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .tracking(1.5)
                .foregroundStyle(MateTheme.silverMuted)

            HStack(alignment: .firstTextBaseline) {
                Text("Today")
                    .font(.system(size: 34, weight: .bold))
                    .foregroundStyle(MateTheme.opticWhite)
                Spacer()
                if !todayTasks.isEmpty {
                    Button {
                        showingWeeklyInsightsSheet = true
                    } label: {
                        Text("\(completedTasks.count) of \(todayTasks.count) done")
                            .font(.system(size: 12, weight: .medium, design: .monospaced))
                            .foregroundStyle(MateTheme.silverMuted)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Open Weekly Insights")
                }
            }

            HStack(spacing: 8) {
                Text(briefingStatusText)
                    .font(.subheadline)
                    .foregroundStyle(MateTheme.silverMuted)

                if let holiday = allDayBlocks.first {
                    HStack(spacing: 4) {
                        Image(systemName: "sun.max.fill")
                            .font(.system(size: 10, weight: .bold))
                        Text(holiday.title)
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.orange.opacity(0.18))
                    .foregroundStyle(Color.orange)
                    .clipShape(Capsule())
                }
            }
        }
        .padding(.horizontal)
        .padding(.top, 8)
    }

    private enum ChronologicalDayItem: Identifiable {
        case block(TimeBlock, TaskItem?)

        var id: UUID {
            switch self {
            case .block(let block, _): return block.id
            }
        }
    }

    private var chronologicalTimedItems: [ChronologicalDayItem] {
        timedCommitments.compactMap { block in
            if let taskId = block.taskId,
               let task = todayTasks.first(where: { $0.id == taskId }) {
                if task.status == .completed { return nil }
                return .block(block, task)
            }
            return .block(block, nil)
        }
    }

    private var unscheduledTodayTasks: [TaskItem] {
        let scheduledTaskIds = Set(timedCommitments.compactMap { $0.taskId })
        return pendingTasks.filter { !scheduledTaskIds.contains($0.id) }
    }

    private var topAssistantSuggestion: SmartSuggestion? {
        availabilityEngine.generateSmartSuggestions(
            tasks: todayTasks,
            existingCommitments: todayScheduledBlocks,
            preferences: UserPreference.load(),
            targetDate: Date()
        ).first
    }

    private var activeFocusTask: TaskItem? {
        guard let id = activeFocusTaskId else { return nil }
        return todayTasks.first { $0.id == id && $0.status != .completed }
    }

    private var hasBehindScheduleTasks: Bool {
        let now = Date()
        let scheduledIds = Set(todayScheduledBlocks.compactMap { $0.taskId })
        return pendingTasks.contains { task in
            if let deadline = task.deadline, deadline < now {
                return true
            }
            if !scheduledIds.contains(task.id) && (task.priority == .urgent || task.priority == .high) {
                return true
            }
            return false
        }
    }

    @ViewBuilder
    private var assistantFocusCard: some View {
        let now = Date()
        let activeBlock = timedCommitments.first(where: { $0.startTime <= now && $0.endTime > now })
        let nextBlock = timedCommitments.first(where: { $0.startTime > now && $0.startTime < endOfToday })
        let currentHour = calendar.component(.hour, from: now)
        let workEndHour = UserPreference.load().workEndHour

        if let focusTask = activeFocusTask, let end = focusEndTime, end > now {
            TimelineView(.periodic(from: now, by: 1)) { context in
                let remaining = max(0, Int(end.timeIntervalSince(context.date)))
                let mins = remaining / 60
                let secs = remaining % 60
                let countdown = String(format: "%02d:%02d", mins, secs)
                focusCardShell(
                    eyebrow: "LIVE FOCUS",
                    eyebrowColor: .green,
                    timeText: countdown,
                    title: focusTask.title,
                    subtitle: "Stay locked in. Tap Done when finished.",
                    actionTitle: "Done",
                    action: {
                        completeActiveFocusSession(focusTask)
                    }
                )
            }
        } else if let active = activeBlock {
            let matchingTask = active.taskId.flatMap { id in todayTasks.first { $0.id == id && $0.status != .completed } }
            focusCardShell(
                eyebrow: "HAPPENING NOW",
                eyebrowColor: .green,
                timeText: active.startTime.formatted(date: .omitted, time: .shortened) + " – " + active.endTime.formatted(date: .omitted, time: .shortened),
                title: active.title,
                subtitle: active.isLocked ? "Calendar commitment" : "Scheduled focus session",
                actionTitle: matchingTask != nil ? "Start Focus" : nil,
                action: matchingTask.map { task in { startFocusSession(for: task) } }
            )
        } else if currentHour >= workEndHour && !pendingTasks.isEmpty {
            let taskWord = pendingTasks.count == 1 ? "task" : "tasks"
            focusCardShell(
                eyebrow: "END-OF-DAY WRAP-UP",
                eyebrowColor: .orange,
                timeText: "TOMORROW 9:30 AM",
                title: "\(pendingTasks.count) \(taskWord) left · Defer to tomorrow 9:30 AM",
                subtitle: "Wrap up today cleanly and start tomorrow morning focused.",
                actionTitle: "Defer All",
                action: {
                    deferAllPendingTasksToTomorrow()
                }
            )
        } else if currentHour < workEndHour && hasBehindScheduleTasks && pendingTasks.count >= 2 {
            focusCardShell(
                eyebrow: "MID-DAY RESCUE",
                eyebrowColor: .yellow,
                timeText: "FROM NOW",
                title: "Re-plan \(pendingTasks.count) remaining tasks from now",
                subtitle: "Automatically slots priorities into your remaining 15-min gaps.",
                actionTitle: "Rescue Day",
                action: {
                    rescueMyDayFromNow()
                }
            )
        } else if let suggestion = topAssistantSuggestion {
            focusCardShell(
                eyebrow: "MATE SUGGESTS NEXT",
                eyebrowColor: MateTheme.assistantPulse,
                timeText: suggestion.suggestedStartTime?.formatted(date: .omitted, time: .shortened),
                title: suggestion.title,
                subtitle: suggestion.detail,
                actionTitle: suggestion.actionTitle,
                action: {
                    applyTodaySuggestion(suggestion)
                }
            )
        } else if let next = nextBlock {
            focusCardShell(
                eyebrow: "NEXT UP",
                eyebrowColor: MateTheme.assistantPulse,
                timeText: next.startTime.formatted(date: .omitted, time: .shortened) + " – " + next.endTime.formatted(date: .omitted, time: .shortened),
                title: next.title,
                subtitle: next.isLocked ? "Calendar commitment" : "Scheduled focus",
                actionTitle: nil,
                action: nil
            )
        } else {
            HStack(spacing: 12) {
                Image(systemName: "checkmark.seal.fill")
                    .font(.system(size: 20))
                    .foregroundStyle(Color.green.opacity(0.85))
                VStack(alignment: .leading, spacing: 2) {
                    Text("You're Clear")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(MateTheme.opticWhite)
                    Text("No urgent items or conflicts right now.")
                        .font(.system(size: 12))
                        .foregroundStyle(MateTheme.silverMuted)
                }
                Spacer()
            }
            .padding(14)
            .background(MateTheme.cardBackground)
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(MateTheme.microBorder, lineWidth: 1))
        }
    }

    private func focusCardShell(
        eyebrow: String,
        eyebrowColor: Color,
        timeText: String?,
        title: String,
        subtitle: String,
        actionTitle: String?,
        action: (() -> Void)?
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                HStack(spacing: 6) {
                    Circle().fill(eyebrowColor).frame(width: 6, height: 6)
                    Text(eyebrow)
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .tracking(1)
                        .foregroundStyle(eyebrowColor)
                }
                Spacer()
                if let timeText {
                    Text(timeText)
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(MateTheme.silverMuted)
                }
            }

            Text(title)
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(MateTheme.opticWhite)
                .lineLimit(2)

            HStack(alignment: .center, spacing: 12) {
                Text(subtitle)
                    .font(.system(size: 12))
                    .foregroundStyle(MateTheme.silverMuted)
                    .lineLimit(2)
                Spacer()
                if let actionTitle, let action {
                    Button(action: action) {
                        Text(actionTitle)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(MateTheme.pureBlack)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(MateTheme.opticWhite)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(16)
        .background(MateTheme.elevatedCard)
        .clipShape(RoundedRectangle(cornerRadius: MateTheme.cornerRadius))
        .overlay(RoundedRectangle(cornerRadius: MateTheme.cornerRadius).stroke(MateTheme.microBorder, lineWidth: 1))
    }

    private var todayPlanSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("TODAY'S PLAN")
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .tracking(1.2)
                    .foregroundStyle(MateTheme.silverMuted)
                Spacer()
                if !todayTasks.isEmpty {
                    Button {
                        #if canImport(UIKit)
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                        #endif
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                            store.sortTasksByPriority()
                            toastBanner = "✓ Sorted by priority"
                        }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                            withAnimation { toastBanner = nil }
                        }
                    } label: {
                        Image(systemName: "arrow.up.arrow.down")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(MateTheme.silverMuted)
                            .padding(6)
                            .background(MateTheme.cardBackground)
                            .clipShape(Circle())
                            .overlay(Circle().stroke(MateTheme.microBorder, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Sort by priority")
                }
                Button {
                    openOptimizeSchedule()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(Color.yellow)
                        Text("Optimize")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(MateTheme.opticWhite)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(MateTheme.cardBackground)
                    .clipShape(Capsule())
                    .overlay(Capsule().stroke(MateTheme.microBorder, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }

            if chronologicalTimedItems.isEmpty && unscheduledTodayTasks.isEmpty && completedTasks.isEmpty {
                HStack(spacing: 10) {
                    Image(systemName: "checkmark.circle")
                        .foregroundStyle(MateTheme.slateDim)
                    Text("No tasks or meetings today. Tap + to capture.")
                        .font(.subheadline)
                        .foregroundStyle(MateTheme.silverMuted)
                }
                .padding(.vertical, 20)
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    // 1. Chronological Day Stream (meetings + scheduled tasks in time order)
                    ForEach(Array(chronologicalTimedItems.enumerated()), id: \.element.id) { index, item in
                        if index > 0 {
                            Divider().background(MateTheme.hairlineDivider).padding(.leading, 68)
                        }
                        switch item {
                        case .block(let block, let linkedTask):
                            if let task = linkedTask {
                                chronologicalTaskRow(task: task, block: block)
                            } else {
                                timelineRow(block: block)
                            }
                        }
                    }

                    // 2. Unscheduled Tasks (1-tap Slot into next open 15-min gap)
                    if !unscheduledTodayTasks.isEmpty {
                        if !chronologicalTimedItems.isEmpty {
                            Text("UNSCHEDULED")
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                .tracking(1.1)
                                .foregroundStyle(MateTheme.slateDim)
                                .padding(.top, 20)
                                .padding(.bottom, 6)
                        }
                        ForEach(Array(unscheduledTodayTasks.enumerated()), id: \.element.id) { index, task in
                            if index > 0 {
                                Divider().background(MateTheme.hairlineDivider).padding(.leading, 40)
                            }
                            unscheduledTaskRow(task: task)
                        }
                    }

                    // 3. Completed today (collapsible)
                    if !completedTasks.isEmpty {
                        Divider().background(MateTheme.hairlineDivider).padding(.top, 8)
                        Button {
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                                showingCompletedTasks.toggle()
                            }
                        } label: {
                            HStack {
                                Text("\(completedTasks.count) completed today")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(MateTheme.slateDim)
                                Spacer()
                                Image(systemName: showingCompletedTasks ? "chevron.up" : "chevron.down")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(MateTheme.slateDim)
                            }
                            .padding(.vertical, 12)
                        }
                        .buttonStyle(.plain)

                        if showingCompletedTasks {
                            ForEach(completedTasks) { task in
                                Divider().background(MateTheme.hairlineDivider).padding(.leading, 40)
                                completedTaskRow(task: task)
                            }
                        }
                    }
                }
            }
        }
    }

    private func chronologicalTaskRow(task: TaskItem, block: TimeBlock) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .trailing, spacing: 1) {
                Text(block.startTime.formatted(date: .omitted, time: .shortened))
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(MateTheme.opticWhite)
                Text(block.endTime.formatted(date: .omitted, time: .shortened))
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(MateTheme.slateDim)
            }
            .frame(width: 56, alignment: .trailing)

            Button {
                #if canImport(UIKit)
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                #endif
                withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) {
                    store.toggleTaskCompletion(task)
                    NotificationManager.shared.updateBadgeCount(store.activeTaskCount)
                }
            } label: {
                Image(systemName: "circle")
                    .font(.system(size: 19))
                    .foregroundStyle(MateTheme.priorityColor(task.priority))
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 2) {
                Text(task.title)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(MateTheme.opticWhite)
                    .lineLimit(2)

                HStack(spacing: 6) {
                    Text("\(Int(block.duration / 60))m")
                        .font(.system(size: 11))
                        .foregroundStyle(MateTheme.slateDim)
                    if task.category == "Email Reply" {
                        Label("Email", systemImage: "envelope.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(MateTheme.silverMuted)
                    }
                }
            }

            Spacer()

            Button {
                startFocusSession(for: task)
            } label: {
                Image(systemName: "play.fill")
                    .font(.system(size: 10))
                    .foregroundStyle(MateTheme.silverMuted)
                    .padding(8)
                    .background(MateTheme.cardBackground)
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Start Focus")
        }
        .padding(.vertical, 12)
    }

    private func unscheduledTaskRow(task: TaskItem) -> some View {
        HStack(spacing: 12) {
            Button {
                #if canImport(UIKit)
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                #endif
                withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) {
                    store.toggleTaskCompletion(task)
                    NotificationManager.shared.updateBadgeCount(store.activeTaskCount)
                }
            } label: {
                Image(systemName: "circle")
                    .font(.system(size: 19))
                    .foregroundStyle(MateTheme.priorityColor(task.priority))
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 2) {
                Text(task.title)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(MateTheme.opticWhite)
                    .lineLimit(2)

                HStack(spacing: 6) {
                    if let deadline = task.deadline {
                        Text("Due " + deadline.formatted(date: .omitted, time: .shortened))
                            .font(.system(size: 11))
                            .foregroundStyle(Color.red.opacity(0.85))
                    } else {
                        Text("\(Int(task.estimatedDuration / 60))m")
                            .font(.system(size: 11))
                            .foregroundStyle(MateTheme.slateDim)
                    }
                    if task.category == "Email Reply" {
                        Label("Email", systemImage: "envelope.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(MateTheme.silverMuted)
                    }
                }
            }

            Spacer()

            Button {
                quickSlotTask(task)
            } label: {
                Text("Slot")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(MateTheme.opticWhite)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(MateTheme.cardBackground)
                    .clipShape(Capsule())
                    .overlay(Capsule().stroke(MateTheme.microBorder, lineWidth: 1))
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 11)
    }

    private func completedTaskRow(task: TaskItem) -> some View {
        HStack(spacing: 12) {
            Button {
                #if canImport(UIKit)
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                #endif
                withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) {
                    store.toggleTaskCompletion(task)
                }
            } label: {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 20))
                    .foregroundStyle(MateTheme.opticWhite.opacity(0.6))
                    .frame(width: 32, height: 32)
            }
            .buttonStyle(.plain)

            Text(task.title)
                .font(.system(size: 13))
                .strikethrough()
                .foregroundStyle(MateTheme.slateDim)
                .lineLimit(1)

            Spacer()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
    }

    @ViewBuilder
    private func jewelPriorityBadge(for priority: TaskPriority) -> some View {
        switch priority {
        case .urgent:
            HStack(spacing: 4) {
                Image(systemName: "flame.fill")
                    .font(.system(size: 10))
                Text("URGENT")
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
            }
            .foregroundStyle(MateTheme.priorityColor(.urgent))
            .padding(.horizontal, 7)
            .padding(.vertical, 3.5)
            .background(MateTheme.elevatedCard)
            .clipShape(Capsule())

        case .high:
            HStack(spacing: 4) {
                Circle()
                    .fill(MateTheme.priorityColor(.high))
                    .frame(width: 6, height: 6)
                Text("HIGH")
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
            }
            .foregroundStyle(MateTheme.priorityColor(.high))
            .padding(.horizontal, 7)
            .padding(.vertical, 3.5)
            .background(MateTheme.elevatedCard)
            .clipShape(Capsule())

        case .medium:
            HStack(spacing: 4) {
                Circle()
                    .fill(MateTheme.opticWhite)
                    .frame(width: 5, height: 5)
                Text("MED")
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
            }
            .foregroundStyle(MateTheme.silverMuted)
            .padding(.horizontal, 6)
            .padding(.vertical, 3.5)
            .background(MateTheme.elevatedCard)
            .clipShape(Capsule())

        case .low:
            HStack(spacing: 4) {
                Circle()
                    .stroke(MateTheme.slateDim, lineWidth: 1)
                    .frame(width: 5, height: 5)
                Text("LOW")
                    .font(.system(size: 9, weight: .medium, design: .monospaced))
            }
            .foregroundStyle(MateTheme.slateDim)
            .padding(.horizontal, 6)
            .padding(.vertical, 3.5)
            .background(MateTheme.elevatedCard)
            .clipShape(Capsule())
        }
    }

    // Unified into todayPlanSection above

    private func timelineRow(block: TimeBlock) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .trailing, spacing: 1) {
                Text(block.startTime.formatted(date: .omitted, time: .shortened))
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(MateTheme.opticWhite)
                Text(block.endTime.formatted(date: .omitted, time: .shortened))
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(MateTheme.slateDim)
            }
            .frame(width: 55, alignment: .trailing)

            Rectangle()
                .fill(block.isLocked ? MateTheme.opticWhite : MateTheme.assistantPulse)
                .frame(width: 2.5, height: 26)
                .clipShape(Capsule())

            VStack(alignment: .leading, spacing: 2) {
                Text(block.title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(MateTheme.opticWhite)
                    .lineLimit(1)
                Text("\(Int(block.duration / 60))m")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(MateTheme.slateDim)
            }
            Spacer()
            if block.isLocked {
                Image(systemName: "lock.fill")
                    .font(.system(size: 9))
                    .foregroundStyle(MateTheme.slateDim)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    @MainActor
    private func syncWithCalendarAndReminders(promptIfNeeded: Bool = false) async {
        await store.syncWithEventKit(promptIfNeeded: promptIfNeeded)
    }

    private var isEvening: Bool {
        Calendar.current.component(.hour, from: Date()) >= 17
    }

    private var briefingStatusText: String {
        let meetings = timedCommitments.filter { $0.isLocked }.count
        let remaining = pendingTasks.count
        if isEvening {
            let completed = completedTasks.count
            return "\(completed) completed · \(remaining) pending"
        } else {
            let meetingWord = meetings == 1 ? "commitment" : "commitments"
            let taskWord = remaining == 1 ? "task" : "tasks"
            if meetings == 0 && remaining == 0 {
                return "Clear schedule · All tasks done"
            } else if meetings == 0 {
                return "\(remaining) \(taskWord) pending"
            } else {
                return "\(meetings) \(meetingWord) · \(remaining) \(taskWord) pending"
            }
        }
    }

    private func generateAvailability() {
        let slots = availabilityEngine.findAvailableSlots(
            durationMinutes: 45,
            existingCommitments: todayScheduledBlocks,
            preferences: UserPreference.load(),
            targetDate: Date(),
            maxSlots: 3
        )
        availabilityMessage = availabilityEngine.formatInvitationMessage(slots: slots, guestName: nil, locale: "en")
    }

    private func applyTodaySuggestion(_ suggestion: SmartSuggestion) {
        #if canImport(UIKit)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        #endif

        switch suggestion.kind {
        case .scheduleMeeting:
            if let start = suggestion.suggestedStartTime, let end = suggestion.suggestedEndTime {
                let task = todayTasks.first { $0.id == suggestion.targetTaskId }
                let newBlock = TimeBlock(
                    taskId: task?.id,
                    title: task?.title ?? suggestion.title,
                    startTime: start,
                    endTime: end,
                    isLocked: false,
                    category: task?.category ?? "Focus"
                )
                store.addBlock(newBlock)
                withAnimation { toastBanner = "✓ Slotted at \(start.formatted(date: .omitted, time: .shortened))" }
            }

        case .reschedule:
            if let blockId = suggestion.targetBlockId, let newStart = suggestion.suggestedStartTime, let newEnd = suggestion.suggestedEndTime {
                if let idx = store.scheduledBlocks.firstIndex(where: { $0.id == blockId }) {
                    store.scheduledBlocks[idx].startTime = newStart
                    store.scheduledBlocks[idx].endTime = newEnd
                    store.scheduledBlocks.sort { $0.startTime < $1.startTime }
                    withAnimation { toastBanner = "✓ Moved to \(newStart.formatted(date: .omitted, time: .shortened))" }
                }
            } else if let newStart = suggestion.suggestedStartTime {
                for i in 0..<store.tasks.count where store.tasks[i].status != .completed {
                    store.tasks[i].deadline = newStart
                }
                withAnimation { toastBanner = "✓ Deferred pending tasks to tomorrow" }
            }

        case .reminder:
            if let taskId = suggestion.targetTaskId, let task = todayTasks.first(where: { $0.id == taskId }) {
                let reminderDate = suggestion.suggestedStartTime ?? Date().addingTimeInterval(15 * 60)
                NotificationManager.shared.scheduleTaskReminder(title: task.title, reminderDate: reminderDate, id: taskId)
                withAnimation { toastBanner = "✓ Reminder set: \(task.title)" }
            }

        case .reallocatePriority:
            openOptimizeSchedule()

        case .freeTime:
            if let start = suggestion.suggestedStartTime, let end = suggestion.suggestedEndTime {
                let topTask = pendingTasks.first
                let newBlock = TimeBlock(
                    taskId: topTask?.id,
                    title: topTask?.title ?? "Deep Focus",
                    startTime: start,
                    endTime: start.addingTimeInterval(min(topTask?.estimatedDuration ?? 30 * 60, end.timeIntervalSince(start))),
                    isLocked: false,
                    category: topTask?.category ?? "Focus"
                )
                store.addBlock(newBlock)
                withAnimation { toastBanner = "✓ Planned '\(newBlock.title)' at \(start.formatted(date: .omitted, time: .shortened))" }
            }
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
            withAnimation { toastBanner = nil }
        }
    }

    private func openOptimizeSchedule() {
        if StoreKitManager.shared.canRunFreeOptimizeToday() {
            showingPlanSheet = true
        } else {
            presentPaywall(context: "You used your 1 free daily optimization. Upgrade to Mate Pro for unlimited auto-scheduling.")
        }
    }

    private func presentPaywall(context: String) {
        paywallFeatureContext = context
        showingPaywallSheet = true
    }

    private func deferAllPendingTasksToTomorrow() {
        #if canImport(UIKit)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        #endif
        let now = Date()
        let prefs = UserPreference.load()
        var targetDay = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now
        if prefs.protectWeekends {
            while calendar.isDateInWeekend(targetDay) {
                targetDay = calendar.date(byAdding: .day, value: 1, to: targetDay) ?? targetDay
            }
        }
        let rawTarget = calendar.date(bySettingHour: 9, minute: 30, second: 0, of: targetDay) ?? targetDay
        let snappedTarget = SmartSchedulingEngine.roundDownTo15Minutes(rawTarget, calendar: calendar)

        let pendingIds = Set(pendingTasks.map { $0.id })
        for idx in store.tasks.indices where pendingIds.contains(store.tasks[idx].id) {
            store.tasks[idx].deadline = snappedTarget
            store.tasks[idx].updatedAt = now
        }
        store.scheduledBlocks.removeAll { block in
            !block.isLocked &&
            block.startTime < endOfToday &&
            block.taskId.map { pendingIds.contains($0) } == true
        }

        let count = pendingIds.count
        let taskWord = count == 1 ? "task" : "tasks"
        let dayLabel = calendar.isDateInTomorrow(targetDay)
            ? "tomorrow"
            : targetDay.formatted(.dateTime.weekday(.wide))
        showToast("✓ Deferred \(count) \(taskWord) to \(dayLabel) 9:30 AM")
    }

    private func startFocusSession(for task: TaskItem) {
        #if canImport(UIKit)
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        #endif
        let duration = max(15 * 60, task.estimatedDuration)
        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
            activeFocusTaskId = task.id
            focusEndTime = Date().addingTimeInterval(duration)
        }
        showToast("▶ Focus started: \(task.title)")
    }

    private func completeActiveFocusSession(_ task: TaskItem) {
        #if canImport(UIKit)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        #endif
        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
            store.toggleTaskCompletion(task)
            NotificationManager.shared.updateBadgeCount(store.activeTaskCount)
            activeFocusTaskId = nil
            focusEndTime = nil
        }
        showToast("✓ Completed: \(task.title)")
    }

    private func rescueMyDayFromNow() {
        guard StoreKitManager.shared.canRunFreeOptimizeToday() else {
            presentPaywall(context: "You used your 1 free daily optimization. Upgrade to Mate Pro for unlimited Mid-Day Rescue.")
            return
        }
        #if canImport(UIKit)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        #endif
        let now = Date()
        let lockedCommitments = todayScheduledBlocks.filter { $0.isLocked || $0.isAllDay }
        let proposal = schedulingEngine.schedule(
            tasks: todayTasks,
            existingCommitments: lockedCommitments,
            preferences: UserPreference.load(),
            targetDate: now,
            referenceDate: now
        )
        store.applyProposal(proposal, targetDate: now)
        StoreKitManager.shared.recordFreeOptimizeRun()
        showToast("✓ Rescued day: \(proposal.scheduledBlocks.count) tasks re-slotted from now")
    }

    private func quickSlotTask(_ task: TaskItem) {
        #if canImport(UIKit)
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        #endif
        let durationMinutes = max(15, Int(SmartSchedulingEngine.snapDurationTo15Minutes(task.estimatedDuration) / 60))
        let slots = availabilityEngine.findAvailableSlots(
            durationMinutes: durationMinutes,
            existingCommitments: todayScheduledBlocks,
            preferences: UserPreference.load(),
            targetDate: Date(),
            referenceDate: Date(),
            maxSlots: 1
        )
        guard let slot = slots.first else {
            showToast("No open \(durationMinutes)m slot left today")
            return
        }
        let block = TimeBlock(
            taskId: task.id,
            title: task.title,
            startTime: slot.startTime,
            endTime: slot.startTime.addingTimeInterval(TimeInterval(durationMinutes * 60)),
            isLocked: false,
            category: task.category
        )
        store.addBlock(block)
        showToast("✓ Slotted at \(slot.startTime.formatted(date: .omitted, time: .shortened))")
    }

    private func showToast(_ message: String, duration: TimeInterval = 3.0) {
        withAnimation {
            toastBanner = message
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + duration) {
            withAnimation {
                if toastBanner == message {
                    toastBanner = nil
                }
            }
        }
    }
}


public struct SuggestFreeTimeSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Binding public var tasks: [TaskItem]
    @Binding public var scheduledBlocks: [TimeBlock]
    public let targetDate: Date
    public let onScheduleMeeting: (TimeBlock) -> Void

    @State private var selectedTab: Int = 0 // 0: Free Windows, 1: Smart Suggestions
    @State private var toastBanner: String? = nil

    private let availabilityEngine = AvailabilityEngine()
    private let schedulingEngine = SmartSchedulingEngine()

    public init(
        tasks: Binding<[TaskItem]>,
        scheduledBlocks: Binding<[TimeBlock]>,
        targetDate: Date = Date(),
        onScheduleMeeting: @escaping (TimeBlock) -> Void = { _ in }
    ) {
        self._tasks = tasks
        self._scheduledBlocks = scheduledBlocks
        self.targetDate = targetDate
        self.onScheduleMeeting = onScheduleMeeting
    }

    public var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                // Header
                VStack(spacing: 6) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 36))
                        .foregroundStyle(Color.yellow)
                    Text("Smart Schedule Assistant")
                        .font(.title2.bold())
                        .foregroundStyle(MateTheme.opticWhite)
                    Text("Intelligently analyzes your schedule to recommend prime focus windows, resolve conflicts, and reallocate tasks by priority.")
                        .font(.caption)
                        .foregroundStyle(MateTheme.silverMuted)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)
                }
                .padding(.top, 8)

                // Segmented Tab Picker
                pickerSection

                // Content
                ScrollView {
                    VStack(spacing: 14) {
                        if selectedTab == 0 {
                            freeSlotsSection
                        } else {
                            smartSuggestionsSection
                        }
                    }
                    .padding(.horizontal)
                    .padding(.bottom, 20)
                }

                if let toast = toastBanner {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                        Text(toast)
                            .font(.caption.bold())
                            .foregroundStyle(MateTheme.opticWhite)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(MateTheme.elevatedCard)
                    .clipShape(Capsule())
                    .overlay(Capsule().stroke(MateTheme.microBorder, lineWidth: 1))
                    .padding(.bottom, 8)
                }
            }
            .background(MateTheme.pureBlack.ignoresSafeArea())
            .navigationTitle("Schedule Assistant")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                        .foregroundStyle(MateTheme.opticWhite)
                }
            }
        }
    }

    private var pickerSection: some View {
        HStack(spacing: 8) {
            Button {
                withAnimation { selectedTab = 0 }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "clock.badge.checkmark")
                    Text("Free Windows")
                }
                .font(.system(size: 13, weight: selectedTab == 0 ? .bold : .medium))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background(selectedTab == 0 ? MateTheme.elevatedCard : Color.clear)
                .foregroundStyle(selectedTab == 0 ? MateTheme.opticWhite : MateTheme.slateDim)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(selectedTab == 0 ? MateTheme.microBorder : Color.clear, lineWidth: 1))
            }
            .buttonStyle(.plain)

            Button {
                withAnimation { selectedTab = 1 }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "wand.and.stars")
                    Text("Smart Suggestions")
                }
                .font(.system(size: 13, weight: selectedTab == 1 ? .bold : .medium))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background(selectedTab == 1 ? MateTheme.elevatedCard : Color.clear)
                .foregroundStyle(selectedTab == 1 ? MateTheme.opticWhite : MateTheme.slateDim)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(selectedTab == 1 ? MateTheme.microBorder : Color.clear, lineWidth: 1))
            }
            .buttonStyle(.plain)
        }
        .padding(4)
        .background(MateTheme.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .padding(.horizontal)
    }

    private var freeSlotsSection: some View {
        let suggestions = availabilityEngine.suggestOptimalSlots(
            existingCommitments: scheduledBlocks,
            preferences: UserPreference.load(),
            targetDate: targetDate,
            maxSlots: 4
        )

        return Group {
            if suggestions.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "calendar.badge.clock")
                        .font(.system(size: 38))
                        .foregroundStyle(MateTheme.silverMuted)
                    Text("Today's schedule is fully booked")
                        .font(.subheadline.bold())
                        .foregroundStyle(MateTheme.opticWhite)
                    Text("No open slots longer than 30 minutes during work hours. Maximize your focus on existing commitments.")
                        .font(.caption)
                        .foregroundStyle(MateTheme.slateDim)
                        .multilineTextAlignment(.center)
                }
                .padding(24)
                .frame(maxWidth: .infinity)
                .background(MateTheme.cardBackground)
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(MateTheme.microBorder, lineWidth: 1))
            } else {
                ForEach(suggestions) { item in
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text(item.type.rawValue.uppercased())
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(badgeColor(for: item.type).opacity(0.2))
                                .foregroundStyle(badgeColor(for: item.type))
                                .clipShape(Capsule())

                            Spacer()

                            Text("\(Int(item.slot.duration / 60)) mins")
                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                                .foregroundStyle(MateTheme.silverMuted)
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            Text("\(item.slot.startTime.formatted(date: .omitted, time: .shortened)) – \(item.slot.endTime.formatted(date: .omitted, time: .shortened))")
                                .font(.title3.bold())
                                .foregroundStyle(MateTheme.opticWhite)

                            Text(item.subtitle)
                                .font(.caption)
                                .lineSpacing(2)
                                .foregroundStyle(MateTheme.silverMuted)
                        }

                        Divider().background(MateTheme.microBorder)

                        HStack(spacing: 10) {
                            Button {
                                scheduleMeetingInSlot(item.slot)
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "calendar.badge.plus")
                                    Text("Schedule Meeting")
                                        .font(.caption.bold())
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .background(MateTheme.opticWhite)
                                .foregroundStyle(MateTheme.pureBlack)
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                            }
                            .buttonStyle(.plain)

                            Button {
                                assignPriorityTaskToSlot(item.slot)
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "checklist")
                                    Text("Assign Focus Task")
                                        .font(.caption.bold())
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .background(MateTheme.elevatedCard)
                                .foregroundStyle(MateTheme.opticWhite)
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                                .overlay(RoundedRectangle(cornerRadius: 10).stroke(MateTheme.microBorder, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(16)
                    .background(MateTheme.cardBackground)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(MateTheme.microBorder, lineWidth: 1))
                }
            }
        }
    }

    private var smartSuggestionsSection: some View {
        let smartSuggestions = availabilityEngine.generateSmartSuggestions(
            tasks: tasks,
            existingCommitments: scheduledBlocks,
            preferences: UserPreference.load(),
            targetDate: targetDate
        )

        return Group {
            if smartSuggestions.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 38))
                        .foregroundStyle(Color.green)
                    Text("Schedule is optimally organized")
                        .font(.subheadline.bold())
                        .foregroundStyle(MateTheme.opticWhite)
                    Text("No conflicts detected. Urgent tasks are scheduled or assigned reminders.")
                        .font(.caption)
                        .foregroundStyle(MateTheme.slateDim)
                        .multilineTextAlignment(.center)
                }
                .padding(24)
                .frame(maxWidth: .infinity)
                .background(MateTheme.cardBackground)
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(MateTheme.microBorder, lineWidth: 1))
            } else {
                ForEach(smartSuggestions) { suggestion in
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 10) {
                            Image(systemName: suggestion.iconName)
                                .font(.system(size: 18))
                                .foregroundStyle(suggestionColor(for: suggestion.kind))
                                .frame(width: 24, height: 24)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(suggestion.title)
                                    .font(.subheadline.bold())
                                    .foregroundStyle(MateTheme.opticWhite)
                                Text(suggestion.detail)
                                    .font(.caption)
                                    .lineSpacing(2)
                                    .foregroundStyle(MateTheme.silverMuted)
                            }
                        }

                        Button {
                            applySmartSuggestion(suggestion)
                        } label: {
                            HStack(spacing: 6) {
                                Text(suggestion.actionTitle)
                                    .font(.caption.bold())
                                Image(systemName: "arrow.right")
                                    .font(.caption2)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(MateTheme.elevatedCard)
                            .foregroundStyle(MateTheme.opticWhite)
                            .clipShape(Capsule())
                            .overlay(Capsule().stroke(MateTheme.microBorder, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(MateTheme.cardBackground)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(MateTheme.microBorder, lineWidth: 1))
                }
            }
        }
    }

    private func badgeColor(for type: FreeSlotType) -> Color {
        switch type {
        case .focusDeepWork: return .orange
        case .meetingWindow: return .blue
        case .quickCatchup: return .purple
        case .buffer: return .green
        }
    }

    private func suggestionColor(for kind: SuggestionKind) -> Color {
        switch kind {
        case .freeTime: return .yellow
        case .scheduleMeeting: return .blue
        case .reschedule: return .orange
        case .reminder: return .red
        case .reallocatePriority: return .purple
        }
    }

    private func scheduleMeetingInSlot(_ slot: FreeSlot) {
        #if canImport(UIKit)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        #endif
        let newBlock = TimeBlock(
            title: "New Meeting",
            startTime: slot.startTime,
            endTime: slot.endTime,
            isLocked: true,
            category: "Meeting"
        )
        onScheduleMeeting(newBlock)
        withAnimation {
            toastBanner = "✓ Scheduled meeting at \(slot.startTime.formatted(date: .omitted, time: .shortened))"
        }
    }

    private func assignPriorityTaskToSlot(_ slot: FreeSlot) {
        #if canImport(UIKit)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        #endif
        let topTask = tasks.first { $0.status != .completed }
        let title = topTask?.title ?? "Deep Focus Session"
        let newBlock = TimeBlock(
            taskId: topTask?.id,
            title: title,
            startTime: slot.startTime,
            endTime: slot.endTime,
            isLocked: false,
            category: topTask?.category ?? "Deep Work"
        )
        onScheduleMeeting(newBlock)
        withAnimation {
            toastBanner = "✓ Scheduled '\(title)' at \(slot.startTime.formatted(date: .omitted, time: .shortened))"
        }
    }

    private func applySmartSuggestion(_ suggestion: SmartSuggestion) {
        #if canImport(UIKit)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        #endif

        switch suggestion.kind {
        case .scheduleMeeting:
            if let start = suggestion.suggestedStartTime, let end = suggestion.suggestedEndTime {
                let task = tasks.first { $0.id == suggestion.targetTaskId }
                let newBlock = TimeBlock(
                    taskId: task?.id,
                    title: task?.title ?? "Meeting",
                    startTime: start,
                    endTime: end,
                    isLocked: true,
                    category: "Meeting"
                )
                onScheduleMeeting(newBlock)
                withAnimation { toastBanner = "✓ Scheduled: \(newBlock.title)" }
            }

        case .reschedule:
            if let blockId = suggestion.targetBlockId, let newStart = suggestion.suggestedStartTime, let newEnd = suggestion.suggestedEndTime {
                if let idx = scheduledBlocks.firstIndex(where: { $0.id == blockId }) {
                    scheduledBlocks[idx].startTime = newStart
                    scheduledBlocks[idx].endTime = newEnd
                    scheduledBlocks.sort { $0.startTime < $1.startTime }
                    withAnimation { toastBanner = "✓ Rescheduled to \(newStart.formatted(date: .omitted, time: .shortened))" }
                }
            } else if let newStart = suggestion.suggestedStartTime {
                for i in 0..<tasks.count where tasks[i].status != .completed {
                    tasks[i].deadline = newStart
                }
                withAnimation { toastBanner = "✓ Deferred pending tasks to tomorrow morning" }
            }

        case .reminder:
            if let taskId = suggestion.targetTaskId, let task = tasks.first(where: { $0.id == taskId }) {
                let reminderDate = suggestion.suggestedStartTime ?? Date().addingTimeInterval(15 * 60)
                NotificationManager.shared.scheduleTaskReminder(title: task.title, reminderDate: reminderDate, id: taskId)
                withAnimation { toastBanner = "✓ Reminder set: \(task.title)" }
            }

        case .reallocatePriority:
            let result = schedulingEngine.reallocateTasksByPriority(
                tasks: tasks,
                existingCommitments: scheduledBlocks,
                preferences: UserPreference.load(),
                targetDate: targetDate
            )
            tasks = result.reallocatedTasks
            let existingLocked = scheduledBlocks.filter { $0.isLocked || $0.isAllDay }
            let newPlanned = result.proposal.scheduledBlocks.filter { block in
                !existingLocked.contains { $0.title == block.title && $0.startTime == block.startTime }
            }
            scheduledBlocks = (existingLocked + newPlanned).sorted { $0.startTime < $1.startTime }
            withAnimation { toastBanner = "✓ Schedule prioritized (Urgent → High → Med → Low)" }

        case .freeTime:
            if let start = suggestion.suggestedStartTime, let end = suggestion.suggestedEndTime {
                scheduleMeetingInSlot(FreeSlot(startTime: start, endTime: end))
            }
        }
    }
}

public struct ShareAvailabilitySheet: View {
    @Environment(\.dismiss) private var dismiss
    public let message: String
    @State private var copied: Bool = false

    public var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                VStack(spacing: 8) {
                    Image(systemName: "calendar.badge.clock")
                        .font(.system(size: 44))
                        .foregroundStyle(.white)
                    Text("Your Available Times")
                        .font(.title2.bold())
                        .foregroundStyle(.white)
                    Text("Calculated from open gaps in your calendar. Ready to send via Zalo, iMessage, or Email.")
                        .font(.subheadline)
                        .foregroundStyle(.gray)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)
                }

                Text(message)
                    .font(.body)
                    .padding()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(MateTheme.cardBackground)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12).stroke(MateTheme.microBorder, lineWidth: 1)
                    )
                    .padding(.horizontal)

                Spacer()

                VStack(spacing: 12) {
                    ShareLink(item: message) {
                        HStack(spacing: 8) {
                            Image(systemName: "square.and.arrow.up")
                            Text("Share via Messages / Apps")
                                .font(.headline)
                        }
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(MateTheme.opticWhite)
                        .foregroundStyle(MateTheme.pureBlack)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                    }

                    Button {
                        #if canImport(UIKit)
                        UIPasteboard.general.string = message
                        #elseif canImport(AppKit)
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(message, forType: .string)
                        #endif
                        withAnimation { copied = true }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                            dismiss()
                        }
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: copied ? "checkmark" : "doc.on.doc")
                            Text(copied ? "Copied to Clipboard!" : "Copy Availability Message")
                                .font(.subheadline.bold())
                        }
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(copied ? Color.green : MateTheme.elevatedCard)
                        .foregroundStyle(copied ? Color.white : MateTheme.silverMuted)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14).stroke(MateTheme.microBorder, lineWidth: 1)
                        )
                    }
                }
                .padding(.horizontal)
                .padding(.bottom)
            }
            .background(MateTheme.pureBlack.ignoresSafeArea())
            .navigationTitle("Share Free Time")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                        .foregroundStyle(.white)
                }
            }
        }
    }
}

public struct WeeklyInsightsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var showingPaywall: Bool = false

    public let tasks: [TaskItem]
    public let scheduledBlocks: [TimeBlock]

    private let calendar = Calendar.current
    private let storeKit = StoreKitManager.shared

    public init(tasks: [TaskItem], scheduledBlocks: [TimeBlock]) {
        self.tasks = tasks
        self.scheduledBlocks = scheduledBlocks
    }

    private var sevenDaysAgo: Date {
        calendar.date(byAdding: .day, value: -6, to: calendar.startOfDay(for: Date())) ?? Date()
    }

    private var completedTodayCount: Int {
        tasks.filter { $0.status == .completed && calendar.isDateInToday($0.updatedAt) }.count
    }

    private var completedWeekCount: Int {
        tasks.filter { $0.status == .completed && $0.updatedAt >= sevenDaysAgo }.count
    }

    private var focusHoursThisWeek: Double {
        let totalSeconds = scheduledBlocks
            .filter { !$0.isAllDay && $0.startTime >= sevenDaysAgo && ($0.taskId != nil || !$0.isLocked) }
            .reduce(0.0) { $0 + max(0, $1.duration) }
        return totalSeconds / 3600.0
    }

    private var emailRepliesHandled: Int {
        tasks.filter { $0.status == .completed && $0.category == "Email Reply" && $0.updatedAt >= sevenDaysAgo }.count
    }

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("ON-DEVICE PRODUCTIVITY")
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .tracking(1.4)
                            .foregroundStyle(MateTheme.silverMuted)
                        Text("Weekly Insights")
                            .font(.system(size: 28, weight: .bold))
                            .foregroundStyle(MateTheme.opticWhite)
                        Text("100% deterministic local stats from your device. Zero telemetry.")
                            .font(.caption)
                            .foregroundStyle(MateTheme.silverMuted)
                    }

                    // Today's Progress (Always visible)
                    insightCard(
                        icon: "checkmark.circle.fill",
                        iconColor: .green,
                        label: "COMPLETED TODAY",
                        value: "\(completedTodayCount)",
                        detail: completedTodayCount == 1 ? "task finished today" : "tasks finished today"
                    )

                    if storeKit.isPro {
                        insightCard(
                            icon: "calendar.badge.checkmark",
                            iconColor: MateTheme.assistantPulse,
                            label: "LAST 7 DAYS",
                            value: "\(completedWeekCount)",
                            detail: completedWeekCount == 1 ? "task completed this week" : "tasks completed this week"
                        )

                        insightCard(
                            icon: "timer",
                            iconColor: Color.yellow,
                            label: "FOCUS HOURS SCHEDULED",
                            value: String(format: "%.1f hrs", focusHoursThisWeek),
                            detail: "Deep work & planned blocks this week"
                        )

                        insightCard(
                            icon: "envelope.fill",
                            iconColor: MateTheme.opticWhite,
                            label: "EMAIL REPLIES HANDLED",
                            value: "\(emailRepliesHandled)",
                            detail: "Follow-ups completed in the last 7 days"
                        )
                    } else {
                        VStack(spacing: 14) {
                            Image(systemName: "lock.fill")
                                .font(.system(size: 24))
                                .foregroundStyle(MateTheme.opticWhite)
                            Text("7-Day Trends & Focus Hours")
                                .font(.headline)
                                .foregroundStyle(MateTheme.opticWhite)
                            Text("Upgrade to Mate Pro to unlock 7-day completion trends, scheduled focus hours, and email follow-up stats.")
                                .font(.caption)
                                .foregroundStyle(MateTheme.silverMuted)
                                .multilineTextAlignment(.center)
                            Button {
                                showingPaywall = true
                            } label: {
                                Text("Unlock 7-Day Insights")
                                    .font(.subheadline.bold())
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 12)
                                    .background(MateTheme.opticWhite)
                                    .foregroundStyle(MateTheme.pureBlack)
                                    .clipShape(RoundedRectangle(cornerRadius: 12))
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(20)
                        .frame(maxWidth: .infinity)
                        .background(MateTheme.cardBackground)
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                        .overlay(RoundedRectangle(cornerRadius: 16).stroke(MateTheme.microBorder, lineWidth: 1))
                    }
                }
                .padding()
            }
            .background(MateTheme.pureBlack.ignoresSafeArea())
            .navigationTitle("Insights")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                        .foregroundStyle(MateTheme.silverMuted)
                }
            }
            .sheet(isPresented: $showingPaywall) {
                PaywallView(featureContext: "Unlock Mate Pro for 7-day productivity insights and weekly time-saved trends.")
            }
        }
    }

    private func insightCard(
        icon: String,
        iconColor: Color,
        label: String,
        value: String,
        detail: String
    ) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 22))
                .foregroundStyle(iconColor)
                .frame(width: 36, height: 36)
                .background(MateTheme.elevatedCard)
                .clipShape(RoundedRectangle(cornerRadius: 10))

            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .tracking(1)
                    .foregroundStyle(MateTheme.silverMuted)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(MateTheme.slateDim)
            }

            Spacer()

            Text(value)
                .font(.system(size: 22, weight: .bold, design: .monospaced))
                .foregroundStyle(MateTheme.opticWhite)
        }
        .padding(16)
        .background(MateTheme.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(MateTheme.microBorder, lineWidth: 1))
    }
}
