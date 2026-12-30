import Foundation
import Testing
import ProjectsCore
@testable import ProjectsData

@Suite("Quick add")
struct QuickAddTests {
    @Test("A quick-add text creates a task with due date, priority and labels in the named project")
    func createsTheTask() throws {
        let stack = try TestStack()
        let (_, inbox) = try stack.makeProject(name: "Inbox")
        let (workspace, website) = try stack.makeProject(name: "Website")
        let label = try stack.workspaces.createLabel(in: workspace, name: "Kunde", colorHex: "#000000")

        let plan = try stack.tasks.quickAddPlan(for: "Angebot schicken morgen 9 Uhr !hoch #kunde @website", defaultProject: inbox)
        #expect(plan.canAdd)
        let task = try stack.tasks.quickAdd(plan)

        #expect(task.title == "Angebot schicken")
        #expect(task.project?.id == website.id)
        #expect(task.priority == .high)
        #expect(task.labelIDs == [label.id])
        #expect(task.dueDate == stack.date(dayOffset: 1, hour: 9))
    }

    @Test("Without @project the task goes to the default project; labels of other workspaces are not used")
    func defaultProjectAndLabelScope() throws {
        let stack = try TestStack()
        let (_, inbox) = try stack.makeProject(name: "Inbox")
        let (other, _) = try stack.makeProject(name: "Other")
        _ = try stack.workspaces.createLabel(in: other, name: "Fremd", colorHex: "#000000")

        let plan = try stack.tasks.quickAddPlan(for: "Notiz #fremd", defaultProject: inbox)

        #expect(plan.project?.id == inbox.id)
        #expect(plan.labelIDs.isEmpty)
        #expect(plan.parsed.title == "Notiz #fremd")
    }

    @Test("Archived projects cannot be named")
    func archivedProjects() throws {
        let stack = try TestStack()
        let (_, inbox) = try stack.makeProject(name: "Inbox")
        let (_, old) = try stack.makeProject(name: "Old")
        try stack.projects.setArchived(old, true)

        #expect(try stack.tasks.quickAddPlan(for: "Task @old", defaultProject: inbox).project?.id == inbox.id)
    }

    @Test("A text with only a date cannot be added")
    func emptyTitle() throws {
        let stack = try TestStack()
        let (_, inbox) = try stack.makeProject(name: "Inbox")
        let plan = try stack.tasks.quickAddPlan(for: "morgen", defaultProject: inbox)
        #expect(!plan.canAdd)
        #expect(throws: ProjectsError.emptyField(.taskTitle)) { try stack.tasks.quickAdd(plan) }
    }
}
