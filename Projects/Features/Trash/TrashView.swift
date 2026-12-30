import SwiftData
import SwiftUI
import ProjectsCore
import ProjectsData
import ProjectsDesignSystem

/// Deleted tasks. They can be restored for ``TrashPolicy/retentionDays`` days, then they are
/// removed automatically.
struct TrashView: View {
    @Environment(AppDependencies.self) private var dependencies
    @Query(sort: \TrashedTask.deletedAt, order: .reverse) private var entries: [TrashedTask]
    @State private var model: TrashModel
    @State private var confirmsEmptying = false

    init(model: @autoclosure @escaping () -> TrashModel) {
        _model = State(wrappedValue: model())
    }

    var body: some View {
        PageScrollView {
            PageHeader(
                eyebrow: Text("Trash"),
                title: entries.isEmpty ? Text("The trash is empty.") : Text("\(entries.count) deleted tasks")
            )
            if entries.isEmpty {
                ContentUnavailableView(
                    "No Deleted Tasks",
                    systemImage: "trash",
                    description: Text("Deleted tasks stay here for \(TrashPolicy.retentionDays) days.")
                )
                .frame(maxWidth: .infinity, minHeight: 280)
            } else {
                CardSection(
                    title: Text("Deleted Tasks"),
                    footer: Text("Tasks are removed for good \(TrashPolicy.retentionDays) days after they were deleted.")
                ) {
                    ForEach(entries) { entry in
                        row(entry)
                        if entry.id != entries.last?.id {
                            CardDivider()
                        }
                    }
                }
            }
        }
        .navigationTitle("Trash")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Empty Trash", role: .destructive) { confirmsEmptying = true }
                    .disabled(entries.isEmpty)
                    .accessibilityIdentifier("trash.empty")
            }
        }
        .deleteConfirmation(
            "Empty Trash?",
            message: "All tasks in the trash and their attachments will be deleted. This cannot be undone.",
            isPresented: $confirmsEmptying
        ) {
            model.empty()
        }
        .confirmationDialog(
            "Restore to Which Project?",
            isPresented: Binding(get: { model.entryNeedingProject != nil }, set: { if !$0 { model.entryNeedingProject = nil } }),
            titleVisibility: .visible,
            presenting: model.entryNeedingProject
        ) { entry in
            ForEach(model.restoreTargets()) { project in
                Button(project.name) { model.restore(entry, into: project) }
            }
        } message: { entry in
            Text("The project “\(entry.projectName)” no longer exists.")
        }
    }

    private func row(_ entry: TrashedTask) -> some View {
        let days = model.daysRemaining(entry, now: dependencies.refresh.key.now)
        return HStack(spacing: TFSpacing.medium) {
            VStack(alignment: .leading, spacing: TFSpacing.xxSmall) {
                Text(entry.title)
                    .lineLimit(2)
                Text("\(entry.projectName) · deleted \(entry.deletedAt.formatted(.relative(presentation: .named)))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text("Removed in \(days) days")
                    .font(.caption)
                    .foregroundStyle(days <= 3 ? TFColor.warning : .secondary)
            }
            Spacer(minLength: 0)
            Button {
                model.restore(entry)
            } label: {
                Label("Restore", systemImage: "arrow.uturn.backward")
            }
            .buttonStyle(.borderless)
            .accessibilityIdentifier("trash.restore")
        }
        .cardRow()
        .accessibilityElement(children: .combine)
        .accessibilityAction(named: Text("Restore")) { model.restore(entry) }
        .contextMenu {
            Button {
                model.restore(entry)
            } label: {
                Label("Restore", systemImage: "arrow.uturn.backward")
            }
            Button(role: .destructive) {
                model.deletePermanently(entry)
            } label: {
                Label("Delete Permanently", systemImage: "trash")
            }
        }
    }
}
