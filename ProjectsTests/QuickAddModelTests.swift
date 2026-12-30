import Foundation
import Testing
import ProjectsCore
import ProjectsData
@testable import Projects

@Suite("QuickAddModel")
struct QuickAddModelTests {
    @Test("Return adds the task, confirms it and clears the field; the project is remembered")
    func addingTasks() throws {
        let dependencies = AppDependencies.makeInMemory(seed: false)
        let workspace = try dependencies.workspaces.create(name: "W")
        let inbox = try dependencies.projects.create(ProjectDraft(name: "Inbox"), in: workspace)
        let other = try dependencies.projects.create(ProjectDraft(name: "Other"), in: workspace)
        let defaults = try #require(UserDefaults(suiteName: "QuickAdd-\(UUID().uuidString)"))
        let model = QuickAddModel(
            tasks: dependencies.tasks, projects: dependencies.projects, errors: dependencies.errors,
            toasts: dependencies.toasts, defaults: defaults, preferredProjectID: other.id
        )
        #expect(model.defaultProjectID == other.id)

        model.text = "morgen"
        #expect(!model.canAdd, "A date alone is no task")

        model.text = "Bericht schreiben morgen !1"
        #expect(model.plan?.parsed.priority == .urgent)
        #expect(model.add())
        #expect(model.text.isEmpty)
        #expect(other.taskList.map(\.title) == ["Bericht schreiben"])
        #expect(dependencies.toasts.current != nil)

        model.defaultProjectID = inbox.id
        let next = QuickAddModel(
            tasks: dependencies.tasks, projects: dependencies.projects, errors: dependencies.errors,
            toasts: dependencies.toasts, defaults: defaults
        )
        #expect(next.defaultProjectID == inbox.id)
    }
}
