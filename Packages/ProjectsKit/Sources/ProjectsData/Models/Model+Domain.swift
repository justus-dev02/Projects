import Foundation
import ProjectsCore

// Typed accessors on top of the raw persisted values. SwiftData predicates and sort descriptors
// work on the `…Raw` properties; everything else uses these typed properties.

extension Workspace {
    public var projectList: [Project] {
        (projects ?? []).sorted { ($0.createdAt, $0.id.uuidString) < ($1.createdAt, $1.id.uuidString) }
    }

    /// Projects that are not archived themselves. Inside an archived workspace these are still
    /// listed; whether their tasks appear elsewhere is ``Project/isInArchive``.
    public var activeProjects: [Project] {
        projectList.filter { !$0.isArchived }
    }

    public var sortedLabels: [TaskLabel] {
        (labels ?? []).sorted { ($0.order, $0.name) < ($1.order, $1.name) }
    }

    public var sortedTemplates: [TaskTemplate] {
        (templates ?? []).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    public var deepLink: DeepLink { .workspace(id) }
}

extension Project {
    public var status: ProjectStatus {
        get { ProjectStatus(rawValue: statusRaw) ?? .active }
        // swiftlint:disable:next task_placement - the status of the project/column itself, not of a task
        set { statusRaw = newValue.rawValue }
    }

    public var sortedColumns: [BoardColumn] {
        (columns ?? []).sorted { $0.order < $1.order }
    }

    public var taskList: [TaskItem] {
        tasks ?? []
    }

    public var sortedCustomFields: [CustomFieldDefinition] {
        (customFields ?? []).sorted { $0.order < $1.order }
    }

    /// `true` when the project or its workspace is archived. Archived projects keep their tasks,
    /// but the tasks no longer appear outside the project: not in task lists, "Today", reminders,
    /// the widget, Spotlight or Siri (see `docs/adr/0008-archive-and-project-status.md`).
    /// ``TaskQueries/activeProjects()`` is the same rule as a store predicate.
    public var isInArchive: Bool {
        isArchived || workspace?.isArchived ?? false
    }

    /// The first column (in board order) that represents `status`.
    public func firstColumn(for status: TaskStatus) -> BoardColumn? {
        sortedColumns.first { $0.status == status }
    }

    public func statistics(now: Date, calendar: Calendar) -> TaskStatistics {
        TaskStatistics(tasks: taskList.map(\.snapshot), now: now, calendar: calendar)
    }

    public var deepLink: DeepLink { .project(id) }
}

extension BoardColumn {
    public var status: TaskStatus {
        get { TaskStatus(rawValue: statusRaw) ?? .todo }
        // swiftlint:disable:next task_placement - the status of the project/column itself, not of a task
        set { statusRaw = newValue.rawValue }
    }

    public var sortedTasks: [TaskItem] {
        (tasks ?? []).sorted { ($0.order, $0.createdAt) < ($1.order, $1.createdAt) }
    }
}

extension TaskItem: TaskFilterable {
    /// Read-only: status changes go through the placement methods, which keep the column in line.
    public var status: TaskStatus {
        TaskStatus(rawValue: statusRaw) ?? .todo
    }

    public var priority: TaskPriority {
        get { TaskPriority(rawValue: priorityRaw) ?? .medium }
        set { priorityRaw = newValue.rawValue }
    }

    public var isCompleted: Bool { status.isCompleted }

    /// The task's status as the user named it: the name of its column ("Backlog", "Waiting",
    /// "QA" …). Falls back to the category's title when the task's column does not stand for its
    /// status, e.g. "Review" after the review column was deleted (ADR 0010).
    public var statusName: String {
        guard let column, column.status == status else { return status.title }
        return column.name
    }

    /// `true` when the task's project is archived or lies in an archived workspace. A task without
    /// a project counts as archived, because it belongs to no visible list.
    public var isInArchive: Bool {
        project?.isInArchive ?? true
    }

    public var labelIDs: Set<UUID> {
        Set((labels ?? []).map(\.id))
    }

    /// What the search looks at besides title and notes. ``TaskQueries`` searches the same texts
    /// in the store.
    public var relatedSearchTexts: [String] {
        (subtasks ?? []).map(\.title) + (comments ?? []).map(\.text)
            + (labels ?? []).map(\.name) + (people ?? []).map(\.name)
    }

    public var sortedLabels: [TaskLabel] {
        (labels ?? []).sorted { ($0.order, $0.name) < ($1.order, $1.name) }
    }

    public var sortedSubtasks: [Subtask] {
        (subtasks ?? []).sorted { ($0.order, $0.createdAt) < ($1.order, $1.createdAt) }
    }

    public var sortedComments: [TaskComment] {
        (comments ?? []).sorted { $0.createdAt < $1.createdAt }
    }

    public var sortedAttachments: [TaskAttachment] {
        (attachments ?? []).sorted { $0.createdAt < $1.createdAt }
    }

    public var sortedActivity: [ActivityEntry] {
        (activity ?? []).sorted { $0.createdAt > $1.createdAt }
    }

    public var blockers: [TaskItem] {
        (blockedBy ?? []).sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    public var completedSubtaskCount: Int {
        (subtasks ?? []).count(where: \.isCompleted)
    }

    public var subtaskCount: Int {
        subtasks?.count ?? 0
    }

    /// `true` while at least one blocking task is not done.
    public var isBlocked: Bool {
        (blockedBy ?? []).contains { !$0.isCompleted }
    }

    /// The blocking tasks that are not done yet, sorted by title.
    public var openBlockers: [TaskItem] {
        blockers.filter { !$0.isCompleted }
    }

    /// Tasks that wait for this one, sorted by title.
    public var dependents: [TaskItem] {
        (blocking ?? []).sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    /// A blocked task may stay in or go back to "To Do"; every other status needs its blockers done.
    public func canChangeStatus(to status: TaskStatus) -> Bool {
        status == .todo || status == self.status || !isBlocked
    }

    public var sortedQuestions: [TaskQuestion] {
        (questions ?? []).sorted { ($0.order, $0.createdAt) < ($1.order, $1.createdAt) }
    }

    public var openQuestionCount: Int {
        (questions ?? []).count { !$0.isAnswered }
    }

    public var hasComments: Bool {
        !(comments ?? []).isEmpty
    }

    /// `true` when a comment written on another device has not been viewed yet.
    /// - Parameter installation: The installation the app is running in.
    public func hasUnreadComments(in installation: Installation) -> Bool {
        (comments ?? []).contains { $0.isUnread(in: installation) }
    }

    public func isOverdue(now: Date) -> Bool {
        snapshot.isOverdue(now: now)
    }

    public func customFieldValue(for definition: CustomFieldDefinition) -> CustomFieldValue? {
        (customFieldValues ?? []).first { $0.definition?.id == definition.id }
    }

    public var snapshot: TaskSnapshot {
        TaskSnapshot(status: status, priority: priority, dueDate: dueDate, completedAt: completedAt)
    }

    public var deepLink: DeepLink { .task(id) }
}

extension TaskComment {
    /// A comment is unread when another installation wrote it after this one was installed and it
    /// has not been viewed yet. Comments from before version 2 (no author) are never unread.
    public func isUnread(in installation: Installation) -> Bool {
        !isRead && !authorDeviceID.isEmpty && authorDeviceID != installation.id
            && createdAt > installation.installedAt
    }
}

extension ActivityEntry {
    public var kind: ActivityKind {
        ActivityKind(rawValue: kindRaw) ?? .created
    }

    public var message: String {
        kind.message(detail: detail)
    }
}

extension CustomFieldDefinition {
    public var type: CustomFieldType {
        get { CustomFieldType(rawValue: typeRaw) ?? .text }
        set { typeRaw = newValue.rawValue }
    }
}

extension SavedFilter {
    /// The stored criteria and sort order; `nil` when the data cannot be read (written by a newer
    /// version), in which case the filter is shown but cannot be applied.
    public var savedDefinition: SavedFilterDefinition? {
        definition.flatMap(SavedFilterDefinition.decode)
    }
}

extension TaskTemplate {
    public var category: TemplateCategory {
        get { TemplateCategory(rawValue: categoryRaw) ?? .general }
        set { categoryRaw = newValue.rawValue }
    }

    public var priority: TaskPriority {
        get { TaskPriority(rawValue: priorityRaw) ?? .medium }
        set { priorityRaw = newValue.rawValue }
    }
}
