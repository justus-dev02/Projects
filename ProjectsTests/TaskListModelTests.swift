import Foundation
import SwiftData
import Testing
import ProjectsCore
import ProjectsData
@testable import Projects

@Suite("TaskListModel")
struct TaskListModelTests {
    private struct Fixture {
        let dependencies: AppDependencies
        let project: Project
        let model: TaskListModel
        let defaults: UserDefaults
    }

    private func makeFixture() throws -> Fixture {
        let dependencies = AppDependencies.makeInMemory(seed: false)
        let workspace = try dependencies.workspaces.create(name: "W")
        let project = try dependencies.projects.create(ProjectDraft(name: "P"), in: workspace)
        let defaults = try #require(UserDefaults(suiteName: "TaskListModel-\(UUID().uuidString)"))
        let model = TaskListModel(
            tasks: dependencies.tasks, savedFilters: dependencies.savedFilters, deletion: dependencies.deletion,
            errors: dependencies.errors, defaults: defaults
        )
        return Fixture(dependencies: dependencies, project: project, model: model, defaults: defaults)
    }

    @Test("Changing the filter starts again at the first page")
    func filterResetsPaging() throws {
        let model = try makeFixture().model
        model.loadMore()
        #expect(model.limit == 2 * TaskListModel.pageSize)

        model.filter.searchText = "report"

        #expect(model.limit == TaskListModel.pageSize)
    }

    @Test("The sort order is remembered")
    func sortIsPersisted() throws {
        let fixture = try makeFixture()
        fixture.model.sort = .priority

        let next = TaskListModel(
            tasks: fixture.dependencies.tasks, savedFilters: fixture.dependencies.savedFilters, deletion: fixture.dependencies.deletion,
            errors: fixture.dependencies.errors, defaults: fixture.defaults
        )
        #expect(next.sort == .priority)
    }

    @Test("The page shows the limit and tells whether more tasks exist")
    func paging() throws {
        let fixture = try makeFixture()
        for index in 0..<3 {
            _ = try fixture.dependencies.tasks.create(TaskDraft(title: "Task \(index)"), in: fixture.project)
        }
        let all = try fixture.dependencies.container.mainContext.fetch(FetchDescriptor<TaskItem>())

        let page = fixture.model.page(of: Array(all.prefix(TaskListModel.pageSize + 1)))

        #expect(page.tasks.count == 3)
        #expect(!page.hasMore)
    }

    @Test("Quick filters toggle on and off")
    func quickFilters() throws {
        let model = try makeFixture().model
        model.toggle(.overdue)
        #expect(model.isActive(.overdue))
        model.toggle(.overdue)
        #expect(!model.isActive(.overdue))
    }

    @Test("Leaving selection mode clears the selection")
    func selectionMode() throws {
        let model = try makeFixture().model
        model.toggleSelecting()
        model.toggleSelection(of: UUID())
        #expect(model.selection.count == 1)

        model.toggleSelecting()

        #expect(model.selection.isEmpty)
        #expect(!model.isSelecting)
    }

    @Test("Bulk actions apply to the selected tasks and skip tasks that no longer exist")
    func bulkActions() throws {
        let fixture = try makeFixture()
        let first = try fixture.dependencies.tasks.create(TaskDraft(title: "First"), in: fixture.project)
        let second = try fixture.dependencies.tasks.create(TaskDraft(title: "Second"), in: fixture.project)
        fixture.model.selection = [first.id, second.id, UUID()]

        fixture.model.completeSelection()
        fixture.model.setPriorityOfSelection(.urgent)

        #expect(first.isCompleted && second.isCompleted)
        #expect(first.priority == .urgent && second.priority == .urgent)
        #expect(fixture.dependencies.errors.current == nil)
    }

    @Test("Bulk due dates are 17:00 of the chosen day")
    func bulkDueDate() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        let now = calendar.date(from: DateComponents(year: 2026, month: 10, day: 22, hour: 9))!

        let due = TaskListModel.dueDate(dayOffset: 1, now: now, calendar: calendar)

        #expect(due == calendar.date(from: DateComponents(year: 2026, month: 10, day: 23, hour: 17)))
    }

    @Test("Deleting the selection deletes the tasks and clears the selection")
    func deleteSelection() throws {
        let fixture = try makeFixture()
        let task = try fixture.dependencies.tasks.create(TaskDraft(title: "Gone"), in: fixture.project)
        fixture.model.selection = [task.id]

        fixture.model.deleteSelection(undoManager: nil)

        #expect(fixture.model.selection.isEmpty)
        #expect(try fixture.dependencies.tasks.task(id: task.id) == nil)
    }
}

@Suite("TaskListModel saved filters")
struct TaskListSavedFilterTests {
    @Test("Saving, applying and updating a saved filter")
    func savedFilters() throws {
        let dependencies = AppDependencies.makeInMemory(seed: false)
        let defaults = try #require(UserDefaults(suiteName: "SavedFilters-\(UUID().uuidString)"))
        let model = TaskListModel(
            tasks: dependencies.tasks, savedFilters: dependencies.savedFilters, deletion: dependencies.deletion,
            errors: dependencies.errors, defaults: defaults
        )
        model.filter.priorities = [.urgent]
        model.sort = .priority

        #expect(model.saveCurrentFilter(named: "Urgent"))
        let saved = try dependencies.savedFilters.savedFilters()
        #expect(model.matchingSavedFilter(among: saved)?.name == "Urgent")

        model.filter = TaskFilter()
        model.sort = .title
        #expect(model.matchingSavedFilter(among: saved) == nil)
        #expect(model.modifiedSavedFilter(among: saved)?.name == "Urgent")

        model.apply(try #require(saved.first))
        #expect(model.filter.priorities == [.urgent])
        #expect(model.sort == .priority)

        model.filter.due = .today
        model.updateSavedFilter(try #require(saved.first))
        #expect(saved.first?.savedDefinition?.filter.due == .today)
    }
}
