import Foundation
import SwiftData
import Testing
import ProjectsCore
@testable import ProjectsData

/// Archiving a project or workspace hides its tasks everywhere outside the project
/// (`docs/adr/0008-archive-and-project-status.md`).
@Suite("Archive")
struct ArchiveTests {
    enum Archived: CaseIterable, Sendable {
        case project, workspace
    }

    /// One active and one archived project, each with an overdue task that has a reminder.
    private struct Fixture {
        let stack: TestStack
        let visible: TaskItem
        let hidden: TaskItem
        let archivedProject: Project
    }

    private func makeFixture(archiving archived: Archived) throws -> Fixture {
        let stack = try TestStack()
        let (_, activeProject) = try stack.makeProject(name: "Active")
        let (otherWorkspace, archivedProject) = try stack.makeProject(name: "Archived")
        var draft = TaskDraft(title: "Report", dueDate: stack.date(dayOffset: -1), reminderDate: stack.date(dayOffset: 1))
        let visible = try stack.tasks.create(draft, in: activeProject)
        draft.title = "Report draft"
        let hidden = try stack.tasks.create(draft, in: archivedProject)
        switch archived {
        case .project: try stack.projects.setArchived(archivedProject, true)
        case .workspace: try stack.workspaces.setArchived(otherWorkspace, true)
        }
        return Fixture(stack: stack, visible: visible, hidden: hidden, archivedProject: archivedProject)
    }

    private func ids(_ descriptor: FetchDescriptor<TaskItem>, in stack: TestStack) throws -> Set<UUID> {
        Set(try stack.context.fetch(descriptor).map(\.id))
    }

    @Test("Archived tasks leave every list that spans projects", arguments: Archived.allCases)
    func crossProjectQueriesSkipArchivedTasks(archived: Archived) throws {
        let fixture = try makeFixture(archiving: archived)
        let stack = fixture.stack
        let expected: Set<UUID> = [fixture.visible.id]

        #expect(fixture.hidden.isInArchive)
        #expect(!fixture.visible.isInArchive)
        #expect(try ids(TaskQueries.descriptor(filter: .all, sort: .dueDate, now: stack.now, calendar: stack.calendar), in: stack) == expected)
        #expect(try ids(TaskQueries.search("report", limit: 10), in: stack) == expected)
        #expect(try ids(TaskQueries.overdue(now: stack.now), in: stack) == expected)
        #expect(try ids(TaskQueries.upcomingReminders(now: stack.now, limit: 10), in: stack) == expected)
        #expect(try stack.dashboard.focusTasks().map(\.id) == [fixture.visible.id])

        let summary = try stack.dashboard.summary()
        #expect(summary.openTasks == 1)
        #expect(summary.overdue == 1)
    }

    @Test("An archived project still lists its own tasks", arguments: Archived.allCases)
    func projectScopedQueriesKeepArchivedTasks(archived: Archived) throws {
        let fixture = try makeFixture(archiving: archived)
        let stack = fixture.stack
        let descriptor = TaskQueries.descriptor(
            filter: .all, sort: .dueDate, projectID: fixture.archivedProject.id, now: stack.now, calendar: stack.calendar
        )
        #expect(try ids(descriptor, in: stack) == [fixture.hidden.id])
    }

    @Test("Restoring brings the tasks back", arguments: Archived.allCases)
    func restoringShowsTasksAgain(archived: Archived) throws {
        let fixture = try makeFixture(archiving: archived)
        let stack = fixture.stack
        switch archived {
        case .project: try stack.projects.setArchived(fixture.archivedProject, false)
        case .workspace: try stack.workspaces.setArchived(try #require(fixture.archivedProject.workspace), false)
        }
        #expect(try stack.dashboard.summary().openTasks == 2)
        #expect(!fixture.hidden.isInArchive)
    }

    @Test("Archiving reports the affected tasks, so reminders, Spotlight and widgets follow", arguments: Archived.allCases)
    func archivingNotifiesTheObserver(archived: Archived) throws {
        let fixture = try makeFixture(archiving: archived)
        #expect(fixture.stack.observer.changedIDs.last == fixture.hidden.id)
    }

    @Test("Active projects exclude archived ones and projects of archived workspaces")
    func activeProjectQuery() throws {
        let stack = try TestStack()
        let (_, active) = try stack.makeProject(name: "Active")
        let (_, archived) = try stack.makeProject(name: "Archived")
        let (inArchivedWorkspace, hiddenByWorkspace) = try stack.makeProject(name: "Hidden")
        try stack.projects.setArchived(archived, true)
        try stack.workspaces.setArchived(inArchivedWorkspace, true)

        let fromStore = try stack.context.fetch(FetchDescriptor<Project>(predicate: ProjectQueries.active))
        #expect(fromStore.map(\.id) == [active.id])
        #expect(try stack.projects.activeProjects().map(\.id) == [active.id])
        #expect(hiddenByWorkspace.isInArchive)
        #expect(inArchivedWorkspace.activeProjects.map(\.id) == [hiddenByWorkspace.id], "The workspace still lists its projects")
    }

    @Test("The project status does not hide tasks; only archiving does", arguments: [ProjectStatus.onHold, .completed])
    func projectStatusKeepsTasksVisible(status: ProjectStatus) throws {
        let stack = try TestStack()
        let (_, project) = try stack.makeProject()
        let task = try stack.tasks.create(TaskDraft(title: "Task", dueDate: stack.date(dayOffset: 0)), in: project)
        try stack.projects.update(project, with: ProjectDraft(name: project.name, status: status))

        #expect(try stack.dashboard.focusTasks().map(\.id) == [task.id])
        #expect(!task.isInArchive)
    }
}
