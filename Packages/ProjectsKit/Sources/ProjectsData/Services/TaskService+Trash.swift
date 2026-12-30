import Foundation
import SwiftData
import ProjectsCore

/// Tasks that were just moved to the trash, for "Undo".
///
/// SwiftData's built-in undo manager crashes when undoing a deletion after the context was saved
/// ("A snapshot should exist before creating a new snapshot for undo"), so Projects undoes a
/// deletion by restoring its trash entries. See `docs/adr/0004-undo.md` and `0009-trash.md`.
public struct DeletedTasks: Sendable {
    /// The ``TrashedTask`` entries the deletion created.
    let entryIDs: [UUID]

    /// No deleted tasks. Lets test doubles of ``TaskDeleting`` return a value.
    public static let none = DeletedTasks(entryIDs: [])

    public var count: Int { entryIDs.count }
}

extension TaskService {
    /// Moves tasks to the trash (``TrashService``). Their reminders, Spotlight entries and widget
    /// rows go away as for any deletion.
    public func delete(_ tasks: [TaskItem]) throws {
        _ = try deleteUndoably(tasks)
    }

    public func delete(_ task: TaskItem) throws {
        try delete([task])
    }

    /// Moves tasks to the trash and returns what ``restore(_:)`` needs to undo it.
    @discardableResult
    public func deleteUndoably(_ tasks: [TaskItem]) throws -> DeletedTasks {
        let ids = tasks.map(\.id)
        let entries = try trash.moveToTrash(tasks)
        try environment.save(deleted: ids)
        return DeletedTasks(entryIDs: entries.map(\.id))
    }

    /// Restores the tasks of a deletion from the trash, as far as they are still there. Tasks
    /// whose project was deleted in the meantime stay in the trash.
    /// - Returns: The restored tasks.
    @discardableResult
    public func restore(_ deleted: DeletedTasks) throws -> [TaskItem] {
        let entries = try trash.entries(withIDs: deleted.entryIDs)
        let restorable = try entries.filter { entry in
            let projectID = entry.projectID
            var descriptor = FetchDescriptor<Project>(predicate: #Predicate { $0.id == projectID })
            descriptor.fetchLimit = 1
            return try environment.fetch(descriptor).first != nil
        }
        return try trash.restore(restorable)
    }
}
