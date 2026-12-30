import Foundation
import SwiftData
import Testing
import ProjectsCore
@testable import ProjectsData

/// Opens stores written by every released schema version, filled with one of every model and
/// every relationship, through the current migration plan.
@Suite("Full-graph migrations")
struct SchemaMigrationTests {
    private func makeURL() throws -> URL {
        let directory = URL.temporaryDirectory.appending(path: "ProjectsGraph-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appending(path: PersistenceController.storeFileName)
    }

    @Test("A complete version 1 store keeps every record and relationship")
    func version1() throws {
        let url = try makeURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let taskID = UUID()
        do {
            let schema = Schema(versionedSchema: SchemaV1.self)
            let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)])
            let context = ModelContext(container)
            let workspace = SchemaV1.Workspace(name: "W", details: "D", colorHex: "#FF0000", symbolName: "star")
            let project = SchemaV1.Project(name: "P", details: "D")
            let column = SchemaV1.BoardColumn(name: "Doing", status: .inProgress, order: 1)
            let task = SchemaV1.TaskItem(title: "Task", details: "Body", status: .inProgress, priority: .urgent)
            task.id = taskID
            let blocker = SchemaV1.TaskItem(title: "Blocker")
            let subtask = SchemaV1.Subtask(title: "Sub", order: 3)
            let comment = SchemaV1.TaskComment(text: "Hi")
            let attachment = SchemaV1.TaskAttachment(fileName: "a.txt", contentType: "text/plain", data: Data("abc".utf8))
            let entry = SchemaV1.ActivityEntry(kind: .moved, detail: "Doing", createdAt: .now)
            let label = SchemaV1.TaskLabel(name: "Bug", colorHex: "#FF0000", order: 2)
            let field = SchemaV1.CustomFieldDefinition(name: "Stage", type: .choice, options: ["A"], isRequired: true, order: 1)
            let value = SchemaV1.CustomFieldValue(value: "A")
            let template = SchemaV1.TaskTemplate(name: "T", category: .bug, taskTitle: "Fix")
            let models: [any PersistentModel] = [
                workspace, project, column, task, blocker, subtask, comment, attachment, entry, label, field, value, template,
            ]
            for model in models {
                context.insert(model)
            }
            project.workspace = workspace
            column.project = project
            task.project = project
            task.column = column
            blocker.project = project
            subtask.task = task
            comment.task = task
            attachment.task = task
            entry.task = task
            label.workspace = workspace
            task.labels = [label]
            field.project = project
            value.definition = field
            value.task = task
            template.workspace = workspace
            task.blockedBy = [blocker]
            try context.save()
        }

        let migrated = try PersistenceController.makeContainer(PersistenceConfiguration(storage: .file(url)))
        let context = migrated.mainContext
        let task = try #require(try context.fetch(FetchDescriptor<TaskItem>(predicate: #Predicate { $0.id == taskID })).first)
        #expect(task.status == .inProgress)
        #expect(task.priority == .urgent)
        #expect(task.project?.name == "P")
        #expect(task.project?.workspace?.name == "W")
        #expect(task.column?.name == "Doing")
        #expect(task.sortedSubtasks.map(\.title) == ["Sub"])
        #expect(task.sortedComments.map(\.text) == ["Hi"])
        #expect(task.sortedAttachments.first?.data == Data("abc".utf8))
        #expect(task.sortedActivity.first?.kind == .moved)
        #expect(task.sortedLabels.map(\.name) == ["Bug"])
        #expect((task.blockedBy ?? []).map(\.title) == ["Blocker"])
        #expect(task.customFieldValues?.first?.value == "A")
        #expect(task.customFieldValues?.first?.definition?.type == .choice)
        #expect(try context.fetchCount(FetchDescriptor<TaskTemplate>()) == 1)
        #expect(task.sortedQuestions.isEmpty, "Questions arrived with version 2")
    }

    @Test("A complete version 2 store keeps every record and relationship")
    func version2() throws {
        let url = try makeURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let taskID = UUID()
        do {
            let schema = Schema(versionedSchema: SchemaV2.self)
            let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)])
            let context = ModelContext(container)
            let workspace = SchemaV2.Workspace(name: "W")
            let project = SchemaV2.Project(name: "P")
            let column = SchemaV2.BoardColumn(name: "Review", status: .review, order: 2)
            let task = SchemaV2.TaskItem(title: "Task", status: .review, priority: .high)
            task.id = taskID
            task.involvedPeople = ["Ada"]
            let blocker = SchemaV2.TaskItem(title: "Blocker")
            let subtask = SchemaV2.Subtask(title: "Sub")
            let comment = SchemaV2.TaskComment(text: "Hi")
            comment.authorDeviceID = "device"
            comment.isRead = true
            let question = SchemaV2.TaskQuestion(text: "Why?", order: 1)
            question.isAnswered = true
            let attachment = SchemaV2.TaskAttachment(fileName: "a.txt", contentType: "text/plain", data: Data("abc".utf8))
            let entry = SchemaV2.ActivityEntry(kind: .created, createdAt: .now)
            let label = SchemaV2.TaskLabel(name: "Bug", colorHex: "#FF0000")
            let field = SchemaV2.CustomFieldDefinition(name: "N", type: .number)
            let value = SchemaV2.CustomFieldValue(value: "1.5")
            let template = SchemaV2.TaskTemplate(name: "T", category: .meeting, taskTitle: "Meet")
            let models: [any PersistentModel] = [
                workspace, project, column, task, blocker, subtask, comment, question, attachment, entry, label, field, value, template,
            ]
            for model in models {
                context.insert(model)
            }
            project.workspace = workspace
            column.project = project
            task.project = project
            task.column = column
            blocker.project = project
            subtask.task = task
            comment.task = task
            question.task = task
            attachment.task = task
            entry.task = task
            label.workspace = workspace
            task.labels = [label]
            field.project = project
            value.definition = field
            value.task = task
            template.workspace = workspace
            task.blockedBy = [blocker]
            try context.save()
        }

        let migrated = try PersistenceController.makeContainer(PersistenceConfiguration(storage: .file(url)))
        let context = migrated.mainContext
        let task = try #require(try context.fetch(FetchDescriptor<TaskItem>(predicate: #Predicate { $0.id == taskID })).first)
        #expect(task.status == .review)
        #expect(task.sortedQuestions.map(\.text) == ["Why?"])
        #expect(task.sortedQuestions.first?.isAnswered == true)
        #expect(task.sortedComments.first?.authorDeviceID == "device")
        #expect(task.sortedLabels.map(\.name) == ["Bug"])
        #expect((task.blockedBy ?? []).count == 1)
        #expect(task.customFieldValues?.first?.value == "1.5")

        // The legacy people array is turned into records by the consistency pass.
        try ConsistencyService(environment: ServiceEnvironment(context: context)).repair()
        #expect(task.personNames == ["Ada"])
    }
}
