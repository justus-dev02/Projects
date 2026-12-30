import Foundation
import SwiftData
import Testing
import ProjectsCore
import ProjectsData
@testable import Projects

/// Apple Reminders without EventKit.
private final class FakeRemindersClient: RemindersClient {
    var grantsAccess = true
    var tasksByList: [String: [ImportedTask]] = [:]

    func requestAccess() async throws -> Bool { grantsAccess }

    func lists() -> [ReminderList] {
        tasksByList.keys.sorted().map { ReminderList(id: $0, title: $0) }
    }

    func reminders(inLists ids: Set<String>, includeCompleted: Bool) async -> [ImportedTask] {
        ids.sorted().flatMap { tasksByList[$0] ?? [] }.filter { includeCompleted || !$0.isCompleted }
    }
}

@Suite("ImportModel")
struct ImportModelTests {
    /// Tasks as the store has them. The import saves on the background store; a fetch reads them
    /// like a view's `@Query` does.
    private func storedTasks(_ dependencies: AppDependencies, in project: Project) throws -> [TaskItem] {
        let projectID = project.id
        return try dependencies.container.mainContext.fetch(FetchDescriptor<TaskItem>(predicate: #Predicate { $0.project?.id == projectID }))
    }

    private func makeFixture(reminders: FakeRemindersClient = FakeRemindersClient()) throws -> (AppDependencies, Project, ImportModel) {
        let dependencies = AppDependencies.makeInMemory(seed: false)
        let workspace = try dependencies.workspaces.create(name: "W")
        let project = try dependencies.projects.create(ProjectDraft(name: "Inbox"), in: workspace)
        let model = ImportModel(
            backgroundWork: dependencies.backgroundWork, projects: dependencies.projects, reminders: reminders,
            errors: dependencies.errors, toasts: dependencies.toasts
        )
        return (dependencies, project, model)
    }

    @Test("A CSV file is read, previewed and imported into the chosen project")
    func csvFile() async throws {
        let (dependencies, project, model) = try makeFixture()
        let url = URL.temporaryDirectory.appending(path: "import-\(UUID().uuidString).csv")
        try Data("Title,Priority,Labels\nPay rent,High,home\n,Low,\n".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }

        await model.readFile(at: url)
        #expect(model.foundTasks.map(\.title) == ["Pay rent"])
        #expect(model.skippedRows == 1)
        #expect(model.projectID == project.id)

        #expect(await model.runImport())
        #expect(model.foundTasks.isEmpty)
        let task = try #require(try storedTasks(dependencies, in: project).first)
        #expect(task.title == "Pay rent")
        #expect(task.priority == .high)
        #expect(task.sortedLabels.map(\.name) == ["home"])
        #expect(dependencies.toasts.current != nil)
    }

    @Test("Reminders are read from the chosen lists")
    func reminders() async throws {
        let client = FakeRemindersClient()
        client.tasksByList = [
            "Einkauf": [ImportedTask(title: "Milch"), ImportedTask(title: "Brot", isCompleted: true)],
            "Arbeit": [ImportedTask(title: "Bericht")],
        ]
        let (dependencies, project, model) = try makeFixture(reminders: client)
        model.source = .reminders

        await model.loadReminderLists()
        #expect(model.reminderLists.map(\.title) == ["Arbeit", "Einkauf"])
        model.selectedListIDs = ["Einkauf"]
        await model.readReminders()
        #expect(model.foundTasks.map(\.title) == ["Milch"], "Completed reminders are left out by default")

        await model.runImport()
        #expect(try storedTasks(dependencies, in: project).map(\.title) == ["Milch"])
    }

    @Test("Denied access is explained")
    func deniedAccess() async throws {
        let client = FakeRemindersClient()
        client.grantsAccess = false
        let (dependencies, _, model) = try makeFixture(reminders: client)

        await model.loadReminderLists()

        #expect(model.reminderLists.isEmpty)
        #expect(dependencies.errors.current != nil)
    }

    @Test("Reminder values map to task fields")
    func reminderMapping() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        let allDay = EventKitRemindersClient.importedTask(
            title: "Steuer", notes: "Belege", priority: 1, due: DateComponents(year: 2026, month: 12, day: 24),
            isCompleted: false, calendar: calendar
        )
        #expect(allDay.priority == .high)
        #expect(allDay.details == "Belege")
        #expect(allDay.dueDate == calendar.date(from: DateComponents(year: 2026, month: 12, day: 24, hour: DueDateDefaults.hour)))

        let timed = EventKitRemindersClient.importedTask(
            title: "Call", notes: "", priority: 9, due: DateComponents(year: 2026, month: 12, day: 24, hour: 9, minute: 30),
            isCompleted: true, calendar: calendar
        )
        #expect(timed.priority == .low)
        #expect(timed.isCompleted)
        #expect(timed.dueDate == calendar.date(from: DateComponents(year: 2026, month: 12, day: 24, hour: 9, minute: 30)))
        #expect(EventKitRemindersClient.importedTask(title: "x", notes: "", priority: 0, due: nil, isCompleted: false, calendar: calendar).priority == .medium)
    }
}
