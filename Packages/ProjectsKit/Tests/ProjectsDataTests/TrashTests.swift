import Foundation
import SwiftData
import Testing
import ProjectsCore
@testable import ProjectsData

/// Deleted tasks go to the trash (`docs/adr/0009-trash.md`).
@Suite("Trash")
struct TrashTests {
    private var trashOf: (TestStack) -> TrashService {
        { TrashService(environment: $0.environment) }
    }

    @Test("Deleting moves the task to the trash with its attachments")
    func deletingMovesToTheTrash() throws {
        let stack = try TestStack()
        let (_, project) = try stack.makeProject()
        let task = try stack.tasks.create(TaskDraft(title: "Report"), in: project)
        _ = try stack.tasks.addSubtask(to: task, title: "Draft")
        _ = try stack.tasks.addAttachment(to: task, fileName: "a.txt", contentType: "public.plain-text", data: Data("abc".utf8))

        try stack.tasks.delete(task)

        let entries = try trashOf(stack).entries()
        #expect(try stack.count(TaskItem.self) == 0)
        #expect(try stack.count(Subtask.self) == 0, "Children live in the entry's payload, not as rows")
        #expect(entries.map(\.title) == ["Report"])
        #expect(entries.first?.projectName == project.name)
        #expect(entries.first?.attachments?.first?.data == Data("abc".utf8), "Attachments move, they are not copied")
        #expect(stack.observer.deletedIDs == [task.id])
    }

    @Test("Restoring brings the task back into its project with everything it had")
    func restoring() throws {
        let stack = try TestStack()
        let (_, project) = try stack.makeProject()
        let task = try stack.tasks.create(TaskDraft(title: "Report", personNames: ["Anna"]), in: project, column: stack.column(project, .inProgress))
        _ = try stack.tasks.addSubtask(to: task, title: "Draft")
        _ = try stack.tasks.addAttachment(to: task, fileName: "a.txt", contentType: "public.plain-text", data: Data("abc".utf8))
        let id = task.id
        try stack.tasks.delete(task)

        let restored = try #require(try trashOf(stack).restore(try trashOf(stack).entries()).first)

        #expect(restored.id == id)
        #expect(restored.status == .inProgress)
        #expect(restored.personNames == ["Anna"])
        #expect(restored.sortedSubtasks.map(\.title) == ["Draft"])
        #expect(restored.sortedAttachments.first?.data == Data("abc".utf8))
        #expect(try stack.count(TrashedTask.self) == 0)
        #expect(try stack.count(TaskAttachment.self) == 1)
        #expect(stack.observer.changedIDs.last == id)
    }

    @Test("A task whose project was deleted is restored into another project, or not at all")
    func restoringIntoAnotherProject() throws {
        let stack = try TestStack()
        let (workspace, project) = try stack.makeProject()
        let other = try stack.projects.create(ProjectDraft(name: "Other"), in: workspace)
        let task = try stack.tasks.create(TaskDraft(title: "Orphan"), in: project, column: stack.column(project, .review))
        try stack.tasks.delete(task)
        try stack.projects.delete(project)
        let entries = try trashOf(stack).entries()

        #expect(throws: ProjectsError.restoreTargetMissing(taskTitle: "Orphan")) {
            try trashOf(stack).restore(entries)
        }
        #expect(try stack.count(TrashedTask.self) == 1, "Nothing changes when the project is missing")

        let restored = try #require(try trashOf(stack).restore(entries, into: other).first)
        #expect(restored.project?.id == other.id)
        #expect(restored.status == .review)
        #expect(restored.column?.project?.id == other.id, "The task lands on the new project's board")
    }

    @Test("Emptying the trash removes entries and their attachments for good")
    func emptying() throws {
        let stack = try TestStack()
        let (_, project) = try stack.makeProject()
        let task = try stack.tasks.create(TaskDraft(title: "Gone"), in: project)
        _ = try stack.tasks.addAttachment(to: task, fileName: "a.txt", contentType: "public.plain-text", data: Data("abc".utf8))
        try stack.tasks.delete(task)

        try trashOf(stack).empty()

        #expect(try stack.count(TrashedTask.self) == 0)
        #expect(try stack.count(TaskAttachment.self) == 0)
    }

    @Test("Entries expire after the retention period")
    func expiry() throws {
        let deletion = try TestStack()
        let (_, project) = try deletion.makeProject()
        let old = try deletion.tasks.create(TaskDraft(title: "Old"), in: project)
        try deletion.tasks.delete(old)
        let entry = try #require(try trashOf(deletion).entries().first)
        entry.deletedAt = deletion.calendar.date(byAdding: .day, value: -(TrashPolicy.retentionDays + 1), to: deletion.now)!
        let recent = try deletion.tasks.create(TaskDraft(title: "Recent"), in: project)
        try deletion.tasks.delete(recent)

        #expect(try trashOf(deletion).purgeExpired() == 1)
        #expect(try trashOf(deletion).entries().map(\.title) == ["Recent"])
    }

    @Test("Days remaining count down to zero")
    func daysRemaining() throws {
        let stack = try TestStack()
        #expect(TrashPolicy.daysRemaining(deletedAt: stack.now, now: stack.now, calendar: stack.calendar) == TrashPolicy.retentionDays)
        let later = stack.calendar.date(byAdding: .day, value: 40, to: stack.now)!
        #expect(TrashPolicy.daysRemaining(deletedAt: stack.now, now: later, calendar: stack.calendar) == 0)
    }
}
