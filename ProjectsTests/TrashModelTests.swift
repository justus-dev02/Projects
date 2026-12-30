import Foundation
import SwiftData
import Testing
import ProjectsCore
import ProjectsData
@testable import Projects

@Suite("TrashModel")
struct TrashModelTests {
    @Test("Deleting with undo, then restoring from the trash, brings the task back once")
    func deleteAndRestore() throws {
        let dependencies = AppDependencies.makeInMemory(seed: false)
        let workspace = try dependencies.workspaces.create(name: "W")
        let project = try dependencies.projects.create(ProjectDraft(name: "P"), in: workspace)
        let task = try dependencies.tasks.create(TaskDraft(title: "Report"), in: project)
        let id = task.id
        dependencies.deletion.delete([task], undoManager: nil)
        let entry = try #require(try dependencies.trash.entries().first)
        let model = dependencies.makeTrashModel()

        #expect(model.canRestoreInPlace(entry))
        model.restore(entry)

        #expect(try dependencies.tasks.task(id: id) != nil)
        #expect(try dependencies.trash.entries().isEmpty)
        #expect(dependencies.toasts.current != nil)
    }

    @Test("A task whose project is gone asks for another project")
    func restoreAsksForAProject() throws {
        let dependencies = AppDependencies.makeInMemory(seed: false)
        let workspace = try dependencies.workspaces.create(name: "W")
        let project = try dependencies.projects.create(ProjectDraft(name: "Old"), in: workspace)
        let other = try dependencies.projects.create(ProjectDraft(name: "New"), in: workspace)
        let task = try dependencies.tasks.create(TaskDraft(title: "Orphan"), in: project)
        dependencies.deletion.delete([task], undoManager: nil)
        try dependencies.projects.delete(project)
        let entry = try #require(try dependencies.trash.entries().first)
        let model = dependencies.makeTrashModel()

        model.restore(entry)
        #expect(model.entryNeedingProject?.id == entry.id)
        #expect(model.restoreTargets().map(\.id) == [other.id])

        model.restore(entry, into: other)
        #expect(model.entryNeedingProject == nil)
        #expect(other.taskList.map(\.title) == ["Orphan"])
    }
}
