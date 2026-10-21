import Foundation
import ProjectsCore

// The interfaces the app depends on. `AppDependencies` stores the services as these protocols, so
// app code (views, coordinators, intents) can be tested with fakes and never names a concrete
// service. The services inside this package keep using each other directly.
//
// Protocol requirements cannot have default arguments. Each requirement carries the full parameter
// list; an extension adds the short form callers use, as an overload without the last defaulted
// parameter, so it can never resolve to itself.

// MARK: - Workspaces

public protocol WorkspaceServicing: AnyObject {
    func workspace(id: UUID) throws -> Workspace?
    func workspaces(includeArchived: Bool) throws -> [Workspace]
    @discardableResult
    func create(name: String, details: String, colorHex: String, symbolName: String, addDefaultLabels: Bool) throws -> Workspace
    func update(_ workspace: Workspace, name: String, details: String, colorHex: String, symbolName: String) throws
    func setArchived(_ workspace: Workspace, _ isArchived: Bool) throws
    func delete(_ workspace: Workspace) throws
    @discardableResult
    func createLabel(in workspace: Workspace, name: String, colorHex: String) throws -> TaskLabel
    func updateLabel(_ label: TaskLabel, name: String, colorHex: String) throws
    func deleteLabel(_ label: TaskLabel) throws
}

extension WorkspaceServicing {
    public func workspaces() throws -> [Workspace] {
        try workspaces(includeArchived: false)
    }

    /// Creates a workspace with the default labels.
    @discardableResult
    public func create(
        name: String,
        details: String = "",
        colorHex: String = ColorPalette.indigo,
        symbolName: String = "briefcase"
    ) throws -> Workspace {
        try create(name: name, details: details, colorHex: colorHex, symbolName: symbolName, addDefaultLabels: true)
    }
}

extension WorkspaceService: WorkspaceServicing {}

// MARK: - Projects

public protocol ProjectServicing: AnyObject {
    func project(id: UUID) throws -> Project?
    func activeProjects() throws -> [Project]
    @discardableResult
    func create(_ draft: ProjectDraft, in workspace: Workspace) throws -> Project
    func update(_ project: Project, with draft: ProjectDraft) throws
    func setArchived(_ project: Project, _ isArchived: Bool) throws
    func move(_ project: Project, to workspace: Workspace) throws
    func delete(_ project: Project) throws

    @discardableResult
    func addColumn(to project: Project, name: String, status: TaskStatus, colorHex: String) throws -> BoardColumn
    func updateColumn(_ column: BoardColumn, name: String, status: TaskStatus, colorHex: String) throws
    func deleteColumn(_ column: BoardColumn) throws
    func moveColumns(in project: Project, fromOffsets source: IndexSet, toOffset destination: Int) throws
    func moveColumn(_ column: BoardColumn, to index: Int) throws

    @discardableResult
    func addCustomField(to project: Project, name: String, type: CustomFieldType, options: [String], isRequired: Bool) throws -> CustomFieldDefinition
    func updateCustomField(_ field: CustomFieldDefinition, name: String, options: [String], isRequired: Bool) throws
    func deleteCustomField(_ field: CustomFieldDefinition) throws
    func moveCustomFields(in project: Project, fromOffsets source: IndexSet, toOffset destination: Int) throws
}

extension ProjectServicing {
    @discardableResult
    public func addColumn(to project: Project, name: String, status: TaskStatus) throws -> BoardColumn {
        try addColumn(to: project, name: name, status: status, colorHex: ColorPalette.gray)
    }

    /// Adds an optional custom field.
    @discardableResult
    public func addCustomField(to project: Project, name: String, type: CustomFieldType, options: [String] = []) throws -> CustomFieldDefinition {
        try addCustomField(to: project, name: name, type: type, options: options, isRequired: false)
    }
}

extension ProjectService: ProjectServicing {}

// MARK: - Tasks

public protocol TaskServicing: AnyObject {
    func task(id: UUID) throws -> TaskItem?

    @discardableResult
    func create(_ draft: TaskDraft, in project: Project, column: BoardColumn?) throws -> TaskItem
    func update(_ task: TaskItem, with draft: TaskDraft) throws
    @discardableResult
    func setStatus(_ task: TaskItem, to status: TaskStatus) throws -> TaskItem?
    @discardableResult
    func toggleCompletion(_ task: TaskItem) throws -> TaskItem?
    @discardableResult
    func move(_ task: TaskItem, to column: BoardColumn, at index: Int) throws -> TaskItem?
    @discardableResult
    func duplicate(_ task: TaskItem) throws -> TaskItem
    func delete(_ task: TaskItem) throws
    func delete(_ tasks: [TaskItem]) throws
    @discardableResult
    func deleteUndoably(_ tasks: [TaskItem]) throws -> DeletedTasks
    @discardableResult
    func restore(_ deleted: DeletedTasks) throws -> [TaskItem]
    func snoozeReminder(of task: TaskItem, by interval: TimeInterval) throws

    @discardableResult
    func setStatus(_ tasks: [TaskItem], to status: TaskStatus) throws -> Int
    func setPriority(_ tasks: [TaskItem], to priority: TaskPriority) throws
    func setDueDate(_ tasks: [TaskItem], to dueDate: Date?) throws

    @discardableResult
    func addSubtask(to task: TaskItem, title: String) throws -> Subtask
    func toggleSubtask(_ subtask: Subtask) throws
    func renameSubtask(_ subtask: Subtask, to title: String) throws
    func deleteSubtask(_ subtask: Subtask) throws
    func moveSubtasks(of task: TaskItem, fromOffsets source: IndexSet, toOffset destination: Int) throws

    @discardableResult
    func addAttachment(to task: TaskItem, fileName: String, contentType: String, data: Data) throws -> TaskAttachment
    func deleteAttachment(_ attachment: TaskAttachment) throws

    func addDependency(_ task: TaskItem, blockedBy blocker: TaskItem) throws
    func removeDependency(_ task: TaskItem, blockedBy blocker: TaskItem) throws
    func toggleLabel(_ label: TaskLabel, on task: TaskItem) throws
    func setCustomFieldValue(_ raw: String, for definition: CustomFieldDefinition, on task: TaskItem) throws

    @discardableResult
    func addComment(to task: TaskItem, text: String) throws -> TaskComment
    func editComment(_ comment: TaskComment, text: String) throws
    func markCommentsRead(of task: TaskItem) throws
    func deleteComment(_ comment: TaskComment) throws
    func addPerson(named name: String, to task: TaskItem) throws
    func removePerson(named name: String, from task: TaskItem) throws
    @discardableResult
    func addQuestion(to task: TaskItem, text: String) throws -> TaskQuestion
    func toggleQuestion(_ question: TaskQuestion) throws
    func editQuestion(_ question: TaskQuestion, text: String) throws
    func deleteQuestion(_ question: TaskQuestion) throws
}

extension TaskServicing {
    /// Creates a task at the end of the project's first "To Do" column.
    @discardableResult
    public func create(_ draft: TaskDraft, in project: Project) throws -> TaskItem {
        try create(draft, in: project, column: nil)
    }
}

extension TaskService: TaskServicing {}

// MARK: - Templates

public protocol TemplateServicing: AnyObject {
    @discardableResult
    func create(_ draft: TemplateDraft, in workspace: Workspace) throws -> TaskTemplate
    @discardableResult
    func create(from task: TaskItem, name: String) throws -> TaskTemplate
    func update(_ template: TaskTemplate, with draft: TemplateDraft) throws
    func delete(_ template: TaskTemplate) throws
    @discardableResult
    func instantiate(_ template: TaskTemplate, in project: Project, dueDate: Date?) throws -> TaskItem
}

extension TemplateServicing {
    /// Creates a task without a due date from the template.
    @discardableResult
    public func instantiate(_ template: TaskTemplate, in project: Project) throws -> TaskItem {
        try instantiate(template, in: project, dueDate: nil)
    }
}

extension TemplateService: TemplateServicing {}

// MARK: - Dashboard

public protocol DashboardServicing: AnyObject {
    func summary() throws -> DashboardSummary
    func focusTasks(limit: Int) throws -> [TaskItem]
    func upcomingTasks(limit: Int) throws -> [TaskItem]
    func nextChange(after date: Date) throws -> Date
}

extension DashboardServicing {
    public func focusTasks() throws -> [TaskItem] {
        try focusTasks(limit: DashboardService.defaultListLimit)
    }

    public func upcomingTasks() throws -> [TaskItem] {
        try upcomingTasks(limit: DashboardService.defaultListLimit)
    }
}

extension DashboardService: DashboardServicing {}
