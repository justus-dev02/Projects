import SwiftUI
import ProjectsCore
import ProjectsData
import ProjectsDesignSystem
import UniformTypeIdentifiers

/// Imports tasks from a CSV file (the export of Projects, Todoist or any table with a title
/// column) or from Apple Reminders into one project.
struct ImportView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var model: ImportModel
    @State private var isChoosingFile = false

    init(model: @autoclosure @escaping () -> ImportModel) {
        _model = State(wrappedValue: model())
    }

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            PageScrollView {
                CardSection(title: Text("Source")) {
                    Picker("Source", selection: $model.source) {
                        Text("CSV File").tag(ImportModel.Source.file)
                        Text("Apple Reminders").tag(ImportModel.Source.reminders)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .cardRow()
                }
                switch model.source {
                case .file: fileSection
                case .reminders: remindersSection
                }
                if !model.foundTasks.isEmpty {
                    foundSection
                    targetSection
                }
            }
            .sheetPage()
            .navigationTitle("Import Tasks")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Import") {
                        Task {
                            if await model.runImport() { dismiss() }
                        }
                    }
                    .disabled(!model.canImport)
                    .accessibilityIdentifier("import.run")
                }
            }
            .fileImporter(isPresented: $isChoosingFile, allowedContentTypes: [.commaSeparatedText, .plainText]) { result in
                if case .success(let url) = result {
                    Task { await model.readFile(at: url) }
                }
            }
            .overlay {
                if model.isWorking { ProgressView() }
            }
        }
    }

    private var fileSection: some View {
        CardSection(
            title: nil,
            // swiftlint:disable:next line_length
            footer: Text("Reads the CSV export of Projects and of Todoist, or any table whose first row names the columns, such as “Title”, “Notes”, “Due date”, “Priority” and “Labels”.")
        ) {
            Button {
                isChoosingFile = true
            } label: {
                Label("Choose CSV File…", systemImage: "doc.badge.plus")
                    .cardRow()
            }
            .buttonStyle(.borderless)
            .accessibilityIdentifier("import.chooseFile")
        }
    }

    @ViewBuilder
    private var remindersSection: some View {
        @Bindable var model = model
        CardSection(title: nil, footer: Text("Reads title, notes, due date and priority. Subtasks of reminders are not available to other apps.")) {
            CardRows {
                if model.reminderLists.isEmpty {
                    Button {
                        Task { await model.loadReminderLists() }
                    } label: {
                        Label("Show Reminder Lists", systemImage: "list.bullet")
                            .cardRow()
                    }
                    .buttonStyle(.borderless)
                } else {
                    ForEach(model.reminderLists) { list in
                        Toggle(list.title, isOn: Binding(
                            get: { model.selectedListIDs.contains(list.id) },
                            set: { isOn in
                                if isOn { model.selectedListIDs.insert(list.id) } else { model.selectedListIDs.remove(list.id) }
                            }
                        ))
                        .cardRow()
                    }
                    Toggle("Include Completed Reminders", isOn: $model.includesCompletedReminders)
                        .cardRow()
                    Button {
                        Task { await model.readReminders() }
                    } label: {
                        Label("Read Reminders", systemImage: "arrow.down.circle")
                            .cardRow()
                    }
                    .buttonStyle(.borderless)
                    .disabled(model.selectedListIDs.isEmpty)
                }
            }
        }
    }

    private var foundSection: some View {
        CardSection(
            title: Text("\(model.foundTasks.count) tasks found"),
            subtitle: model.foundDescription.map { Text($0) },
            footer: model.skippedRows > 0 ? Text("\(model.skippedRows) rows without a title are left out.") : nil
        ) {
            CardRows {
                ForEach(Array(model.foundTasks.prefix(5).enumerated()), id: \.offset) { _, task in
                    HStack {
                        Text(task.title).lineLimit(1)
                        Spacer(minLength: TFSpacing.small)
                        if let due = task.dueDate {
                            Text(due, format: .dateTime.day().month())
                                .foregroundStyle(.secondary)
                        }
                        PriorityBadge(task.priority)
                    }
                    .cardRow()
                }
                if model.foundTasks.count > 5 {
                    Text("and \(model.foundTasks.count - 5) more")
                        .foregroundStyle(.secondary)
                        .cardRow()
                }
            }
        }
        .accessibilityIdentifier("import.found")
    }

    @ViewBuilder
    private var targetSection: some View {
        @Bindable var model = model
        CardSection(title: Text("Import Into")) {
            CardRows {
                if model.projects.isEmpty {
                    Text("Create a project first.")
                        .foregroundStyle(.secondary)
                        .cardRow()
                } else {
                    CardPicker(title: "Project", selection: $model.projectID) {
                        ForEach(model.projects) { project in
                            Label(project.name, systemImage: project.symbolName).tag(Optional(project.id))
                        }
                    }
                }
                Toggle("Create Missing Labels", isOn: $model.createsMissingLabels)
                    .cardRow()
            }
        }
    }
}
