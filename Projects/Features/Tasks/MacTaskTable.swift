import SwiftUI
import ProjectsCore
import ProjectsData
import ProjectsDesignSystem

#if os(macOS)
/// The task list as a native macOS table.
struct MacTaskTable: View {
    @Environment(AppDependencies.self) private var dependencies
    @Environment(\.undoManager) private var undoManager
    let tasks: [TaskItem]
    @Bindable var model: TaskListModel
    /// The table takes keyboard focus when it appears, so arrow keys work without a click first.
    @FocusState private var isFocused: Bool

    var body: some View {
        Table(tasks, selection: $model.selection) {
            TableColumn("Task") { task in
                HStack(spacing: TFSpacing.small) {
                    CompletionButton(task: task)
                    Text(task.title)
                        .strikethrough(task.isCompleted)
                        .foregroundStyle(task.isCompleted ? .secondary : .primary)
                        .lineLimit(1)
                }
            }
            .width(min: 200, ideal: 260)
            TableColumn("Project") { task in
                if let project = task.project {
                    Label(project.name, systemImage: project.symbolName)
                        .labelStyle(.tfCompact)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .width(min: 90, ideal: 130)
            TableColumn("People") { task in
                PeopleBadge(names: task.personNames, maxVisible: 3)
            }
            .width(min: 60, ideal: 90)
            TableColumn("Due") { task in
                if let dueDate = task.dueDate {
                    DueDateLabel(date: dueDate, isCompleted: task.isCompleted)
                }
            }
            .width(min: 80, ideal: 100)
            TableColumn("Priority") { task in
                PriorityBadge(task.priority)
            }
            .width(min: 80, ideal: 100)
            TableColumn("Notes") { task in
                HStack(spacing: TFSpacing.small) {
                    BlockedBadge(task: task, showsText: false)
                    QuestionsBadge(openCount: task.openQuestionCount)
                }
            }
            .width(min: 50, ideal: 70)
            TableColumn(Text(verbatim: "")) { task in
                CommentDot(task: task)
            }
            .width(16)
        }
        .scrollContentBackground(.hidden)
        .clipShape(.rect(cornerRadius: TFRadius.large))
        .accessibilityIdentifier("tasks.list")
        .contextMenu(forSelectionType: UUID.self) { ids in
            if ids.count == 1, let task = ids.first.flatMap({ try? dependencies.tasks.task(id: $0) }) {
                TaskContextMenu(task: task)
            } else if !ids.isEmpty {
                Button(role: .destructive) {
                    model.delete(ids, undoManager: undoManager)
                } label: {
                    Label("Delete", systemImage: "trash")
                }
            }
        } primaryAction: { ids in
            if let id = ids.first {
                dependencies.router.inspect(id)
            }
        }
        .onDeleteCommand {
            model.deleteSelection(undoManager: undoManager)
        }
        .copyable(tasks.filter { model.selection.contains($0.id) }.map(CopiedTask.init))
        .onChange(of: model.selection) { _, selection in
            // An open inspector follows the selection, like Finder's info panel.
            if dependencies.router.isInspectorPresented, selection.count == 1, let id = selection.first {
                dependencies.router.inspect(id)
            }
        }
        .focused($isFocused)
        .onAppear { isFocused = true }
    }
}
#endif
