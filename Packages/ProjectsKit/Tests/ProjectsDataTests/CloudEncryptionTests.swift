import CoreData
import Foundation
import SwiftData
import Testing
import ProjectsCore
@testable import ProjectsData

@Suite("Privacy: encrypted iCloud fields and backups")
struct CloudEncryptionTests {
    /// Text that carries no user content: identifiers of enum cases, colors, symbols and types.
    private let technical: Set<String> = [
        "colorHex", "symbolName", "statusRaw", "kindRaw", "typeRaw", "categoryRaw", "contentType", "authorDeviceID", "recurrence",
    ]

    @Test("Every field with user content is encrypted in CloudKit")
    func userContentIsEncrypted() throws {
        let model = try #require(NSManagedObjectModel.makeManagedObjectModel(for: CurrentSchema.models))
        #expect(model.entities.count == CurrentSchema.models.count)
        let plain: Set<NSAttributeDescription.AttributeType> = [.uuid, .date, .boolean, .integer16, .integer32, .integer64, .double, .float]
        for entity in model.entities {
            for (name, attribute) in entity.attributesByName where !plain.contains(attribute.type) && !technical.contains(name) {
                #expect(attribute.allowsCloudEncryption, "\(entity.name ?? "").\(name) would be readable on the server")
            }
        }
        #expect(model.entitiesByName["TaskItem"]?.attributesByName["title"]?.allowsCloudEncryption == true)
    }

    private func stackWithAttachment() throws -> (TestStack, TaskItem) {
        let stack = try TestStack()
        let workspace = try stack.workspaces.create(name: "W")
        let project = try stack.projects.create(ProjectDraft(name: "P"), in: workspace)
        let task = try stack.tasks.create(TaskDraft(title: "T"), in: project)
        try stack.tasks.addAttachment(to: task, fileName: "a.txt", contentType: "public.plain-text", data: Data("abc".utf8))
        return (stack, task)
    }

    @Test("An encrypted backup restores the attachments")
    func encryptedRoundTrip() throws {
        let (source, original) = try stackWithAttachment()
        let file = try source.backup.exportJSON(includingAttachments: true, password: "long password")

        let target = try TestStack()
        _ = try target.workspaces.create(name: "Keep me")
        #expect(throws: ProjectsError.wrongBackupPassword) {
            try target.backup.importJSON(file, mode: .replaceAll, password: "wrong")
        }
        #expect(try target.count(Workspace.self) == 1, "A wrong password must not delete anything")

        try target.backup.importJSON(file, mode: .replaceAll, password: "long password")
        let attachment = try #require(try target.context.fetch(FetchDescriptor<TaskAttachment>()).first)
        #expect(attachment.data == Data("abc".utf8))
        #expect(attachment.byteCount == 3)
        #expect(attachment.fileName == "a.txt")
        #expect(attachment.id == original.sortedAttachments.first?.id)
        #expect(attachment.task?.id == original.id)
    }

    @Test func attachmentsAreLeftOutOnRequest() throws {
        let (source, _) = try stackWithAttachment()
        let document = try source.backup.makeBackup()
        #expect(document.workspaces[0].projects[0].tasks[0].attachments == nil)
    }

    @Test("A manipulated backup cannot name files outside its folder")
    func hostileFileName() throws {
        let (source, _) = try stackWithAttachment()
        var document = try source.backup.makeBackup(includingAttachments: true)
        document.workspaces[0].projects[0].tasks[0].attachments?[0].fileName = "../../evil.plist"
        let target = try TestStack()
        try target.backup.restore(document, mode: .merge)
        #expect(try target.context.fetch(FetchDescriptor<TaskAttachment>()).first?.fileName == "evil.plist")
    }

    @Test func backgroundStoreDetectsEncryptedFiles() async throws {
        let (source, _) = try stackWithAttachment()
        let store = BackgroundStore(container: source.context.container, installation: Installation(id: "test", installedAt: .now))
        let url = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).projectsbackup")
        defer { try? FileManager.default.removeItem(at: url) }
        try await store.exportJSON(includingAttachments: true, password: "long password").write(to: url)
        #expect(try await store.isEncryptedBackup(at: url))
        try await store.exportJSON().write(to: url)
        #expect(try await !store.isEncryptedBackup(at: url))
    }
}
