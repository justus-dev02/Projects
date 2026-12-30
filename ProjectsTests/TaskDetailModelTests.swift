import Foundation
import Testing
import ProjectsCore
import ProjectsData
@testable import Projects

@Suite("TaskDetailModel")
struct TaskDetailModelTests {
    private struct Fixture {
        let dependencies: AppDependencies
        let project: Project
        let task: TaskItem
        let model: TaskDetailModel
    }

    private func makeFixture() throws -> Fixture {
        let dependencies = AppDependencies.makeInMemory(seed: false)
        let workspace = try dependencies.workspaces.create(name: "W")
        let project = try dependencies.projects.create(ProjectDraft(name: "P"), in: workspace)
        let task = try dependencies.tasks.create(TaskDraft(title: "Task"), in: project)
        return Fixture(dependencies: dependencies, project: project, task: task, model: dependencies.makeTaskDetailModel(for: task))
    }

    @Test("A new subtask clears the field; a rejected one keeps the text")
    func addingSubtasks() throws {
        let fixture = try makeFixture()
        fixture.model.newSubtaskTitle = "  Write tests  "
        fixture.model.addSubtask()
        #expect(fixture.task.sortedSubtasks.map(\.title) == ["Write tests"])
        #expect(fixture.model.newSubtaskTitle.isEmpty)

        let tooLong = String(repeating: "x", count: 201)
        fixture.model.newSubtaskTitle = tooLong
        fixture.model.addSubtask()
        #expect(fixture.model.newSubtaskTitle == tooLong)
        #expect(fixture.dependencies.errors.current != nil)
    }

    @Test("Blank input is not sent")
    func blankInput() throws {
        let fixture = try makeFixture()
        fixture.model.newComment = "   "
        #expect(!fixture.model.canSendComment)
        fixture.model.sendComment()
        #expect(!fixture.task.hasComments)
    }

    @Test("Blocker candidates exclude the task itself and tasks that would create a cycle")
    func blockerCandidates() throws {
        let fixture = try makeFixture()
        let other = try fixture.dependencies.tasks.create(TaskDraft(title: "Other"), in: fixture.project)
        let waiting = try fixture.dependencies.tasks.create(TaskDraft(title: "Waiting"), in: fixture.project)
        try fixture.dependencies.tasks.addDependency(waiting, blockedBy: fixture.task)

        #expect(fixture.model.blockerCandidates.map(\.id) == [other.id])
    }

    @Test("Editing a comment saves the new text")
    func editingAComment() throws {
        let fixture = try makeFixture()
        fixture.model.newComment = "First draft"
        fixture.model.sendComment()
        let comment = try #require(fixture.task.sortedComments.first)

        fixture.model.beginEditing(comment)
        fixture.model.edit?.text = "Final"
        fixture.model.saveEdit()

        #expect(comment.text == "Final")
        #expect(fixture.model.edit == nil)
        #expect(!fixture.model.isFromAnotherDevice(comment))
    }

    @Test("Numbers are read in the user's locale and stored locale independently")
    func numberFields() throws {
        let fixture = try makeFixture()
        let field = try fixture.dependencies.projects.addCustomField(to: fixture.project, name: "Budget", type: .number)

        fixture.model.setCustomNumber("1,5", for: field, locale: Locale(identifier: "de_DE"))
        #expect(fixture.model.storedValue(of: field) == "1.5")

        fixture.model.setCustomNumber("abc", for: field, locale: Locale(identifier: "de_DE"))
        #expect(fixture.model.storedValue(of: field) == "1.5", "Invalid input keeps the stored value")
        #expect(fixture.dependencies.errors.current != nil)

        fixture.model.setCustomNumber(" ", for: field)
        #expect(fixture.model.storedValue(of: field).isEmpty)
    }
}
