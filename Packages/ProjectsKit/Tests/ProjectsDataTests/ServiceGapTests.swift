import Foundation
import SwiftData
import Testing
import ProjectsCore
@testable import ProjectsData

@Suite("Service lookups and updates")
struct ServiceLookupTests {
    @Test("Lookups by id find existing records and return nil for unknown ones")
    func lookups() throws {
        let stack = try TestStack()
        let (workspace, project) = try stack.makeProject()
        let task = try stack.tasks.create(TaskDraft(title: "T"), in: project)
        #expect(try stack.workspaces.workspace(id: workspace.id)?.id == workspace.id)
        #expect(try stack.workspaces.workspace(id: UUID()) == nil)
        #expect(try stack.projects.project(id: project.id)?.id == project.id)
        #expect(try stack.projects.project(id: UUID()) == nil)
        #expect(try stack.tasks.task(id: task.id)?.id == task.id)
        #expect(try stack.tasks.task(id: UUID()) == nil)
    }

    @Test("Updating a workspace validates and stores every field")
    func updateWorkspace() throws {
        let stack = try TestStack()
        let workspace = try stack.workspaces.create(name: "Old")
        try stack.workspaces.update(workspace, name: " New ", details: "About", colorHex: ColorPalette.red, symbolName: "star")
        #expect(workspace.name == "New")
        #expect(workspace.details == "About")
        #expect(workspace.colorHex == ColorPalette.red)
        #expect(workspace.symbolName == "star")
        #expect(throws: ProjectsError.emptyField(.workspaceName)) {
            try stack.workspaces.update(workspace, name: "  ", details: "", colorHex: ColorPalette.red, symbolName: "star")
        }
        #expect(workspace.name == "New", "A rejected update changes nothing")
    }

    @Test("Updating a label notifies the tasks that carry it")
    func updateLabel() throws {
        let stack = try TestStack()
        let (workspace, project) = try stack.makeProject()
        let label = try #require(workspace.sortedLabels.first)
        let task = try stack.tasks.create(TaskDraft(title: "T", labelIDs: [label.id]), in: project)
        try stack.workspaces.updateLabel(label, name: "Renamed", colorHex: ColorPalette.teal)
        #expect(label.name == "Renamed")
        #expect(label.colorHex == ColorPalette.teal)
        #expect(stack.observer.changedIDs.contains(task.id))
        #expect(throws: ProjectsError.fieldTooLong(.labelName, maxLength: 40)) {
            try stack.workspaces.updateLabel(label, name: String(repeating: "x", count: 41), colorHex: ColorPalette.teal)
        }
    }

    @Test("Drafts mirror the record they were made from")
    func drafts() throws {
        let stack = try TestStack()
        let (workspace, project) = try stack.makeProject()
        try stack.projects.update(project, with: ProjectDraft(
            name: "P", details: "D", colorHex: ColorPalette.pink, symbolName: "leaf", status: .onHold,
            startDate: stack.date(dayOffset: -1), dueDate: stack.date(dayOffset: 5)
        ))
        let draft = ProjectDraft(project: project)
        #expect(draft.name == "P")
        #expect(draft.status == .onHold)
        #expect(draft.symbolName == "leaf")
        #expect(draft.startDate == project.startDate)
        #expect(draft.dueDate == project.dueDate)

        let template = try stack.templates.create(
            TemplateDraft(
                name: "N", category: .meeting, taskTitle: "Agenda", taskDetails: "Notes",
                priority: .high, estimatedHours: 2, subtaskTitles: ["a", "b"]
            ),
            in: workspace
        )
        let templateDraft = TemplateDraft(template: template)
        #expect(templateDraft.category == .meeting)
        #expect(templateDraft.subtaskTitles == ["a", "b"])
        #expect(templateDraft.estimatedHours == 2)
    }
}

@Suite("Template editing")
struct TemplateEditingTests {
    @Test("A template can be edited and deleted")
    func updateAndDelete() throws {
        let stack = try TestStack()
        let (workspace, _) = try stack.makeProject()
        let template = try stack.templates.create(TemplateDraft(name: "A", taskTitle: "Do it"), in: workspace)
        try stack.templates.update(template, with: TemplateDraft(name: "B", category: .design, taskTitle: "Draw", priority: .urgent, subtaskTitles: ["x"]))
        #expect(template.name == "B")
        #expect(template.taskTitle == "Draw")
        #expect(template.category == .design)
        #expect(template.priority == .urgent)
        #expect(template.subtaskTitles == ["x"])
        #expect(throws: ProjectsError.emptyField(.templateName)) {
            try stack.templates.update(template, with: TemplateDraft(name: "", taskTitle: "Draw"))
        }
        #expect(throws: ProjectsError.emptyField(.taskTitle)) {
            try stack.templates.update(template, with: TemplateDraft(name: "B", taskTitle: " "))
        }
        try stack.templates.delete(template)
        #expect(try stack.count(TaskTemplate.self) == 0)
    }
}

@Suite("Boards and custom fields")
struct BoardAndFieldEdgeTests {
    @Test("A choice field needs options, also when edited later")
    func choiceNeedsOptions() throws {
        let stack = try TestStack()
        let (_, project) = try stack.makeProject()
        #expect(throws: ProjectsError.customFieldNeedsOptions) {
            try stack.projects.addCustomField(to: project, name: "Stage", type: .choice, options: [" ", ""])
        }
        let field = try stack.projects.addCustomField(to: project, name: "Stage", type: .choice, options: ["A", "B"])
        #expect(throws: ProjectsError.customFieldNeedsOptions) {
            try stack.projects.updateCustomField(field, name: "Stage", options: [], isRequired: false)
        }
    }

    @Test("Removing a choice clears the values that used it")
    func removingAChoiceClearsValues() throws {
        let stack = try TestStack()
        let (_, project) = try stack.makeProject()
        let field = try stack.projects.addCustomField(to: project, name: "Stage", type: .choice, options: ["A", "B"])
        let task = try stack.tasks.create(TaskDraft(title: "T"), in: project)
        try stack.tasks.setCustomFieldValue("B", for: field, on: task)
        try stack.projects.updateCustomField(field, name: "Stage", options: ["A"], isRequired: true)
        #expect(field.isRequired)
        #expect(task.customFieldValue(for: field)?.value.isEmpty ?? true)
    }

    @Test("Custom fields can be reordered")
    func reorderFields() throws {
        let stack = try TestStack()
        let (_, project) = try stack.makeProject()
        for name in ["A", "B", "C"] {
            try stack.projects.addCustomField(to: project, name: name, type: .text)
        }
        try stack.projects.moveCustomFields(in: project, fromOffsets: IndexSet(integer: 2), toOffset: 0)
        #expect(project.sortedCustomFields.map(\.name) == ["C", "A", "B"])
        try stack.projects.moveCustomFields(in: project, fromOffsets: IndexSet(integer: 0), toOffset: 3)
        #expect(project.sortedCustomFields.map(\.name) == ["A", "B", "C"])
    }

    @Test("A column without a project is simply removed")
    func orphanColumn() throws {
        let stack = try TestStack()
        let orphan = BoardColumn(name: "Orphan", status: .todo)
        stack.context.insert(orphan)
        let before = try stack.count(BoardColumn.self)
        try stack.projects.deleteColumn(orphan)
        #expect(try stack.count(BoardColumn.self) == before - 1)
    }

    @Test("The last column cannot be deleted")
    func lastColumn() throws {
        let stack = try TestStack()
        let (_, project) = try stack.makeProject()
        for column in project.sortedColumns.dropFirst() {
            try stack.projects.deleteColumn(column)
        }
        let last = try #require(project.sortedColumns.first)
        #expect(throws: ProjectsError.cannotDeleteLastColumn) {
            try stack.projects.deleteColumn(last)
        }
    }
}

@Suite("Task edge cases")
struct TaskEdgeCaseTests {
    @Test("Labels toggle on and off and notify observers")
    func toggleLabel() throws {
        let stack = try TestStack()
        let (workspace, project) = try stack.makeProject()
        let label = try #require(workspace.sortedLabels.first)
        let task = try stack.tasks.create(TaskDraft(title: "T"), in: project)
        try stack.tasks.toggleLabel(label, on: task)
        #expect(task.labelIDs == [label.id])
        #expect(stack.observer.changedIDs.contains(task.id))
        try stack.tasks.toggleLabel(label, on: task)
        #expect(task.labelIDs.isEmpty)
    }

    @Test("Completing tasks in bulk spawns the next occurrence of recurring ones")
    func bulkCompletionSpawns() throws {
        let stack = try TestStack()
        let (_, project) = try stack.makeProject()
        let recurring = try stack.tasks.create(
            TaskDraft(title: "Weekly", dueDate: stack.date(dayOffset: 0), recurrence: RecurrenceRule(frequency: .weekly)),
            in: project
        )
        let plain = try stack.tasks.create(TaskDraft(title: "Plain"), in: project)
        let changed = try stack.tasks.setStatus([recurring, plain], to: .done)
        #expect(changed == 3, "Two completed tasks plus the spawned occurrence")
        let openWeekly = try stack.context.fetch(FetchDescriptor<TaskItem>()).filter { $0.title == "Weekly" && !$0.status.isCompleted }
        #expect(openWeekly.count == 1)
        #expect(try stack.tasks.setStatus([recurring, plain], to: .done) == 0, "Nothing changes twice")
    }

    @Test("Subtasks keep their order when moved many times, even when keys run out")
    func subtaskReorderingStaysConsistent() throws {
        let stack = try TestStack()
        let (_, project) = try stack.makeProject()
        let task = try stack.tasks.create(TaskDraft(title: "T"), in: project)
        for index in 0..<6 {
            try stack.tasks.addSubtask(to: task, title: "S\(index)")
        }
        for _ in 0..<40 {
            try stack.tasks.moveSubtasks(of: task, fromOffsets: IndexSet(integer: 5), toOffset: 0)
        }
        let titles = task.sortedSubtasks.map(\.title)
        #expect(Set(titles).count == 6)
        #expect(Set(task.sortedSubtasks.map(\.order)).count == 6, "Keys stay unique")
        // Moving several at once renumbers the list.
        try stack.tasks.moveSubtasks(of: task, fromOffsets: IndexSet([0, 1]), toOffset: 6)
        #expect(Set(task.sortedSubtasks.map(\.title)) == Set(titles))
        #expect(task.sortedSubtasks.map(\.order) == task.sortedSubtasks.map(\.order).sorted())
    }

    @Test("Snoozing moves the reminder relative to now")
    func snooze() throws {
        let stack = try TestStack()
        let (_, project) = try stack.makeProject()
        let task = try stack.tasks.create(TaskDraft(title: "T", reminderDate: stack.date(dayOffset: -3)), in: project)
        try stack.tasks.snoozeReminder(of: task, by: 3_600)
        #expect(task.reminderDate == stack.now.addingTimeInterval(3_600))
    }
}

@Suite("Model helpers")
struct ModelHelperTests {
    @Test("Records know their deep links")
    func deepLinks() throws {
        let stack = try TestStack()
        let (workspace, project) = try stack.makeProject()
        let task = try stack.tasks.create(TaskDraft(title: "T"), in: project)
        #expect(workspace.deepLink == .workspace(workspace.id))
        #expect(project.deepLink == .project(project.id))
        #expect(task.deepLink == .task(task.id))
    }

    @Test("Overdue follows the due date and ignores completed tasks")
    func overdue() throws {
        let stack = try TestStack()
        let (_, project) = try stack.makeProject()
        let late = try stack.tasks.create(TaskDraft(title: "Late", dueDate: stack.date(dayOffset: -2)), in: project)
        let future = try stack.tasks.create(TaskDraft(title: "Future", dueDate: stack.date(dayOffset: 2)), in: project)
        #expect(late.isOverdue(now: stack.now))
        #expect(!future.isOverdue(now: stack.now))
        try stack.tasks.setStatus(late, to: .done)
        #expect(!late.isOverdue(now: stack.now))
    }

    @Test("Activity entries render their message and fall back for unknown kinds")
    func activityEntries() throws {
        let stack = try TestStack()
        let (_, project) = try stack.makeProject()
        let task = try stack.tasks.create(TaskDraft(title: "T"), in: project)
        let entry = try #require(task.sortedActivity.first)
        #expect(entry.kind == .created)
        #expect(entry.message == ActivityKind.created.message(detail: nil))
        entry.kindRaw = "from-the-future"
        #expect(entry.kind == .created)
    }

    @Test("A field type can be read and written; unknown values read as text")
    func fieldTypeAccessor() throws {
        let stack = try TestStack()
        let (_, project) = try stack.makeProject()
        let field = try stack.projects.addCustomField(to: project, name: "F", type: .number)
        #expect(field.type == .number)
        field.type = .url
        #expect(field.typeRaw == "url")
        field.typeRaw = "unknown"
        #expect(field.type == .text)
    }
}

@Suite("Persistence edge cases")
struct PersistenceEdgeTests {
    private func directory() throws -> URL {
        let url = URL.temporaryDirectory.appending(path: "ProjectsEdge-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test("A file that is not a database reports the store as unavailable")
    func corruptStore() throws {
        let directory = try directory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: PersistenceController.storeFileName)
        try Data("definitely not sqlite".utf8).write(to: url)
        #expect(throws: ProjectsError.storeUnavailable) {
            try PersistenceController.makeContainer(PersistenceConfiguration(storage: .file(url)))
        }
    }

    @Test("A store from before the rename is adopted with its side files")
    func adoptLegacyStore() throws {
        let directory = try directory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let legacy = directory.appending(path: PersistenceController.legacyStoreFileName)
        for suffix in ["", "-wal", "-shm"] {
            try Data("x".utf8).write(to: URL(filePath: legacy.path(percentEncoded: false) + suffix))
        }
        let target = directory.appending(path: PersistenceController.storeFileName)
        PersistenceController.adoptLegacyStore(from: directory, to: target)
        #expect(FileManager.default.fileExists(atPath: target.path(percentEncoded: false)))
        #expect(FileManager.default.fileExists(atPath: target.path(percentEncoded: false) + "-wal"))
        #expect(!FileManager.default.fileExists(atPath: legacy.path(percentEncoded: false)))
    }

    @Test("An existing store is never overwritten by a legacy one")
    func adoptKeepsExistingStore() throws {
        let directory = try directory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let legacy = directory.appending(path: PersistenceController.legacyStoreFileName)
        let target = directory.appending(path: PersistenceController.storeFileName)
        try Data("old".utf8).write(to: legacy)
        try Data("current".utf8).write(to: target)
        PersistenceController.adoptLegacyStore(from: directory, to: target)
        #expect(try String(contentsOf: target, encoding: .utf8) == "current")
        #expect(FileManager.default.fileExists(atPath: legacy.path(percentEncoded: false)))
        // Nothing to adopt: no-op.
        PersistenceController.adoptLegacyStore(from: directory.appending(path: "missing"), to: target)
    }

    @Test("Stores in directories with spaces are found, adopted and destroyed")
    func pathsWithSpaces() throws {
        // The real store lives in "Application Support"; a percent-encoded path ("Application%20Support")
        // would make every file check fail silently.
        let directory = URL.temporaryDirectory.appending(path: "Projects Spaces \(UUID().uuidString)/Application Support", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory.deletingLastPathComponent()) }

        let legacy = directory.appending(path: PersistenceController.legacyStoreFileName)
        try Data("legacy".utf8).write(to: legacy)
        let target = directory.appending(path: PersistenceController.storeFileName)
        PersistenceController.adoptLegacyStore(from: directory, to: target)
        #expect(FileManager.default.fileExists(atPath: target.path(percentEncoded: false)))
        #expect(!FileManager.default.fileExists(atPath: legacy.path(percentEncoded: false)))

        let container = try PersistenceController.makeContainer(PersistenceConfiguration(storage: .file(directory.appending(path: "Real.store"))))
        _ = try WorkspaceService(environment: ServiceEnvironment(context: container.mainContext)).create(name: "W")
        let store = directory.appending(path: "Real.store")
        #expect(FileManager.default.fileExists(atPath: store.path(percentEncoded: false)))
        try PersistenceController.destroyStore(at: store)
        #expect(!FileManager.default.fileExists(atPath: store.path(percentEncoded: false)), "Reset must really delete the store")
    }

    @Test("The default store URL lives in an existing directory")
    func defaultStoreURL() {
        let url = PersistenceController.defaultStoreURL(appGroupIdentifier: nil)
        #expect(url.lastPathComponent == PersistenceController.storeFileName)
        #expect(FileManager.default.fileExists(atPath: url.deletingLastPathComponent().path(percentEncoded: false)))
        let unknownGroup = PersistenceController.defaultStoreURL(appGroupIdentifier: "group.invalid.\(UUID().uuidString)")
        #expect(unknownGroup.lastPathComponent == PersistenceController.storeFileName)
    }
}

@Suite("Background store files")
struct BackgroundStoreFileTests {
    @Test("A backup file is restored from its URL and tasks are imported by project id")
    func importFromURL() async throws {
        let source = try TestStack()
        _ = try source.makeProject(name: "Exported")
        let data = try source.backup.exportJSON()
        let url = URL.temporaryDirectory.appending(path: "backup-\(UUID().uuidString).json")
        try data.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }

        let target = try TestStack()
        let store = BackgroundStore(container: target.container, installation: target.installation)
        let (summary, _) = try await store.importJSON(from: url, mode: .merge)
        #expect(summary.importedProjects >= 1)

        let project = try #require(try target.context.fetch(FetchDescriptor<Project>()).first)
        let (imported, _) = try await store.importTasks(
            [ImportedTask(title: "From CSV")], intoProjectWithID: project.id, createMissingLabels: true
        )
        #expect(imported.importedTasks == 1)
        await #expect(throws: ProjectsError.notFound(.project)) {
            try await store.importTasks([ImportedTask(title: "x")], intoProjectWithID: UUID(), createMissingLabels: false)
        }
    }
}

@Suite("Lookups in empty stores")
struct EmptyStoreLookupTests {
    @Test("Looking up a record that does not exist returns nil, also when the table is empty")
    func emptyTables() throws {
        let stack = try TestStack()
        #expect(try stack.projects.project(id: UUID()) == nil)
        #expect(try stack.workspaces.workspace(id: UUID()) == nil)
        #expect(try stack.tasks.task(id: UUID()) == nil)
        _ = try stack.workspaces.create(name: "W")
        #expect(try stack.projects.project(id: UUID()) == nil, "A workspace without projects")
    }
}
