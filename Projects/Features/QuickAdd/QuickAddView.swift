import SwiftUI
import ProjectsCore
import ProjectsData
import ProjectsDesignSystem

/// One line for a new task: "Angebot schicken morgen 9 Uhr !hoch #kunde @website".
/// Return adds the task and keeps the sheet open for the next one.
struct QuickAddView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var model: QuickAddModel
    @FocusState private var isFocused: Bool

    init(model: @autoclosure @escaping () -> QuickAddModel) {
        _model = State(wrappedValue: model())
    }

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            PageScrollView {
                CardSection(title: nil, footer: Text(Self.syntaxHelp)) {
                    TextField("Task", text: $model.text, prompt: Text("Call Anna tomorrow 9am !high #work"), axis: .vertical)
                        .font(.title3)
                        .lineLimit(1...3)
                        .focused($isFocused)
                        .onSubmit { model.add() }
                        .submitLabel(.done)
                        .cardTextField()
                        .cardRow()
                        .accessibilityIdentifier("quickAdd.text")
                }
                if let plan = model.plan, !model.text.isEmpty {
                    preview(plan)
                }
                if model.projects.isEmpty {
                    Text("Create a project first.")
                        .foregroundStyle(.secondary)
                } else {
                    CardSection(title: nil, footer: Text("Used when the text names no project with @.")) {
                        CardPicker(title: "Project", selection: $model.defaultProjectID) {
                            ForEach(model.projects) { project in
                                Label(project.name, systemImage: project.symbolName).tag(Optional(project.id))
                            }
                        }
                    }
                }
            }
            .sheetPage()
            .navigationTitle("Quick Add")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") { model.add() }
                        .disabled(!model.canAdd)
                        .accessibilityIdentifier("quickAdd.add")
                }
            }
            .onAppear { isFocused = true }
        }
    }

    /// What will be created, as the parser understood it.
    private func preview(_ plan: QuickAddPlan) -> some View {
        CardSection(title: Text("Will Be Created")) {
            CardRows {
                LabeledContent("Title") {
                    Text(plan.parsed.title.isEmpty ? String(localized: "Missing") : plan.parsed.title)
                        .foregroundStyle(plan.parsed.title.isEmpty ? TFColor.danger : .primary)
                }
                .cardRow()
                if let project = plan.project {
                    LabeledContent("Project") {
                        Label(project.name, systemImage: project.symbolName).labelStyle(.tfCompact)
                    }
                    .cardRow()
                }
                if let due = plan.parsed.dueDate {
                    LabeledContent("Due") {
                        Text(due, format: .dateTime.weekday().day().month().hour().minute())
                    }
                    .cardRow()
                }
                if let priority = plan.parsed.priority {
                    LabeledContent("Priority") { PriorityBadge(priority) }
                        .cardRow()
                }
                if !plan.parsed.labelNames.isEmpty {
                    LabeledContent("Labels") {
                        Text(plan.parsed.labelNames.formatted(.list(type: .and)))
                    }
                    .cardRow()
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("quickAdd.preview")
    }

    private static let syntaxHelp = String(
        // swiftlint:disable:next line_length
        localized: "Dates like “tomorrow 9am”, “Friday” or “24.12.”, priority with “!high” or “!1”, labels with “#”, a project with “@”. German works too: “morgen 9 Uhr !hoch”.",
        comment: "Quick Add help"
    )
}
