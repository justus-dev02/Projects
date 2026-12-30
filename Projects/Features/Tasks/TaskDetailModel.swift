import Foundation
import Observation
import ProjectsCore
import ProjectsData

/// The actions of the task detail page and the state of its input fields.
///
/// The sections of the page show the task (read directly from the model object, so they stay
/// reactive) and call this model for every change. The model holds the rules a view should not:
/// which tasks may block this one, when an input is cleared, how a number field is parsed.
@Observable
final class TaskDetailModel {
    let task: TaskItem

    var newSubtaskTitle = ""
    var newQuestion = ""
    var newComment = ""

    /// A comment or question being edited in an alert.
    struct Edit {
        enum Target {
            case comment(TaskComment)
            case question(TaskQuestion)
        }

        let target: Target
        var text: String
    }

    var edit: Edit?

    @ObservationIgnored private let workflow: any TaskWorkflow
    @ObservationIgnored private let bulk: any TaskBulkEditing
    @ObservationIgnored private let content: any TaskContentEditing
    @ObservationIgnored private let collaboration: any TaskCollaborating
    @ObservationIgnored private let backgroundWork: BackgroundWork
    @ObservationIgnored private let errors: ErrorCenter
    @ObservationIgnored private let installation: Installation

    init(
        task: TaskItem,
        workflow: any TaskWorkflow,
        bulk: any TaskBulkEditing,
        content: any TaskContentEditing,
        collaboration: any TaskCollaborating,
        backgroundWork: BackgroundWork,
        errors: ErrorCenter,
        installation: Installation
    ) {
        self.task = task
        self.workflow = workflow
        self.bulk = bulk
        self.content = content
        self.collaboration = collaboration
        self.backgroundWork = backgroundWork
        self.errors = errors
        self.installation = installation
    }

    // MARK: Status and priority

    /// The statuses the task can have: its project's columns in board order (ADR 0010).
    var statusOptions: [BoardColumn] {
        task.project?.sortedColumns ?? []
    }

    /// The column that stands for the task's status, `nil` when the board has none for it.
    var currentStatusColumn: BoardColumn? {
        guard let column = task.column, column.status == task.status else { return nil }
        return column
    }

    /// Gives the task the status of a column (it moves to the end of that column).
    func setStatus(_ column: BoardColumn) {
        guard column.id != currentStatusColumn?.id else { return }
        errors.perform { try workflow.move(task, to: column) }
    }

    /// `false` while open blockers keep the task from taking the column's status.
    func canChoose(_ column: BoardColumn) -> Bool {
        task.canChangeStatus(to: column.status)
    }

    func setPriority(_ priority: TaskPriority) {
        errors.perform { try bulk.setPriority([task], to: priority) }
    }

    // MARK: Labels

    func toggleLabel(_ label: TaskLabel) {
        errors.perform { try content.toggleLabel(label, on: task) }
    }

    // MARK: Subtasks

    var canAddSubtask: Bool { !Self.isBlank(newSubtaskTitle) }

    /// Adds the typed subtask and clears the field, unless the title was rejected.
    func addSubtask() {
        guard canAddSubtask else { return }
        let title = newSubtaskTitle
        if errors.perform({ try content.addSubtask(to: task, title: title) }) {
            newSubtaskTitle = ""
        }
    }

    func toggleSubtask(_ subtask: Subtask) {
        errors.perform { try content.toggleSubtask(subtask) }
    }

    func deleteSubtask(_ subtask: Subtask) {
        errors.perform { try content.deleteSubtask(subtask) }
    }

    /// Whether the subtask at `index` can move one step in `direction`.
    func canMoveSubtask(at index: Int, _ direction: StepMove.Direction) -> Bool {
        StepMove.targetIndex(from: index, direction: direction, count: task.subtaskCount) != nil
    }

    func moveSubtask(at index: Int, _ direction: StepMove.Direction) {
        guard let destination = StepMove.onMoveDestination(from: index, direction: direction, count: task.subtaskCount) else { return }
        errors.perform {
            try content.moveSubtasks(of: task, fromOffsets: IndexSet(integer: index), toOffset: destination)
        }
    }

    // MARK: Dependencies

    /// Tasks of the same project that can block this one without creating a cycle, by title.
    var blockerCandidates: [TaskItem] {
        let projectTasks = (task.project?.taskList ?? [])
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        var graph: [UUID: Set<UUID>] = [:]
        for item in projectTasks {
            graph[item.id] = Set((item.blockedBy ?? []).map(\.id))
        }
        let allowed = Set(DependencyGraph.possibleBlockers(for: task.id, among: projectTasks.map(\.id), blockers: graph))
        return projectTasks.filter { allowed.contains($0.id) }
    }

    func addBlocker(_ blocker: TaskItem) {
        errors.perform { try workflow.addDependency(task, blockedBy: blocker) }
    }

    func removeBlocker(_ blocker: TaskItem) {
        errors.perform { try workflow.removeDependency(task, blockedBy: blocker) }
    }

    // MARK: People

    /// - Returns: `true` when the name was accepted, so the input field can be cleared.
    @discardableResult
    func addPerson(named name: String) -> Bool {
        errors.perform { try collaboration.addPerson(named: name, to: task) }
    }

    func removePerson(named name: String) {
        errors.perform { try collaboration.removePerson(named: name, from: task) }
    }

    // MARK: Questions

    var canAddQuestion: Bool { !Self.isBlank(newQuestion) }

    func addQuestion() {
        guard canAddQuestion else { return }
        let text = newQuestion
        if errors.perform({ try collaboration.addQuestion(to: task, text: text) }) {
            newQuestion = ""
        }
    }

    func toggleQuestion(_ question: TaskQuestion) {
        errors.perform { try collaboration.toggleQuestion(question) }
    }

    func deleteQuestion(_ question: TaskQuestion) {
        errors.perform { try collaboration.deleteQuestion(question) }
    }

    // MARK: Comments

    var canSendComment: Bool { !Self.isBlank(newComment) }

    func sendComment() {
        guard canSendComment else { return }
        let text = newComment
        if errors.perform({ try collaboration.addComment(to: task, text: text) }) {
            newComment = ""
        }
    }

    func deleteComment(_ comment: TaskComment) {
        errors.perform { try collaboration.deleteComment(comment) }
    }

    /// `true` for comments that another installation wrote (they arrived through iCloud).
    func isFromAnotherDevice(_ comment: TaskComment) -> Bool {
        !comment.authorDeviceID.isEmpty && comment.authorDeviceID != installation.id
    }

    /// Marks comments from other devices as read. Called while the page is visible.
    func markCommentsRead() {
        errors.perform { try collaboration.markCommentsRead(of: task) }
    }

    // MARK: Editing comments and questions

    func beginEditing(_ comment: TaskComment) {
        edit = Edit(target: .comment(comment), text: comment.text)
    }

    func beginEditing(_ question: TaskQuestion) {
        edit = Edit(target: .question(question), text: question.text)
    }

    func saveEdit() {
        guard let edit else { return }
        self.edit = nil
        switch edit.target {
        case .comment(let comment):
            errors.perform { try collaboration.editComment(comment, text: edit.text) }
        case .question(let question):
            errors.perform { try collaboration.editQuestion(question, text: edit.text) }
        }
    }

    func cancelEdit() {
        edit = nil
    }

    // MARK: Custom fields

    /// The stored, normalised value of a field (empty when unset).
    func storedValue(of definition: CustomFieldDefinition) -> String {
        task.customFieldValue(for: definition)?.value ?? ""
    }

    /// Stores a field value in its stored format, unless it did not change.
    func setCustomField(_ raw: String, for definition: CustomFieldDefinition) {
        guard raw != storedValue(of: definition) else { return }
        errors.perform { try content.setCustomFieldValue(raw, for: definition, on: task) }
    }

    /// Stores a number typed in the user's locale ("1,5" in German). Empty input removes the value.
    func setCustomNumber(_ text: String, for definition: CustomFieldDefinition, locale: Locale = .current) {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else {
            setCustomField("", for: definition)
            return
        }
        guard let number = try? Double(trimmed, format: .number.locale(locale)) else {
            errors.present(ProjectsError.invalidCustomFieldValue(fieldName: definition.name))
            return
        }
        setCustomField(CustomFieldCodec.encode(number: number), for: definition)
    }

    // MARK: Attachments

    /// Files are read and stored in the background store, so large attachments do not block the UI.
    func addAttachments(from urls: [URL]) async {
        for url in urls {
            await backgroundWork.addAttachment(toTaskWithID: task.id, from: url)
        }
    }

    func deleteAttachment(_ attachment: TaskAttachment) {
        errors.perform { try content.deleteAttachment(attachment) }
    }

    func present(_ error: any Error) {
        errors.present(error)
    }

    private static func isBlank(_ text: String) -> Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
