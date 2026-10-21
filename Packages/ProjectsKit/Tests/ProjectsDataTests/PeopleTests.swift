import Foundation
import SwiftData
import Testing
import ProjectsCore
@testable import ProjectsData

/// People are records (schema version 3), so concurrent changes merge instead of overwriting.
@Suite("People")
struct PeopleTests {
    private func makeStoreURL() throws -> URL {
        let directory = URL.temporaryDirectory.appending(path: "ProjectsPeople-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appending(path: PersistenceController.storeFileName)
    }

    @Test("Adding a person inserts one record and leaves the others untouched")
    func addingInsertsOneRecord() throws {
        // iCloud merges record by record. Because adding never rewrites existing people, a person
        // added on another device at the same time survives the merge.
        let stack = try TestStack()
        let (_, project) = try stack.makeProject()
        let task = try stack.tasks.create(TaskDraft(title: "Task", personNames: ["Anna"]), in: project)
        let anna = try #require(task.sortedPeople.first)

        try stack.tasks.addPerson(named: "Jonas", to: task)

        #expect(task.sortedPeople.map(\.id).first == anna.id)
        #expect(task.personNames == ["Anna", "Jonas"])
        #expect(try stack.count(TaskPerson.self) == 2)
    }

    @Test("Names stored as an array before version 3 move into records")
    func legacyNamesAreMigrated() throws {
        let stack = try TestStack()
        let (_, project) = try stack.makeProject()
        let task = try stack.tasks.create(TaskDraft(title: "Old"), in: project)
        task.involvedPeople = ["Anna", " Jonas ", ""]
        try stack.context.save()

        let report = try ConsistencyService(environment: stack.environment).repair()

        #expect(report.peopleNormalized == 1)
        #expect(task.personNames == ["Anna", "Jonas"])
        #expect(task.involvedPeople.isEmpty)
        #expect(try ConsistencyService(environment: stack.environment).repair().isEmpty, "The repair is idempotent")
    }

    @Test("The same person added on two devices is merged into the earlier record")
    func duplicatesAreMerged() throws {
        let stack = try TestStack()
        let (_, project) = try stack.makeProject()
        let task = try stack.tasks.create(TaskDraft(title: "Task", personNames: ["Anna"]), in: project)
        // What a sync merge can produce: a second record with the same name.
        let duplicate = TaskPerson(name: "anna", createdAt: stack.now.addingTimeInterval(60))
        stack.context.insert(duplicate)
        duplicate.task = task
        try stack.context.save()
        #expect(task.personNames == ["Anna", "anna"])

        try ConsistencyService(environment: stack.environment).repair()

        #expect(task.personNames == ["Anna"])
        #expect(try stack.count(TaskPerson.self) == 1)
    }

    @Test("Editing keeps the records of people who stay")
    func editingKeepsUnchangedRecords() throws {
        let stack = try TestStack()
        let (_, project) = try stack.makeProject()
        let task = try stack.tasks.create(TaskDraft(title: "Task", personNames: ["Anna", "Jonas"]), in: project)
        let anna = try #require(task.sortedPeople.first)

        var draft = TaskDraft(task: task)
        draft.personNames = ["anna", "Mia"]
        try stack.tasks.update(task, with: draft)

        #expect(task.personNames == ["Anna", "Mia"])
        #expect(task.sortedPeople.first?.id == anna.id)
        #expect(try stack.count(TaskPerson.self) == 2)
    }

    @Test("Deleting a task deletes its people")
    func peopleCascade() throws {
        let stack = try TestStack()
        let (_, project) = try stack.makeProject()
        let task = try stack.tasks.create(TaskDraft(title: "Task", personNames: ["Anna"]), in: project)
        try stack.tasks.delete(task)
        #expect(try stack.count(TaskPerson.self) == 0)
    }

    @Test("A version 2 store opens with the version 3 schema and keeps its people")
    func migratesFromVersion2() throws {
        let url = try makeStoreURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let taskID = UUID()
        do {
            let schema = Schema(versionedSchema: SchemaV2.self)
            let old = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: url)])
            let workspace = SchemaV2.Workspace(name: "W")
            let project = SchemaV2.Project(name: "P")
            let task = SchemaV2.TaskItem(title: "Old task")
            task.id = taskID
            task.involvedPeople = ["Anna", "Jonas"]
            old.mainContext.insert(workspace)
            old.mainContext.insert(project)
            old.mainContext.insert(task)
            project.workspace = workspace
            task.project = project
            try old.mainContext.save()
        }

        let container = try PersistenceController.makeContainer(PersistenceConfiguration(storage: .file(url)))
        let environment = ServiceEnvironment(context: container.mainContext)
        try ConsistencyService(environment: environment).repair()

        let task = try #require(try container.mainContext.fetch(FetchDescriptor<TaskItem>(predicate: #Predicate { $0.id == taskID })).first)
        #expect(task.title == "Old task")
        #expect(task.personNames == ["Anna", "Jonas"])
    }
}
