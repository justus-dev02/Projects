import SwiftUI
import ProjectsCore
import ProjectsData
import ProjectsDesignSystem

// The cards of the task detail page. Each card is a ``CardSection`` like on "Today"; actions that
// lists offer as swipe gestures are available through context menus and visible buttons.
// The cards show `model.task` and send every change to ``TaskDetailModel``.

// MARK: - Labels

struct TaskLabelsSection: View {
    let model: TaskDetailModel

    var body: some View {
        let task = model.task
        let labels = task.project?.workspace?.sortedLabels ?? []
        if !labels.isEmpty {
            CardSection(title: Text("Labels"), subtitle: Text("Tap to add or remove")) {
                FlowLayout(spacing: TFSpacing.small) {
                    ForEach(labels) { label in
                        let isOn = task.labelIDs.contains(label.id)
                        Button {
                            model.toggleLabel(label)
                        } label: {
                            LabelChip(name: label.name, colorHex: label.colorHex, isSelected: isOn)
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(isOn ? .isSelected : [])
                    }
                }
                .cardRow()
            }
        }
    }
}

// MARK: - Subtasks

struct SubtasksSection: View {
    @Bindable var model: TaskDetailModel

    var body: some View {
        let task = model.task
        let subtasks = task.sortedSubtasks
        CardSection(
            title: Text("Subtasks"),
            subtitle: task.subtaskCount > 0 ? Text("\(task.completedSubtaskCount) of \(task.subtaskCount) done") : nil
        ) {
            if task.subtaskCount > 0 {
                TFProgressBar(progress: Double(task.completedSubtaskCount) / Double(task.subtaskCount), tint: TFColor.success)
                    .padding(.vertical, TFSpacing.small)
                    .accessibilityHidden(true)
            }
            ForEach(Array(subtasks.enumerated()), id: \.element.id) { index, subtask in
                HStack(spacing: TFSpacing.medium) {
                    Button {
                        model.toggleSubtask(subtask)
                    } label: {
                        Image(systemName: subtask.isCompleted ? "checkmark.square.fill" : "square")
                            .font(.title3)
                            .foregroundStyle(subtask.isCompleted ? TFColor.success : .secondary)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(subtask.isCompleted ? Text("Mark as Open") : Text("Mark as Done"))
                    Text(subtask.title)
                        .strikethrough(subtask.isCompleted)
                        .foregroundStyle(subtask.isCompleted ? .secondary : .primary)
                }
                .cardRow()
                .accessibilityElement(children: .combine)
                .accessibilityValue(subtask.isCompleted ? Text("Done") : Text("Open"))
                .contextMenu {
                    stepButtons(index: index)
                    Divider()
                    Button(role: .destructive) {
                        model.deleteSubtask(subtask)
                    } label: {
                        Label("Delete", systemImage: "trash")
                    }
                }
                CardDivider()
            }
            CardAddField(systemImage: "plus", prompt: "Add subtask", text: $model.newSubtaskTitle, identifier: "subtasks.new", onSubmit: model.addSubtask)
        }
    }

    @ViewBuilder
    private func stepButtons(index: Int) -> some View {
        Button {
            model.moveSubtask(at: index, .upward)
        } label: {
            Label("Move Up", systemImage: "arrow.up")
        }
        .disabled(!model.canMoveSubtask(at: index, .upward))
        Button {
            model.moveSubtask(at: index, .downward)
        } label: {
            Label("Move Down", systemImage: "arrow.down")
        }
        .disabled(!model.canMoveSubtask(at: index, .downward))
    }
}

// MARK: - Dependencies

struct DependenciesSection: View {
    let model: TaskDetailModel

    var body: some View {
        let task = model.task
        let candidates = model.blockerCandidates
        CardSection(
            title: Text("Blocked By"),
            footer: task.isBlocked && !task.isCompleted
                ? Text("This task stays in “To Do” until all blocking tasks are done.")
                : Text("A task with open blocking tasks cannot be started or completed.")
        ) {
            ForEach(task.blockers) { blocker in
                CardNavigationRow(route: .task(blocker.id)) {
                    HStack(spacing: TFSpacing.medium) {
                        Image(systemName: blocker.status.symbolName)
                            .foregroundStyle(blocker.status.color)
                            .accessibilityHidden(true)
                        Text(blocker.title)
                            .strikethrough(blocker.isCompleted)
                            .foregroundStyle(blocker.isCompleted ? .secondary : .primary)
                        Spacer(minLength: 0)
                        StatusBadge(blocker.status)
                    }
                }
                .contextMenu {
                    Button("Remove Dependency", role: .destructive) {
                        model.removeBlocker(blocker)
                    }
                }
                CardDivider()
            }
            if !candidates.isEmpty {
                Menu {
                    ForEach(candidates) { candidate in
                        Button {
                            model.addBlocker(candidate)
                        } label: {
                            Label(candidate.title, systemImage: candidate.status.symbolName)
                        }
                    }
                } label: {
                    Label("Add Blocking Task", systemImage: "link.badge.plus")
                        .cardRow()
                }
                .buttonStyle(.borderless)
                .accessibilityIdentifier("dependencies.add")
            } else if task.blockers.isEmpty {
                Text("There are no other tasks in this project yet.")
                    .foregroundStyle(.secondary)
                    .cardRow()
            }
            if !task.dependents.isEmpty {
                CardDivider()
                LabeledContent("Blocks") {
                    Text(task.dependents.map(\.title).formatted(.list(type: .and)))
                        .multilineTextAlignment(.trailing)
                }
                .cardRow()
            }
        }
    }
}

// MARK: - People

struct TaskPeopleSection: View {
    let model: TaskDetailModel

    var body: some View {
        PeopleEditorSection(
            names: model.task.personNames,
            onAdd: model.addPerson(named:),
            onRemove: model.removePerson(named:)
        )
    }
}

// MARK: - Questions

struct QuestionsSection: View {
    @Bindable var model: TaskDetailModel

    var body: some View {
        let task = model.task
        CardSection(
            title: Text("Open Questions"),
            subtitle: task.openQuestionCount > 0 ? Text("\(task.openQuestionCount) open") : nil
        ) {
            ForEach(task.sortedQuestions) { question in
                HStack(alignment: .firstTextBaseline, spacing: TFSpacing.medium) {
                    Button {
                        model.toggleQuestion(question)
                    } label: {
                        Image(systemName: question.isAnswered ? "checkmark.bubble.fill" : "questionmark.bubble")
                            .font(.title3)
                            .foregroundStyle(question.isAnswered ? TFColor.success : TFColor.warning)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(question.isAnswered ? Text("Mark as Open") : Text("Mark as Answered"))
                    VStack(alignment: .leading, spacing: TFSpacing.xxSmall) {
                        Text(question.text)
                            .foregroundStyle(question.isAnswered ? .secondary : .primary)
                        if let answeredAt = question.answeredAt {
                            Text("Answered \(answeredAt.formatted(.relative(presentation: .named)))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .cardRow()
                .accessibilityElement(children: .combine)
                .accessibilityValue(question.isAnswered ? Text("Answered") : Text("Open"))
                .contextMenu {
                    Button("Edit") { model.beginEditing(question) }
                    Button("Delete", role: .destructive) { model.deleteQuestion(question) }
                }
                CardDivider()
            }
            CardAddField(
                systemImage: "plus.bubble", prompt: "Add a question", text: $model.newQuestion,
                axis: .vertical, identifier: "questions.new", onSubmit: model.addQuestion
            )
        }
    }
}

// MARK: - Custom fields

struct CustomFieldsSection: View {
    let model: TaskDetailModel

    var body: some View {
        let definitions = model.task.project?.sortedCustomFields ?? []
        CardSection(title: Text("Fields")) {
            ForEach(definitions) { definition in
                CustomFieldValueEditor(model: model, definition: definition)
                    .cardRow()
                if definition.id != definitions.last?.id {
                    CardDivider()
                }
            }
        }
    }
}

private struct CustomFieldValueEditor: View {
    let model: TaskDetailModel
    let definition: CustomFieldDefinition
    @State private var text = ""
    @State private var hasLoaded = false

    private var storedValue: String {
        model.storedValue(of: definition)
    }

    var body: some View {
        Group {
            switch definition.type {
            case .text, .url:
                LabeledContent(definition.name) {
                    TextField(definition.name, text: $text, prompt: Text(definition.isRequired ? "Required" : "Optional"))
                        .multilineTextAlignment(.trailing)
                        .cardTextField()
                        .onSubmit { commit(text) }
                        #if os(iOS)
                        .keyboardType(definition.type == .url ? .URL : .default)
                        .textInputAutocapitalization(definition.type == .url ? .never : .sentences)
                        #endif
                }
            case .number:
                LabeledContent(definition.name) {
                    TextField(definition.name, text: $text, prompt: Text("0"))
                        .multilineTextAlignment(.trailing)
                        .cardTextField()
                        .onSubmit { model.setCustomNumber(text, for: definition) }
                        #if os(iOS)
                        .keyboardType(.decimalPad)
                        #endif
                }
            case .date:
                DatePicker(definition.name, selection: Binding(
                    get: { CustomFieldCodec.decodeDate(storedValue) ?? .now },
                    set: { commit(CustomFieldCodec.encode(date: $0)) }
                ), displayedComponents: .date)
            case .checkbox:
                Toggle(definition.name, isOn: Binding(
                    get: { CustomFieldCodec.decodeBool(storedValue) },
                    set: { commit(CustomFieldCodec.encode(bool: $0)) }
                ))
            case .choice:
                LabeledContent(definition.name) {
                    Picker(definition.name, selection: Binding(
                        get: { storedValue },
                        set: { commit($0) }
                    )) {
                        Text("None").tag("")
                        ForEach(definition.options, id: \.self) { option in
                            Text(option).tag(option)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .fixedSize()
                }
            }
        }
        .onAppear(perform: load)
        .onDisappear {
            if definition.type == .text || definition.type == .url, text != storedValue { commit(text) }
            if definition.type == .number { model.setCustomNumber(text, for: definition) }
        }
    }

    private func load() {
        guard !hasLoaded else { return }
        hasLoaded = true
        if definition.type == .number, let number = CustomFieldCodec.decodeNumber(storedValue) {
            text = number.formatted(.number.grouping(.never))
        } else {
            text = storedValue
        }
    }

    private func commit(_ raw: String) {
        model.setCustomField(raw, for: definition)
    }
}

// MARK: - Comments

struct CommentsSection: View {
    @Bindable var model: TaskDetailModel

    var body: some View {
        let task = model.task
        CardSection(
            title: Text("Comments"),
            subtitle: task.hasComments ? Text("\(task.comments?.count ?? 0) comments") : nil
        ) {
            ForEach(task.sortedComments) { comment in
                VStack(alignment: .leading, spacing: TFSpacing.xSmall) {
                    Text(comment.text)
                        .textSelection(.enabled)
                    if model.isFromAnotherDevice(comment) {
                        Label("From another device", systemImage: "icloud")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .labelStyle(.tfCompact)
                    }
                    HStack(spacing: TFSpacing.xSmall) {
                        Text(comment.createdAt, format: .relative(presentation: .named))
                        if comment.updatedAt > comment.createdAt.addingTimeInterval(1) {
                            Text("(edited)")
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                .cardRow()
                .contextMenu {
                    Button("Edit") { model.beginEditing(comment) }
                    Button("Delete", role: .destructive) { model.deleteComment(comment) }
                }
                CardDivider()
            }
            HStack(alignment: .bottom, spacing: TFSpacing.medium) {
                TextField("Add a comment", text: $model.newComment, axis: .vertical)
                    .lineLimit(1...5)
                    .cardTextField()
                    .accessibilityIdentifier("comments.new")
                Button {
                    model.sendComment()
                } label: {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.title2)
                }
                .buttonStyle(.borderless)
                .disabled(!model.canSendComment)
                .accessibilityLabel(Text("Send Comment"))
            }
            .cardRow()
        }
    }
}

// MARK: - Editing a comment or question

extension View {
    /// The alert that edits the comment or question of ``TaskDetailModel/edit``.
    func taskDetailEditAlert(_ model: TaskDetailModel) -> some View {
        modifier(TaskDetailEditAlert(model: model))
    }
}

private struct TaskDetailEditAlert: ViewModifier {
    @Bindable var model: TaskDetailModel

    private var title: LocalizedStringKey {
        if case .question = model.edit?.target { "Edit Question" } else { "Edit Comment" }
    }

    private var fieldTitle: LocalizedStringKey {
        if case .question = model.edit?.target { "Question" } else { "Comment" }
    }

    func body(content: Content) -> some View {
        content.alert(title, isPresented: Binding(get: { model.edit != nil }, set: { if !$0 { model.cancelEdit() } })) {
            TextField(fieldTitle, text: Binding(get: { model.edit?.text ?? "" }, set: { model.edit?.text = $0 }))
            Button("Cancel", role: .cancel) { model.cancelEdit() }
            Button("Save") { model.saveEdit() }
        }
    }
}

// MARK: - Activity

struct ActivitySection: View {
    let task: TaskItem
    @State private var isExpanded = false

    var body: some View {
        let entries = task.sortedActivity
        CardSection(title: Text("Activity"), subtitle: Text("\(entries.count) entries")) {
            DisclosureGroup(isExpanded: $isExpanded) {
                ForEach(entries) { entry in
                    CardDivider()
                    HStack(alignment: .firstTextBaseline, spacing: TFSpacing.medium) {
                        Image(systemName: entry.kind.symbolName)
                            .foregroundStyle(.secondary)
                            .frame(width: 24)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: TFSpacing.xxSmall) {
                            Text(entry.message)
                            Text(entry.createdAt, format: .dateTime.day().month().hour().minute())
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .cardRow()
                    .accessibilityElement(children: .combine)
                }
            } label: {
                Text(isExpanded ? "Hide History" : "Show History")
                    .cardRow()
            }
        }
    }
}
