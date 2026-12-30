import Foundation
import Testing
import ProjectsCore
import ProjectsData
@testable import Projects

@Suite("Task clipboard")
struct TaskClipboardTests {
    @Test("Pasted text becomes one title per line, without list markers")
    func titlesFromText() {
        let text = "Angebot schicken\n\n- Rechnung prüfen\n  * Anna anrufen  \n[ ] Bericht\n- [x] Erledigt\n• Punkt"
        #expect(PastedTasks.titles(in: text) == ["Angebot schicken", "Rechnung prüfen", "Anna anrufen", "Bericht", "Erledigt", "Punkt"])
        #expect(PastedTasks.titles(in: " \n\t\n").isEmpty)
    }

    @Test("A copied task is pasted as a copy with its subtasks into the chosen column")
    func pastingACopiedTask() throws {
        let dependencies = AppDependencies.makeInMemory(seed: false)
        let workspace = try dependencies.workspaces.create(name: "W")
        let source = try dependencies.projects.create(ProjectDraft(name: "Source"), in: workspace)
        let target = try dependencies.projects.create(ProjectDraft(name: "Target"), in: workspace)
        let original = try dependencies.tasks.create(TaskDraft(title: "Plan", priority: .high), in: source)
        let done = try dependencies.tasks.addSubtask(to: original, title: "Step 1")
        try dependencies.tasks.toggleSubtask(done)
        try dependencies.tasks.addSubtask(to: original, title: "Step 2")
        let column = try #require(target.sortedColumns.last)

        let paster = TaskPaster(tasks: dependencies.tasks)
        let created = try paster.paste([.task(original.id), .text("Neu\nAuch neu")], into: target, column: column)

        #expect(created.map(\.title) == ["Plan", "Neu", "Auch neu"])
        #expect(created.allSatisfy { $0.project?.id == target.id && $0.column?.id == column.id })
        let copy = try #require(created.first)
        #expect(copy.id != original.id)
        #expect(copy.priority == .high)
        #expect(copy.sortedSubtasks.map(\.title) == ["Step 1", "Step 2"])
        #expect(copy.sortedSubtasks.map(\.isCompleted) == [true, false])
        #expect(source.taskList.count == 1, "The original stays where it was")
    }

    @Test("Links to tasks that no longer exist are skipped")
    func missingTasksAreSkipped() throws {
        let dependencies = AppDependencies.makeInMemory(seed: false)
        let workspace = try dependencies.workspaces.create(name: "W")
        let project = try dependencies.projects.create(ProjectDraft(name: "P"), in: workspace)

        let created = try TaskPaster(tasks: dependencies.tasks).paste([.task(UUID())], into: project, column: nil)

        #expect(created.isEmpty)
        #expect(project.taskList.isEmpty)
    }

    @Test("Only task links are read as tasks; other URLs are text")
    func deepLinksAreRecognized() throws {
        let id = UUID()
        #expect(PastedTasks(url: DeepLink.task(id).url) == .task(id))
        #expect(PastedTasks(url: try #require(URL(string: "https://example.com"))) == .text("https://example.com"))
    }
}
