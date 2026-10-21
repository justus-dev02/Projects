import SwiftUI
import ProjectsCore
import ProjectsData
import ProjectsDesignSystem

/// Actions for a single task, shared by lists and the board.
struct TaskContextMenu: View {
    @Environment(AppDependencies.self) private var dependencies
    @Environment(\.undoManager) private var undoManager
    let task: TaskItem

    var body: some View {
        Button {
            dependencies.errors.perform { try dependencies.tasks.toggleCompletion(task) }
        } label: {
            Label(task.isCompleted ? "Mark as Open" : "Mark as Done", systemImage: task.isCompleted ? "circle" : "checkmark.circle")
        }
        .disabled(!task.isCompleted && !task.canChangeStatus(to: .done))
        Menu {
            // The project's own statuses: its columns (ADR 0010).
            ForEach(task.project?.sortedColumns ?? []) { column in
                Button {
                    dependencies.errors.perform { try dependencies.tasks.move(task, to: column) }
                } label: {
                    Label(column.name, systemImage: column.status.symbolName)
                }
                .disabled(isCurrent(column) || !task.canChangeStatus(to: column.status))
            }
            if task.isBlocked, !task.isCompleted {
                Divider()
                Text("Waiting for \(task.openBlockers.map(\.title).formatted(.list(type: .and)))")
            }
        } label: {
            Label("Status", systemImage: "circle.dashed")
        }
        Menu {
            ForEach(TaskPriority.allCases.reversed()) { priority in
                Button(priority.title) {
                    dependencies.errors.perform { try dependencies.tasks.setPriority([task], to: priority) }
                }
                .disabled(task.priority == priority)
            }
        } label: {
            Label("Priority", systemImage: "flag")
        }
        Button {
            dependencies.router.present(.editTask(task.id))
        } label: {
            Label("Edit", systemImage: "pencil")
        }
        Button {
            dependencies.errors.perform { try dependencies.tasks.duplicate(task) }
        } label: {
            Label("Duplicate", systemImage: "plus.square.on.square")
        }
        ShareLink(item: task.deepLink.url, subject: Text(task.title)) {
            Label("Share Link", systemImage: "link")
        }
        Divider()
        Button(role: .destructive) {
            dependencies.deletion.delete([task], undoManager: undoManager)
        } label: {
            Label("Delete", systemImage: "trash")
        }
        .accessibilityIdentifier("task.delete")
    }

    private func isCurrent(_ column: BoardColumn) -> Bool {
        task.column?.id == column.id && column.status == task.status
    }
}
