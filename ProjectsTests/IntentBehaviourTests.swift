import AppIntents
import Foundation
import SwiftData
import Testing
import ProjectsCore
import ProjectsData
@testable import Projects

@MainActor
@Suite("Intent behaviour", .serialized)
struct IntentBehaviourTests {
    private func makeContext(open: ((DeepLink) -> Void)? = nil) -> (AppDependencies, IntentContext) {
        let dependencies = AppDependencies.makeInMemory(seed: false)
        return (dependencies, IntentContext(environment: dependencies.environment, open: open))
    }

    @Test("Show Today asks the app to open the overview")
    func showToday() async throws {
        var opened: [DeepLink] = []
        let (dependencies, context) = makeContext { opened.append($0) }
        defer { withExtendedLifetime(dependencies) {} }
        let intent = ShowTodayIntent()
        intent.context = context
        _ = try await intent.perform()
        #expect(opened == [.today])
        #expect(ShowTodayIntent.openAppWhenRun)
    }

    @Test("Without a user interface (extensions) opening does nothing and does not fail")
    func openWithoutInterface() async throws {
        let (dependencies, context) = makeContext(open: nil)
        defer { withExtendedLifetime(dependencies) {} }
        let intent = ShowTodayIntent()
        intent.context = context
        _ = try await intent.perform()
    }

    @Test("Add Task reads quick-add syntax and lets an explicit due date win")
    func addTaskParsesAndHonoursExplicitDate() async throws {
        let (dependencies, context) = makeContext()
        let workspace = try dependencies.workspaces.create(name: "W")
        let project = try dependencies.projects.create(ProjectDraft(name: "Inbox"), in: workspace)
        let explicit = dependencies.environment.now().addingTimeInterval(86_400 * 20)

        let intent = AddTaskIntent()
        intent.context = context
        intent.title = "Call the dentist tomorrow !high"
        intent.project = ProjectEntity(project)
        intent.dueDate = explicit
        _ = try await intent.perform()

        let task = try #require(try dependencies.container.mainContext.fetch(FetchDescriptor<TaskItem>()).first)
        #expect(task.priority == .high)
        #expect(task.dueDate == explicit, "The explicit parameter beats the date typed in the title")
        #expect(!task.title.contains("!high"))
        #expect(task.project?.id == project.id)
    }

    @Test("Add Task keeps the whole text when quick add finds no title")
    func addTaskWithOnlyMetadata() async throws {
        let (dependencies, context) = makeContext()
        let workspace = try dependencies.workspaces.create(name: "W")
        let project = try dependencies.projects.create(ProjectDraft(name: "Inbox"), in: workspace)
        let intent = AddTaskIntent()
        intent.context = context
        intent.title = "!urgent"
        intent.project = ProjectEntity(project)
        _ = try await intent.perform()
        let task = try #require(try dependencies.container.mainContext.fetch(FetchDescriptor<TaskItem>()).first)
        #expect(!task.title.isEmpty)
    }

    @Test("Add Task reports a project that no longer exists")
    func addTaskToMissingProject() async throws {
        // The dependencies own the store; the context must not outlive them.
        let (dependencies, context) = makeContext()
        defer { withExtendedLifetime(dependencies) {} }
        let intent = AddTaskIntent()
        intent.context = context
        intent.title = "Orphan"
        intent.project = ProjectEntity(id: UUID(), name: "Gone", workspaceName: "W")
        // A do/catch keeps the call on the main actor; the main context must not be used elsewhere.
        do {
            _ = try await intent.perform()
            Issue.record("Adding to a missing project must fail")
        } catch {
            #expect(error as? ProjectsError == .notFound(.project))
        }
    }

    @Test("Looking up a missing project in the app stack returns nil")
    func missingProjectLookup() throws {
        let dependencies = AppDependencies.makeInMemory(seed: false)
        #expect(try dependencies.projects.project(id: UUID()) == nil)
        let (kept, context) = makeContext()
        defer { withExtendedLifetime(kept) {} }
        #expect(try context.projects.project(id: UUID()) == nil)
    }

    @Test("Entities describe themselves for Siri and Shortcuts")
    func entities() throws {
        let task = TaskEntity(id: UUID(), title: "Plan", projectName: "Launch", dueDate: nil, isCompleted: false)
        let done = TaskEntity(id: UUID(), title: "Plan", projectName: "Launch", dueDate: nil, isCompleted: true)
        #expect(String(localized: task.displayRepresentation.title) == "Plan")
        #expect(task.displayRepresentation.subtitle != nil)
        #expect(task.displayRepresentation.image != done.displayRepresentation.image, "Completed tasks get a different icon")
        let project = ProjectEntity(id: UUID(), name: "Launch", workspaceName: "Work")
        #expect(String(localized: project.displayRepresentation.title) == "Launch")
    }

    @Test("Entities are built from stored records")
    func entitiesFromRecords() throws {
        let dependencies = AppDependencies.makeInMemory(seed: false)
        let workspace = try dependencies.workspaces.create(name: "Work")
        let project = try dependencies.projects.create(ProjectDraft(name: "Launch"), in: workspace)
        let task = try dependencies.tasks.create(TaskDraft(title: "Plan", dueDate: .now), in: project)
        let entity = TaskEntity(task)
        #expect(entity.id == task.id && entity.title == "Plan" && entity.projectName == "Launch")
        #expect(entity.dueDate == task.dueDate)
        #expect(!entity.isCompleted)
        let projectEntity = ProjectEntity(project)
        #expect(projectEntity.workspaceName == "Work")
    }

    @Test("The app offers three shortcuts")
    func shortcuts() {
        #expect(ProjectsShortcuts.appShortcuts.count == 3)
    }
}

@Suite("Diagnostics store")
struct DiagnosticsStoreTests {
    private func makeStore() -> DiagnosticsStore {
        DiagnosticsStore(directory: URL.temporaryDirectory.appending(path: "Diagnostics-\(UUID().uuidString)", directoryHint: .isDirectory))
    }

    @Test("Payloads are stored as files and listed newest first")
    @MainActor
    func storesPayloads() throws {
        let store = makeStore()
        defer { try? FileManager.default.removeItem(at: store.directory) }
        #expect(store.reports.isEmpty)
        store.store(Data("{\"a\":1}".utf8), prefix: "diagnostic")
        store.store(Data("{\"b\":2}".utf8), prefix: "metrics")
        #expect(store.reports.count == 2)
        let names = store.reports.map(\.lastPathComponent)
        #expect(names == names.sorted(by: >))
        #expect(names.contains { $0.contains("diagnostic") } && names.contains { $0.contains("metrics") })
        #expect(!names.contains { $0.contains(":") }, "File names must be valid on every file system")
    }

    @Test("Only the latest reports are kept")
    @MainActor
    func pruning() throws {
        let store = makeStore()
        defer { try? FileManager.default.removeItem(at: store.directory) }
        try FileManager.default.createDirectory(at: store.directory, withIntermediateDirectories: true)
        for index in 0..<(DiagnosticsStore.maximumFiles + 5) {
            let name = String(format: "2020-01-01-%03d.json", index)
            try Data("{}".utf8).write(to: store.directory.appending(path: name))
        }
        store.store(Data("{}".utf8), prefix: "diagnostic")
        #expect(store.reports.count == DiagnosticsStore.maximumFiles)
        #expect(store.reports.first?.lastPathComponent.hasPrefix("20") == true)
    }

    @Test("Deleting removes every report")
    @MainActor
    func deleteAll() {
        let store = makeStore()
        defer { try? FileManager.default.removeItem(at: store.directory) }
        store.store(Data("{}".utf8), prefix: "diagnostic")
        #expect(!store.reports.isEmpty)
        store.deleteAll()
        #expect(store.reports.isEmpty)
    }

    @Test("An unwritable directory is survived")
    @MainActor
    func unwritable() {
        let store = DiagnosticsStore(directory: URL(filePath: "/dev/null/Diagnostics"))
        store.store(Data("{}".utf8), prefix: "diagnostic")
        #expect(store.reports.isEmpty)
    }
}
