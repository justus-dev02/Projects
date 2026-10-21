import Foundation
import ProjectsCore

/// A change of a task's status. Returned by the placement methods so that services can record
/// activity and create the next occurrence of a recurring task.
struct StatusChange: Equatable {
    let old: TaskStatus
    let new: TaskStatus

    var completes: Bool { new.isCompleted && !old.isCompleted }
    var reopens: Bool { old.isCompleted && !new.isCompleted }
}

/// The only code that writes a task's status and column.
///
/// Both are stored on purpose (see `docs/adr/0007-task-status-and-column.md`): the status for
/// store predicates and as the fact that survives sync merges, the column for the board. Their
/// setters are `internal` and a SwiftLint rule rejects assignments outside this file, so every
/// write goes through the methods below, which keep one invariant:
///
/// > If the task's project has a column for the task's status, the task lies in such a column.
/// > Otherwise it lies in any column of its own project.
///
/// The status is the source of truth. Only an explicit placement into a column (dragging a card,
/// creating a task in a column, changing or deleting a column) makes the task adopt a status.
extension TaskItem {
    /// Puts the task into `column` with the sort key `order` and adopts the column's status.
    /// - Returns: The status change, or `nil` when the task already had the column's status.
    @discardableResult
    func place(in column: BoardColumn, order: Int, now: Date) -> StatusChange? {
        self.column = column
        self.order = order
        updatedAt = now
        return setStatus(column.status, now: now)
    }

    /// Sets the status. When the current column does not represent it, the task moves to the end
    /// of the first column that does.
    /// - Returns: The status change, or `nil` when the status was already set.
    @discardableResult
    func changeStatus(to status: TaskStatus, now: Date) -> StatusChange? {
        let change = setStatus(status, now: now)
        ensurePlacement()
        return change
    }

    /// Puts a restored task back into its recorded column with its recorded sort key, keeping its
    /// status. Falls back to ``ensurePlacement()`` when the column is gone or no longer matches.
    func restorePlacement(in column: BoardColumn?, order: Int) {
        self.column = column
        self.order = order
        ensurePlacement()
    }

    /// Restores the invariant without changing the status: moves the task to the end of a column
    /// that represents its status, or into the project's first column when it lies in no column of
    /// its own project. Used after changes the services did not make (sync merges, restores).
    /// - Returns: `true` when the task moved.
    @discardableResult
    func ensurePlacement() -> Bool {
        let columns = project?.sortedColumns ?? []
        let current = column.flatMap { column in columns.first { $0.id == column.id } }
        if let current, current.status == status {
            return false
        }
        let matching = columns.first { $0.status == status }
        guard let target = matching ?? (current == nil ? columns.first : nil) else {
            return false
        }
        column = target
        order = SparseOrder.appendKey(after: (target.tasks ?? []).filter { $0.id != id }.map(\.order))
        return true
    }

    /// Writes the status and keeps `completedAt` in line with it. Does not touch the column.
    private func setStatus(_ status: TaskStatus, now: Date) -> StatusChange? {
        let old = self.status
        guard old != status else { return nil }
        statusRaw = status.rawValue
        if status.isCompleted, !old.isCompleted {
            completedAt = now
        } else if !status.isCompleted {
            completedAt = nil
        }
        updatedAt = now
        return StatusChange(old: old, new: status)
    }
}
