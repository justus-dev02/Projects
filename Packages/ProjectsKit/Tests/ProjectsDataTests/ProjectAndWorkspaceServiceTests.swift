import Foundation
import SwiftData
import Testing
import ProjectsCore
@testable import ProjectsData

@Suite("ProjectService and WorkspaceService")
struct ProjectAndWorkspaceServiceTests {
    @Test func newWorkspacesGetDefaultLabels() throws {
        let stack = try TestStack()
        let workspace = try stack.workspaces.create(name: "Work")
        #expect(workspace.sortedLabels.count == 4)
        #expect(workspace.sortedLabels.map(\.order) == [0, 1, 2, 3])
        let empty = try stack.workspaces.create(name: "Empty", addDefaultLabels: false)
        #expect(empty.sortedLabels.isEmpty)
    }

    @Test func archivedWorkspacesAreHiddenByDefault() throws {
        let stack = try TestStack()
        let workspace = try stack.workspaces.create(name: "Old")
        try stack.workspaces.setArchived(workspace, true)
        #expect(try stack.workspaces.workspaces().isEmpty)
        #expect(try stack.workspaces.workspaces(includeArchived: true).count == 1)
    }

    @Test func newProjectsHaveOneColumnPerStatus() throws {
        let stack = try TestStack()
        let (_, project) = try stack.makeProject()
        #expect(project.sortedColumns.map(\.status) == TaskStatus.allCases)
        #expect(project.sortedColumns.map(\.order) == [0, 1, 2, 3])
    }

    @Test func changingAColumnStatusUpdatesItsTasks() throws {
        let stack = try TestStack()
        let (_, project) = try stack.makeProject()
        let review = stack.column(project, .review)
        let task = try stack.tasks.create(TaskDraft(title: "Task"), in: project, column: review)

        try stack.projects.updateColumn(review, name: "QA", status: .done, colorHex: "#000000")

        #expect(review.name == "QA")
        #expect(task.status == .done)
        #expect(task.completedAt == stack.now)
    }

    @Test("A new column for a status collects the tasks that had no column for it")
    func newColumnCollectsWaitingTasks() throws {
        let stack = try TestStack()
        let (_, project) = try stack.makeProject()
        try stack.projects.deleteColumn(stack.column(project, .review))
        let waiting = try stack.tasks.create(TaskDraft(title: "Waiting"), in: project)
        try stack.tasks.setStatus(waiting, to: .review)
        #expect(waiting.column?.status == .todo, "No review column: the task stays in its column")

        let review = try stack.projects.addColumn(to: project, name: "Review", status: .review)

        #expect(waiting.column?.id == review.id)
        #expect(waiting.status == .review)
    }

    @Test("Deleting a column moves its tasks with sparse keys and they adopt the new column's status")
    func deletingAColumnMovesItsTasks() throws {
        let stack = try TestStack()
        let (_, project) = try stack.makeProject()
        let review = stack.column(project, .review)
        let tasks = try (1...3).map { try stack.tasks.create(TaskDraft(title: "T\($0)"), in: project, column: review) }
        let existing = try stack.tasks.create(TaskDraft(title: "Existing"), in: project)

        try stack.projects.deleteColumn(review)

        let todo = stack.column(project, .todo)
        #expect(todo.sortedTasks.map(\.title) == ["Existing", "T1", "T2", "T3"])
        #expect(tasks.allSatisfy { $0.status == .todo })
        #expect(todo.sortedTasks.map(\.order) == (0...3).map { $0 * SparseOrder.spacing })
        #expect(existing.order == 0)
    }

    @Test func reorderingColumns() throws {
        let stack = try TestStack()
        let (_, project) = try stack.makeProject()
        let done = stack.column(project, .done)
        try stack.projects.moveColumn(done, to: 0)
        #expect(project.sortedColumns.first?.id == done.id)
        try stack.projects.moveColumns(in: project, fromOffsets: IndexSet([0]), toOffset: 4)
        #expect(project.sortedColumns.last?.id == done.id)
        #expect(project.sortedColumns.map(\.order) == [0, 1, 2, 3])
    }

    @Test func choiceFieldsNeedOptionsAndClearRemovedValues() throws {
        let stack = try TestStack()
        let (_, project) = try stack.makeProject()
        #expect(throws: ProjectsError.customFieldNeedsOptions) {
            try stack.projects.addCustomField(to: project, name: "Size", type: .choice, options: [" ", ""])
        }
        let size = try stack.projects.addCustomField(to: project, name: "Size", type: .choice, options: ["S", "M", "M", " L "])
        #expect(size.options == ["S", "M", "L"])

        let task = try stack.tasks.create(TaskDraft(title: "Task"), in: project)
        try stack.tasks.setCustomFieldValue("L", for: size, on: task)
        try stack.projects.updateCustomField(size, name: "Size", options: ["S", "M"], isRequired: false)
        #expect(task.customFieldValue(for: size)?.value == "")
    }

    @Test func movingAProjectToAnotherWorkspaceDropsForeignLabels() throws {
        let stack = try TestStack()
        let (workspace, project) = try stack.makeProject()
        let target = try stack.workspaces.create(name: "Target")
        let label = try #require(workspace.sortedLabels.first)
        let task = try stack.tasks.create(TaskDraft(title: "Task", labelIDs: [label.id]), in: project)

        try stack.projects.move(project, to: target)

        #expect(project.workspace?.id == target.id)
        #expect(task.labelIDs.isEmpty)
    }

    @Test func projectStatistics() throws {
        let stack = try TestStack()
        let (_, project) = try stack.makeProject()
        let done = try stack.tasks.create(TaskDraft(title: "Done"), in: project)
        try stack.tasks.setStatus(done, to: .done)
        _ = try stack.tasks.create(TaskDraft(title: "Late", dueDate: stack.date(dayOffset: -1)), in: project)

        let stats = project.statistics(now: stack.now, calendar: stack.calendar)
        #expect(stats.total == 2)
        #expect(stats.completed == 1)
        #expect(stats.overdue == 1)
    }

    @Test func templatesCreateTasksWithSubtasks() throws {
        let stack = try TestStack()
        let (workspace, project) = try stack.makeProject()
        let template = try stack.templates.create(TemplateDraft(
            name: "Bug",
            category: .bug,
            taskTitle: "Bug: ",
            priority: .high,
            subtaskTitles: ["Reproduce", " ", "Fix"]
        ), in: workspace)
        #expect(template.subtaskTitles == ["Reproduce", "Fix"])

        let task = try stack.templates.instantiate(template, in: project)
        #expect(task.priority == .high)
        #expect(task.sortedSubtasks.map(\.title) == ["Reproduce", "Fix"])
        #expect(template.usageCount == 1)

        let fromTask = try stack.templates.create(from: task, name: "Copy")
        #expect(fromTask.subtaskTitles == ["Reproduce", "Fix"])
        #expect(workspace.sortedTemplates.count == 2)
    }
}

/// A project's columns are its own statuses; each stands for a status category (ADR 0010).
@Suite("Custom statuses")
struct CustomStatusTests {
    @Test("A task shows the name of its column and keeps it through status repairs")
    func columnNamesAreStatuses() throws {
        let stack = try TestStack()
        let (_, project) = try stack.makeProject()
        let waiting = try stack.projects.addColumn(to: project, name: "Waiting for Feedback", status: .inProgress)
        let task = try stack.tasks.create(TaskDraft(title: "Task"), in: project)

        try stack.tasks.move(task, to: waiting)

        #expect(task.status == .inProgress)
        #expect(task.statusName == "Waiting for Feedback")
        try ConsistencyService(environment: stack.environment).repair()
        #expect(task.column?.id == waiting.id, "The repair keeps a task in any column of its category")
    }

    @Test("Without a column for its status, a task shows the category")
    func fallsBackToTheCategory() throws {
        let stack = try TestStack()
        let (_, project) = try stack.makeProject()
        try stack.projects.deleteColumn(stack.column(project, .review))
        let task = try stack.tasks.create(TaskDraft(title: "Task"), in: project)
        try stack.tasks.setStatus(task, to: .review)

        #expect(task.statusName == TaskStatus.review.title)
    }

    @Test("Moving into a column respects blockers")
    func blockedTasksCannotTakeAStartedStatus() throws {
        let stack = try TestStack()
        let (_, project) = try stack.makeProject()
        let blocker = try stack.tasks.create(TaskDraft(title: "Blocker"), in: project)
        let task = try stack.tasks.create(TaskDraft(title: "Task"), in: project)
        try stack.tasks.addDependency(task, blockedBy: blocker)

        #expect(throws: ProjectsError.self) {
            try stack.tasks.move(task, to: stack.column(project, .inProgress))
        }
        #expect(task.status == .todo)
    }
}
