import Foundation
import ProjectsData

/// Deletes tasks with undo, the same way on every screen: the tasks move to the trash, and "Undo"
/// in a toast or the window's undo manager (Edit ▸ Undo on macOS and iPad, shake to undo on
/// iPhone) brings them back from there.
final class TaskDeletion {
    private let tasks: any TaskDeleting
    private let errors: ErrorCenter
    private let toasts: ToastCenter

    init(tasks: any TaskDeleting, errors: ErrorCenter, toasts: ToastCenter) {
        self.tasks = tasks
        self.errors = errors
        self.toasts = toasts
    }

    func delete(_ tasks: [TaskItem], undoManager: UndoManager?) {
        guard !tasks.isEmpty else { return }
        guard let deleted = errors.attempt({ try self.tasks.deleteUndoably(tasks) }) else { return }

        if let undoManager {
            // Window undo managers group by run loop event; others need an explicit group.
            let needsExplicitGroup = !undoManager.groupsByEvent
            if needsExplicitGroup { undoManager.beginUndoGrouping() }
            undoManager.registerUndo(withTarget: self) { deletion in
                MainActor.assumeIsolated {
                    deletion.restore(deleted)
                }
            }
            undoManager.setActionName(String(localized: "Delete \(deleted.count) Tasks", comment: "Undo action name"))
            if needsExplicitGroup { undoManager.endUndoGrouping() }
        }

        toasts.show(
            String(localized: "\(deleted.count) tasks moved to the Trash", comment: "Toast after deleting tasks"),
            actionTitle: String(localized: "Undo")
        ) { [weak self, weak undoManager] in
            if let undoManager, undoManager.canUndo {
                undoManager.undo()
            } else {
                self?.restore(deleted)
            }
        }
    }

    private func restore(_ deleted: DeletedTasks) {
        errors.perform {
            _ = try tasks.restore(deleted)
        }
    }
}
