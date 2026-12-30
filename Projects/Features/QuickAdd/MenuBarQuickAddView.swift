import SwiftUI
import ProjectsCore
import ProjectsData
import ProjectsDesignSystem

#if os(macOS)
import AppKit

/// Quick Add in the menu bar (macOS): one line becomes a task without switching to the app.
/// Uses the same parser and preview as ``QuickAddView``; Return adds and keeps the field open.
struct MenuBarQuickAddView: View {

    @Environment(AppDependencies.self) private var dependencies
    @Environment(\.openWindow) private var openWindow
    @State private var model: QuickAddModel?
    /// The confirmation below the field; the app's toasts live in the main window.
    @State private var confirmation: String?
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: TFSpacing.medium) {
            Text("Quick Add")
                .font(.headline)
            if let model {
                form(model)
            }
            Divider()
            HStack {
                Button("Open Projects", action: openMainWindow)
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
                    .keyboardShortcut("q")
            }
            .buttonStyle(.borderless)
        }
        .padding(TFSpacing.large)
        .frame(width: 380)
        .onAppear {
            // A fresh model each time the menu opens, so new projects appear in the picker.
            model = dependencies.makeQuickAddModel(projectID: nil)
            confirmation = nil
            isFocused = true
        }
    }

    @ViewBuilder
    private func form(_ model: QuickAddModel) -> some View {
        @Bindable var model = model
        if model.projects.isEmpty {
            Text("Create a project first.")
                .foregroundStyle(.secondary)
        } else {
            TextField("Task", text: $model.text, prompt: Text("Call Anna tomorrow 9am !high #work"))
                .textFieldStyle(.roundedBorder)
                .focused($isFocused)
                .onSubmit { add(model) }
                .accessibilityIdentifier("menuBar.quickAdd.text")
            if let plan = model.plan, !model.text.isEmpty {
                summary(plan)
            } else if let confirmation {
                Label(confirmation, systemImage: "checkmark.circle.fill")
                    .font(.callout)
                    .foregroundStyle(TFColor.success)
            }
            Picker("Project", selection: $model.defaultProjectID) {
                ForEach(model.projects) { project in
                    Label(project.name, systemImage: project.symbolName).tag(Optional(project.id))
                }
            }
            HStack {
                Text("Used when the text names no project with @.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Add") { add(model) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!model.canAdd)
            }
        }
    }

    /// What will be created, in one line: title, project and due date.
    private func summary(_ plan: QuickAddPlan) -> some View {
        VStack(alignment: .leading, spacing: TFSpacing.xxSmall) {
            Text(plan.parsed.title.isEmpty ? String(localized: "Missing") : plan.parsed.title)
                .foregroundStyle(plan.parsed.title.isEmpty ? TFColor.danger : .primary)
                .lineLimit(1)
            HStack(spacing: TFSpacing.small) {
                if let project = plan.project {
                    Label(project.name, systemImage: project.symbolName)
                }
                if let due = plan.parsed.dueDate {
                    Label {
                        Text(due, format: .dateTime.weekday().day().month().hour().minute())
                    } icon: {
                        Image(systemName: "calendar")
                    }
                }
                if let priority = plan.parsed.priority {
                    PriorityBadge(priority)
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .labelStyle(.tfCompact)
        }
        .accessibilityElement(children: .combine)
    }

    private func add(_ model: QuickAddModel) {
        let title = model.plan?.parsed.title ?? ""
        let projectName = model.plan?.project?.name ?? ""
        if model.add() {
            confirmation = String(localized: "“\(title)” added to \(projectName)", comment: "Toast after Quick Add")
        }
    }

    private func openMainWindow() {
        NSApp.activate()
        if let window = NSApp.windows.first(where: { $0.canBecomeMain }) {
            window.makeKeyAndOrderFront(nil)
        } else {
            openWindow(id: ProjectsApp.mainWindowID)
        }
    }
}
#endif
