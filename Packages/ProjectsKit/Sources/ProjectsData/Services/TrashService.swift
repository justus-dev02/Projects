import Foundation
import SwiftData
import ProjectsCore

/// What a ``TrashedTask`` needs to bring its task back, stored as JSON in its `payload`.
///
/// The record is the backup format (`BackupDocument.TaskRecord`): title, dates, status, column,
/// subtasks, comments, people, questions, labels, custom field values and blockers. Attachments
/// are not part of it; they move to the trash entry as they are.
struct TrashPayload: Codable {
    struct Activity: Codable {
        let kind: String
        let detail: String?
        let createdAt: Date
    }

    static let currentVersion = 1

    var version = currentVersion
    let record: BackupDocument.TaskRecord
    /// Tasks that were blocked by the deleted task.
    let dependentIDs: [UUID]
    let activity: [Activity]
}

/// Deleted tasks wait in the trash for ``TrashPolicy/retentionDays`` days and can be restored with
/// everything they had. See `docs/adr/0009-trash.md`.
///
/// Deleting a task (`TaskService.delete`) writes a ``TrashedTask`` and deletes the
/// task, so no query, list or statistic has to know about deleted tasks. "Undo" restores that
/// entry, the trash screen restores or removes entries for good.
public final class TrashService {
    private let environment: ServiceEnvironment

    public init(environment: ServiceEnvironment) {
        self.environment = environment
    }

    private var context: ModelContext { environment.context }

    /// The trash, most recently deleted first.
    public func entries() throws -> [TrashedTask] {
        try environment.fetch(FetchDescriptor<TrashedTask>(sortBy: [SortDescriptor(\.deletedAt, order: .reverse)]))
    }

    /// Restores tasks into their projects, or all of them into `project` when given (for tasks
    /// whose project was deleted). Restores links between the restored tasks and to existing ones.
    /// - Throws: ``ProjectsError/restoreTargetMissing(taskTitle:)`` when a task's project is gone
    ///   and no `project` was given. Nothing is restored in that case.
    @discardableResult
    public func restore(_ entries: [TrashedTask], into project: Project? = nil) throws -> [TaskItem] {
        let restored = try restoreWithoutSaving(entries, into: project)
        try environment.save(changed: restored)
        Log.services.info("Restored \(restored.count) tasks from the trash")
        return restored
    }

    /// Removes entries and their attachments for good.
    public func deletePermanently(_ entries: [TrashedTask]) throws {
        for entry in entries {
            context.delete(entry)
        }
        try environment.save()
    }

    public func empty() throws {
        try deletePermanently(try self.entries())
    }

    /// Removes entries older than ``TrashPolicy/retentionDays``. Called at launch.
    /// - Returns: The number of removed entries.
    @discardableResult
    public func purgeExpired() throws -> Int {
        let cutoff = TrashPolicy.expiryCutoff(now: environment.now(), calendar: environment.calendar)
        let expired = try environment.fetch(FetchDescriptor<TrashedTask>(predicate: #Predicate { $0.deletedAt < cutoff }))
        guard !expired.isEmpty else { return 0 }
        try deletePermanently(expired)
        Log.services.info("Removed \(expired.count) expired tasks from the trash")
        return expired.count
    }

    // MARK: Used by TaskService

    /// Writes a trash entry for every task, moves its attachments there and deletes the task.
    /// Does not save.
    func moveToTrash(_ tasks: [TaskItem]) throws -> [TrashedTask] {
        let now = environment.now()
        var entries: [TrashedTask] = []
        for task in tasks {
            let payload = TrashPayload(
                record: task.backupRecord,
                dependentIDs: (task.blocking ?? []).map(\.id),
                activity: task.sortedActivity.map { .init(kind: $0.kindRaw, detail: $0.detail, createdAt: $0.createdAt) }
            )
            let entry = TrashedTask(
                taskID: task.id,
                title: task.title,
                projectID: task.project?.id ?? UUID(),
                projectName: task.project?.name ?? "",
                deletedAt: now,
                payload: try JSONEncoder().encode(payload)
            )
            context.insert(entry)
            // Moving the attachments takes them out of the task's cascade.
            for attachment in task.attachments ?? [] {
                attachment.task = nil
                attachment.trashedTask = entry
            }
            task.attachments = []
            context.delete(task)
            entries.append(entry)
        }
        return entries
    }

    /// The entries with these identifiers that are still in the trash.
    func entries(withIDs ids: [UUID]) throws -> [TrashedTask] {
        guard !ids.isEmpty else { return [] }
        return try environment.fetch(FetchDescriptor<TrashedTask>(predicate: #Predicate { ids.contains($0.id) }))
    }

    // MARK: Restoring

    private struct Restorable {
        let entry: TrashedTask
        let payload: TrashPayload
        let project: Project
    }

    private func restoreWithoutSaving(_ entries: [TrashedTask], into target: Project?) throws -> [TaskItem] {
        // Check every entry first, so a missing project restores nothing rather than a part.
        var restorable: [Restorable] = []
        for entry in entries.sorted(by: { $0.deletedAt < $1.deletedAt }) {
            guard let data = entry.payload, let payload = try? JSONDecoder().decode(TrashPayload.self, from: data) else {
                Log.services.error("A trash entry could not be read and is removed")
                context.delete(entry)
                continue
            }
            if try task(id: entry.taskID) != nil {
                // Already restored, e.g. on another device.
                context.delete(entry)
                continue
            }
            guard let project = try target ?? project(id: entry.projectID) else {
                throw ProjectsError.restoreTargetMissing(taskTitle: entry.title)
            }
            restorable.append(Restorable(entry: entry, payload: payload, project: project))
        }

        var restored: [UUID: TaskItem] = [:]
        for item in restorable {
            let task = insert(item)
            restored[task.id] = task
        }
        // Second pass: dependencies may point to other restored tasks or to existing ones, and
        // only make sense within the same project.
        for item in restorable {
            guard let task = restored[item.payload.record.id] else { continue }
            let projectID = task.project?.id
            func sameProject(_ id: UUID) throws -> TaskItem? {
                let other = try restored[id] ?? self.task(id: id)
                return other?.project?.id == projectID ? other : nil
            }
            task.blockedBy = try item.payload.record.blockedByIDs.compactMap(sameProject)
            for dependentID in item.payload.dependentIDs {
                guard let dependent = try sameProject(dependentID) else { continue }
                if !(dependent.blockedBy ?? []).contains(where: { $0.id == task.id }) {
                    dependent.blockedBy = (dependent.blockedBy ?? []) + [task]
                }
            }
        }
        return Array(restored.values)
    }

    /// Inserts one task with its children and attachments and removes its entry. Does not save.
    private func insert(_ item: Restorable) -> TaskItem {
        let project = item.project
        let task = TaskItem.insert(
            from: item.payload.record,
            into: project,
            labels: Dictionary((project.workspace?.labels ?? []).map { ($0.id, $0) }) { first, _ in first },
            fields: Dictionary(project.sortedCustomFields.map { ($0.id, $0) }) { first, _ in first },
            in: context
        )
        for activity in item.payload.activity {
            let entry = ActivityEntry(kind: ActivityKind(rawValue: activity.kind) ?? .created, detail: activity.detail, createdAt: activity.createdAt)
            context.insert(entry)
            entry.task = task
        }
        for attachment in item.entry.attachments ?? [] {
            attachment.trashedTask = nil
            attachment.task = task
        }
        item.entry.attachments = []
        context.delete(item.entry)
        return task
    }

    private func task(id: UUID) throws -> TaskItem? {
        var descriptor = FetchDescriptor<TaskItem>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try environment.fetch(descriptor).first
    }

    private func project(id: UUID) throws -> Project? {
        var descriptor = FetchDescriptor<Project>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try environment.fetch(descriptor).first
    }
}
