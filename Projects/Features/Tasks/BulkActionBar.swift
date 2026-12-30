import SwiftUI
import ProjectsCore
import ProjectsData
import ProjectsDesignSystem

/// Actions for several selected tasks.
struct BulkActionBar: View {
    @Environment(AppDependencies.self) private var dependencies
    @Environment(\.undoManager) private var undoManager
    let model: TaskListModel

    var body: some View {
        HStack(spacing: TFSpacing.large) {
            Text("\(model.selection.count) selected")
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
            Spacer()
            Button {
                model.completeSelection()
            } label: {
                Label("Mark as Done", systemImage: "checkmark.circle")
            }
            Menu {
                ForEach(TaskPriority.allCases.reversed()) { priority in
                    Button(priority.title) {
                        model.setPriorityOfSelection(priority)
                    }
                }
            } label: {
                Label("Priority", systemImage: "flag")
            }
            Menu {
                Button("Today") { setDue(dayOffset: 0) }
                Button("Tomorrow") { setDue(dayOffset: 1) }
                Button("Next Week") { setDue(dayOffset: 7) }
                Divider()
                Button("Remove Due Date") {
                    model.removeDueDateOfSelection()
                }
            } label: {
                Label("Due Date", systemImage: "calendar")
            }
            Button(role: .destructive) {
                model.deleteSelection(undoManager: undoManager)
            } label: {
                Label("Delete", systemImage: "trash")
            }
            .accessibilityIdentifier("bulk.delete")
        }
        .labelStyle(.iconOnly)
        .font(.title3)
        .padding(.horizontal, TFSpacing.large)
        .padding(.vertical, TFSpacing.medium)
        .glassEffect(.regular, in: .capsule)
        .padding()
    }

    private func setDue(dayOffset: Int) {
        model.setDueDateOfSelection(dayOffset: dayOffset, now: dependencies.refresh.key.now, calendar: .current)
    }
}
