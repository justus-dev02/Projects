import Foundation
import SwiftData
import ProjectsCore

/// Everything needed to bring deleted tasks back.
///
/// SwiftData's built-in undo manager crashes when undoing a deletion after the context was saved
/// ("A snapshot should exist before creating a new snapshot for undo"), so Projects implements
/// "Undo delete" explicitly. See `docs/adr/0004-undo.md`.
public struct DeletedTasks: Sendable {
    struct Attachment: Sendable {
        let id: UUID
        let fileName: String
        let contentType: String
        let data: Data
        let createdAt: Date
    }

    struct Activity: Sendable {
        let kind: String
        let detail: String?
        let createdAt: Date
    }

    struct Entry: Sendable {
        let projectID: UUID
        let record: BackupDocument.TaskRecord
        /// Tasks that were blocked by the deleted task.
        let dependentIDs: [UUID]
        let attachments: [Attachment]
        let activity: [Activity]
    }

    let entries: [Entry]

    /// No deleted tasks. Lets test doubles of ``TaskServicing`` return a snapshot.
    public static let none = DeletedTasks(entries: [])

    public var count: Int { entries.count }
    public var taskIDs: [UUID] { entries.map(\.record.id) }
}

extension TaskService {
    /// Deletes tasks and returns a snapshot that ``restore(_:)`` can bring back.
    @discardableResult
    public func deleteUndoably(_ tasks: [TaskItem]) throws -> DeletedTasks {
        let entries = tasks.compactMap { task -> DeletedTasks.Entry? in
            guard let project = task.project else { return nil }
            return DeletedTasks.Entry(
                projectID: project.id,
                record: task.backupRecord,
                dependentIDs: (task.blocking ?? []).map(\.id),
                attachments: task.sortedAttachments.map {
                    .init(id: $0.id, fileName: $0.fileName, contentType: $0.contentType, data: $0.data ?? Data(), createdAt: $0.createdAt)
                },
                activity: task.sortedActivity.map { .init(kind: $0.kindRaw, detail: $0.detail, createdAt: $0.createdAt) }
            )
        }
        try delete(tasks)
        return DeletedTasks(entries: entries)
    }

    /// Re-creates previously deleted tasks with their identifiers, children, labels and
    /// dependencies. Tasks whose project was deleted in the meantime are skipped.
    /// - Returns: The restored tasks.
    @discardableResult
    public func restore(_ deleted: DeletedTasks) throws -> [TaskItem] {
        let context = environmentContext
        var restored: [UUID: TaskItem] = [:]

        for entry in deleted.entries {
            let projectID = entry.projectID
            var descriptor = FetchDescriptor<Project>(predicate: #Predicate { $0.id == projectID })
            descriptor.fetchLimit = 1
            guard let project = try context.fetch(descriptor).first else { continue }
            let task = insertTask(from: entry, into: project)
            restored[task.id] = task
        }

        // Second pass: dependencies may point to other restored tasks or to existing ones.
        for entry in deleted.entries {
            guard let task = restored[entry.record.id] else { continue }
            task.blockedBy = try entry.record.blockedByIDs.compactMap { try restored[$0] ?? self.task(id: $0) }
            for dependentID in entry.dependentIDs {
                guard let dependent = try restored[dependentID] ?? self.task(id: dependentID) else { continue }
                if !(dependent.blockedBy ?? []).contains(where: { $0.id == task.id }) {
                    dependent.blockedBy = (dependent.blockedBy ?? []) + [task]
                }
            }
        }

        try saveRestored(Array(restored.values))
        return Array(restored.values)
    }
    /// Inserts one deleted task with all its children. Does not save.
    private func insertTask(from entry: DeletedTasks.Entry, into project: Project) -> TaskItem {
        let context = environmentContext
        let task = TaskItem.insert(
            from: entry.record,
            into: project,
            labels: Dictionary((project.workspace?.labels ?? []).map { ($0.id, $0) }) { first, _ in first },
            fields: Dictionary(project.sortedCustomFields.map { ($0.id, $0) }) { first, _ in first },
            in: context
        )
        for payload in entry.attachments {
            let attachment = TaskAttachment(fileName: payload.fileName, contentType: payload.contentType, data: payload.data)
            attachment.id = payload.id
            attachment.createdAt = payload.createdAt
            context.insert(attachment)
            attachment.task = task
        }
        for item in entry.activity {
            let activity = ActivityEntry(kind: ActivityKind(rawValue: item.kind) ?? .created, detail: item.detail, createdAt: item.createdAt)
            context.insert(activity)
            activity.task = task
        }
        return task
    }
}
