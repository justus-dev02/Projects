import Foundation
import SwiftData
import Testing
import ProjectsCore
@testable import ProjectsData

@Suite("TaskQueries")
struct QueryTests {
    /// Builds a varied, reproducible data set.
    private func seedVariedTasks(_ stack: TestStack, count: Int = 120) throws -> [TaskItem] {
        let (workspace, project) = try stack.makeProject()
        try stack.workspaces.createLabel(in: workspace, name: "Kundenprojekt", colorHex: "#000000")
        let labels = workspace.sortedLabels
        var generator = SeededGenerator(seed: 42)
        var tasks: [TaskItem] = []
        let words = ["Rechnung", "Über", "Design", "API", "Meeting", "Bug", "Release"]
        for index in 0..<count {
            let dayOffset = Int.random(in: -10...10, using: &generator)
            let hasDue = Bool.random(using: &generator)
            var draft = TaskDraft(
                title: "\(words.randomElement(using: &generator)!) \(index)",
                details: Bool.random(using: &generator) ? "Notizen zur Übersicht" : "",
                priority: TaskPriority.allCases.randomElement(using: &generator)!,
                dueDate: hasDue ? stack.date(dayOffset: dayOffset, hour: Int.random(in: 0...23, using: &generator)) : nil
            )
            if Bool.random(using: &generator) {
                draft.labelIDs = [labels.randomElement(using: &generator)!.id]
            }
            if Int.random(in: 0..<4, using: &generator) == 0 {
                draft.personNames = ["Anna"]
            }
            let task = try stack.tasks.create(draft, in: project)
            if Int.random(in: 0..<4, using: &generator) == 0 {
                try stack.tasks.addSubtask(to: task, title: "Entwurf prüfen")
            }
            if Int.random(in: 0..<4, using: &generator) == 0 {
                try stack.tasks.addComment(to: task, text: "Protokoll vom Montag")
            }
            let status = TaskStatus.allCases.randomElement(using: &generator)!
            if status != .todo {
                try stack.tasks.setStatus(task, to: status)
            }
            tasks.append(task)
        }
        return tasks
    }

    @Test("Store predicates agree with the in-memory reference filter", arguments: [
        TaskFilter.all,
        TaskFilter(searchText: "uber"),
        TaskFilter(searchText: "übersicht"),
        TaskFilter(searchText: "entwurf"),
        TaskFilter(searchText: "protokoll"),
        TaskFilter(searchText: "anna"),
        TaskFilter(searchText: "kunden"),
        TaskFilter(statuses: [.inProgress, .review]),
        TaskFilter(priorities: [.urgent, .low]),
        TaskFilter(due: .today),
        TaskFilter(due: .overdue),
        TaskFilter(due: .next7Days, includeCompleted: false),
        TaskFilter(due: .noDueDate),
        TaskFilter(searchText: "bug", statuses: [.todo], priorities: [.high, .urgent], due: .next7Days),
    ])
    func predicateMatchesReference(filter: TaskFilter) throws {
        let stack = try TestStack()
        let all = try seedVariedTasks(stack)

        let descriptor = TaskQueries.descriptor(filter: filter, sort: .createdAt, now: stack.now, calendar: stack.calendar)
        let fromStore = Set(try stack.context.fetch(descriptor).map(\.id))
        let reference = Set(all.filter { filter.matches($0, now: stack.now, calendar: stack.calendar) }.map(\.id))

        #expect(fromStore == reference)
    }

    @Test("Label filters run in the store and agree with the reference filter", arguments: [1, 2])
    func labelPredicateMatchesReference(labelCount: Int) throws {
        let stack = try TestStack()
        let all = try seedVariedTasks(stack)
        let labelIDs = try #require(all.first?.project?.workspace?.sortedLabels).prefix(labelCount).map(\.id)

        for base in [TaskFilter.all, TaskFilter(statuses: [.todo, .done], due: .next7Days)] {
            var filter = base
            filter.labelIDs = Set(labelIDs)
            let descriptor = TaskQueries.descriptor(filter: filter, sort: .createdAt, now: stack.now, calendar: stack.calendar)
            let fromStore = Set(try stack.context.fetch(descriptor).map(\.id))
            let reference = Set(all.filter { filter.matches($0, now: stack.now, calendar: stack.calendar) }.map(\.id))

            #expect(!reference.isEmpty || base != .all, "The data set has labelled tasks")
            #expect(fromStore == reference)
        }
    }

    @Test("Pages with a label filter are full: the limit counts matching tasks only")
    func labelFilterPagesAreFull() throws {
        let stack = try TestStack()
        let (workspace, project) = try stack.makeProject()
        let label = try #require(workspace.sortedLabels.first)
        for index in 0..<30 {
            // Every third task carries the label, so filtering after the fetch would leave gaps.
            let labelIDs: Set<UUID> = index.isMultiple(of: 3) ? [label.id] : []
            _ = try stack.tasks.create(TaskDraft(title: "Task \(index)", labelIDs: labelIDs), in: project)
        }
        let filter = TaskFilter(labelIDs: [label.id])

        let page = try stack.context.fetch(TaskQueries.descriptor(filter: filter, sort: .createdAt, now: stack.now, calendar: stack.calendar, limit: 5))
        let all = try stack.context.fetch(TaskQueries.descriptor(filter: filter, sort: .createdAt, now: stack.now, calendar: stack.calendar))

        #expect(page.count == 5)
        #expect(page.allSatisfy { $0.labelIDs.contains(label.id) })
        #expect(all.count == 10)
    }

    @Test func projectScope() throws {
        let stack = try TestStack()
        let (_, first) = try stack.makeProject(name: "First")
        let (_, second) = try stack.makeProject(name: "Second")
        _ = try stack.tasks.create(TaskDraft(title: "A"), in: first)
        _ = try stack.tasks.create(TaskDraft(title: "B"), in: second)

        let descriptor = TaskQueries.descriptor(filter: .all, sort: .title, projectID: second.id, now: stack.now, calendar: stack.calendar)
        #expect(try stack.context.fetch(descriptor).map(\.title) == ["B"])
    }

    @Test func dueDateSortPutsMissingDatesLast() throws {
        let stack = try TestStack()
        let (_, project) = try stack.makeProject()
        _ = try stack.tasks.create(TaskDraft(title: "None"), in: project)
        _ = try stack.tasks.create(TaskDraft(title: "Later", dueDate: stack.date(dayOffset: 5)), in: project)
        _ = try stack.tasks.create(TaskDraft(title: "Sooner", dueDate: stack.date(dayOffset: 1)), in: project)

        let descriptor = TaskQueries.descriptor(filter: .all, sort: .dueDate, now: stack.now, calendar: stack.calendar)
        let sorted = TaskQueries.finalize(try stack.context.fetch(descriptor), sort: .dueDate)
        #expect(sorted.map(\.title) == ["Sooner", "Later", "None"])
    }

    @Test func prioritySortIsByUrgency() throws {
        let stack = try TestStack()
        let (_, project) = try stack.makeProject()
        for priority in [TaskPriority.low, .urgent, .medium, .high] {
            _ = try stack.tasks.create(TaskDraft(title: priority.title, priority: priority), in: project)
        }
        let descriptor = TaskQueries.descriptor(filter: .all, sort: .priority, now: stack.now, calendar: stack.calendar)
        #expect(try stack.context.fetch(descriptor).map(\.priority) == [.urgent, .high, .medium, .low])
    }

    @Test func dashboardSummaryAndLists() throws {
        let stack = try TestStack()
        let (_, project) = try stack.makeProject()
        _ = try stack.tasks.create(TaskDraft(title: "Overdue", dueDate: stack.date(dayOffset: -2)), in: project)
        _ = try stack.tasks.create(TaskDraft(title: "Earlier today", dueDate: stack.date(dayOffset: 0, hour: 8)), in: project)
        _ = try stack.tasks.create(TaskDraft(title: "Later today", dueDate: stack.date(dayOffset: 0, hour: 20)), in: project)
        _ = try stack.tasks.create(TaskDraft(title: "Tomorrow", dueDate: stack.date(dayOffset: 1)), in: project)
        _ = try stack.tasks.create(TaskDraft(title: "Next month", dueDate: stack.date(dayOffset: 30)), in: project)
        let doing = try stack.tasks.create(TaskDraft(title: "Doing"), in: project)
        try stack.tasks.setStatus(doing, to: .inProgress)
        let done = try stack.tasks.create(TaskDraft(title: "Done", dueDate: stack.date(dayOffset: -1)), in: project)
        try stack.tasks.setStatus(done, to: .done)

        let summary = try stack.dashboard.summary()
        #expect(summary.openTasks == 6)
        #expect(summary.overdue == 2, "Overdue and earlier today; completed tasks never count")
        #expect(summary.dueToday == 2)
        #expect(summary.inProgress == 1)
        #expect(summary.completedLast7Days == 1)

        #expect(try stack.dashboard.focusTasks().map(\.title) == ["Overdue", "Earlier today", "Later today"])
        #expect(try stack.dashboard.upcomingTasks().map(\.title) == ["Tomorrow"])
    }

    @Test("The dashboard changes by itself at midnight or when the next open task becomes overdue")
    func nextChangeIsMidnightOrNextDueDate() throws {
        let stack = try TestStack()
        let (_, project) = try stack.makeProject()
        let midnight = stack.date(dayOffset: 1, hour: 0)
        #expect(try stack.dashboard.nextChange(after: stack.now) == midnight)

        _ = try stack.tasks.create(TaskDraft(title: "Tomorrow", dueDate: stack.date(dayOffset: 1, hour: 9)), in: project)
        let done = try stack.tasks.create(TaskDraft(title: "Done", dueDate: stack.date(dayOffset: 0, hour: 13)), in: project)
        try stack.tasks.setStatus(done, to: .done)
        _ = try stack.tasks.create(TaskDraft(title: "Past", dueDate: stack.date(dayOffset: 0, hour: 8)), in: project)
        #expect(try stack.dashboard.nextChange(after: stack.now) == midnight, "Only open tasks due later than now count")

        let later = stack.date(dayOffset: 0, hour: 15)
        _ = try stack.tasks.create(TaskDraft(title: "This afternoon", dueDate: later), in: project)
        #expect(try stack.dashboard.nextChange(after: stack.now) == later)

        try stack.projects.setArchived(project, true)
        #expect(try stack.dashboard.nextChange(after: stack.now) == midnight, "Archived tasks never become overdue on the dashboard")
    }

    @Test func upcomingRemindersSkipCompletedAndPastReminders() throws {
        let stack = try TestStack()
        let (_, project) = try stack.makeProject()
        _ = try stack.tasks.create(TaskDraft(title: "Past", reminderDate: stack.date(dayOffset: -1)), in: project)
        _ = try stack.tasks.create(TaskDraft(title: "Future", reminderDate: stack.date(dayOffset: 1)), in: project)
        let done = try stack.tasks.create(TaskDraft(title: "Done", reminderDate: stack.date(dayOffset: 2)), in: project)
        try stack.tasks.setStatus(done, to: .done)

        let reminders = try stack.context.fetch(TaskQueries.upcomingReminders(now: stack.now, limit: 10))
        #expect(reminders.map(\.title) == ["Future"])
    }
}

/// A tiny deterministic random number generator (SplitMix64) for reproducible test data.
struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var mixed = state
        mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
        mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
        return mixed ^ (mixed >> 31)
    }
}

@Suite("Search")
struct SearchTests {
    @Test("The search finds tasks by subtasks, comments, labels and people", arguments: ["Entwurf", "Protokoll", "Kunden", "Jonas"])
    func searchFindsRelatedTexts(query: String) throws {
        let stack = try TestStack()
        let (workspace, project) = try stack.makeProject()
        let label = try stack.workspaces.createLabel(in: workspace, name: "Kundenprojekt", colorHex: "#000000")
        _ = try stack.tasks.create(TaskDraft(title: "Unrelated"), in: project)
        let task = try stack.tasks.create(TaskDraft(title: "Quartalsbericht", labelIDs: [label.id], personNames: ["Jonas"]), in: project)
        try stack.tasks.addSubtask(to: task, title: "Entwurf schreiben")
        try stack.tasks.addComment(to: task, text: "Protokoll anhängen")

        let found = try stack.context.fetch(TaskQueries.search(query, limit: 10))

        #expect(found.map(\.id) == [task.id])
    }
}
