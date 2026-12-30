import Foundation
import SwiftData
import ProjectsCore

/// Version 3 of the persisted schema.
///
/// Changes from ``SchemaV2`` (all additive, so the stage is lightweight and CloudKit compatible):
/// - `TaskPerson` and `TaskItem.people`: the people involved in a task as one record each, so two
///   devices that add different people at the same time both keep their change. Before, the names
///   were one array attribute (`TaskItem.involvedPeople`) that iCloud merged as a whole, and the
///   later write won. The array stays in the schema for existing data; `ConsistencyService` moves
///   its names into records and empties it.
/// - `TrashedTask` and `TaskAttachment.trashedTask`: deleted tasks wait in the trash and can be
///   restored. Attachments move to the trash entry instead of being copied.
/// - `SavedFilter`: named task filters ("smart lists").
///
/// Everything the user writes is marked `.allowsCloudEncryption`: CloudKit stores it in encrypted
/// fields, which are end-to-end encrypted for users with Advanced Data Protection. The option does
/// not change the version hash of the local store. It cannot be added to or removed from a field
/// once the CloudKit schema is deployed to production, so new text fields need it from the start
/// (checked by `CloudEncryptionTests`, see `docs/adr/0011-privacy-and-encryption.md`).
///
/// The rules for iCloud compatibility and delete rules are those of ``SchemaV2``.
/// Never edit a released schema version. Add `SchemaV4` and a migration stage instead
/// (see `docs/adr/0002-persistence-and-sync.md`).
public enum SchemaV3: VersionedSchema {
    public static var versionIdentifier: Schema.Version { Schema.Version(3, 0, 0) }

    public static var models: [any PersistentModel.Type] {
        [
            Workspace.self,
            Project.self,
            BoardColumn.self,
            TaskItem.self,
            Subtask.self,
            TaskComment.self,
            TaskQuestion.self,
            TaskAttachment.self,
            ActivityEntry.self,
            TaskLabel.self,
            CustomFieldDefinition.self,
            CustomFieldValue.self,
            TaskTemplate.self,
            TaskPerson.self,
            TrashedTask.self,
            SavedFilter.self,
        ]
    }
}

extension SchemaV3 {
    @Model
    public final class Workspace {
        public var id: UUID = UUID()
        @Attribute(.allowsCloudEncryption)
        public var name: String = ""
        @Attribute(.allowsCloudEncryption)
        public var details: String = ""
        public var colorHex: String = "#5B5BD6"
        public var symbolName: String = "briefcase"
        public var isArchived: Bool = false
        public var createdAt: Date = Date.now
        public var updatedAt: Date = Date.now

        @Relationship(deleteRule: .cascade, inverse: \Project.workspace)
        public var projects: [Project]? = []

        @Relationship(deleteRule: .cascade, inverse: \TaskLabel.workspace)
        public var labels: [TaskLabel]? = []

        @Relationship(deleteRule: .cascade, inverse: \TaskTemplate.workspace)
        public var templates: [TaskTemplate]? = []

        public init(name: String, details: String = "", colorHex: String = "#5B5BD6", symbolName: String = "briefcase") {
            self.name = name
            self.details = details
            self.colorHex = colorHex
            self.symbolName = symbolName
        }
    }

    @Model
    public final class Project {
        public var id: UUID = UUID()
        @Attribute(.allowsCloudEncryption)
        public var name: String = ""
        @Attribute(.allowsCloudEncryption)
        public var details: String = ""
        public var colorHex: String = "#5B5BD6"
        public var symbolName: String = "folder"
        public var statusRaw: String = ProjectStatus.active.rawValue
        public var isArchived: Bool = false
        public var startDate: Date?
        public var dueDate: Date?
        public var createdAt: Date = Date.now
        public var updatedAt: Date = Date.now

        public var workspace: Workspace?

        @Relationship(deleteRule: .cascade, inverse: \BoardColumn.project)
        public var columns: [BoardColumn]? = []

        @Relationship(deleteRule: .cascade, inverse: \TaskItem.project)
        public var tasks: [TaskItem]? = []

        @Relationship(deleteRule: .cascade, inverse: \CustomFieldDefinition.project)
        public var customFields: [CustomFieldDefinition]? = []

        public init(name: String, details: String = "", colorHex: String = "#5B5BD6", symbolName: String = "folder") {
            self.name = name
            self.details = details
            self.colorHex = colorHex
            self.symbolName = symbolName
        }
    }

    /// A column of the Kanban board. Every column maps to a ``TaskStatus``: moving a task into a
    /// column sets the task's status, and changing a task's status moves it into a matching column.
    @Model
    public final class BoardColumn {
        public var id: UUID = UUID()
        @Attribute(.allowsCloudEncryption)
        public var name: String = ""
        public var colorHex: String = "#8E8E93"
        public var order: Int = 0
        public var statusRaw: String = TaskStatus.todo.rawValue
        public var createdAt: Date = Date.now

        public var project: Project?

        /// Deleting a column must not delete its tasks; `ProjectService.deleteColumn` moves them first.
        @Relationship(deleteRule: .nullify, inverse: \TaskItem.column)
        public var tasks: [TaskItem]? = []

        public init(name: String, status: TaskStatus, colorHex: String = "#8E8E93", order: Int = 0) {
            self.name = name
            self.statusRaw = status.rawValue
            self.colorHex = colorHex
            self.order = order
        }
    }

    @Model
    public final class TaskItem {
        public var id: UUID = UUID()
        @Attribute(.allowsCloudEncryption)
        public var title: String = ""
        @Attribute(.allowsCloudEncryption)
        public var details: String = ""
        /// Written only through `TaskItem+Placement.swift`, together with ``column``.
        public internal(set) var statusRaw: String = TaskStatus.todo.rawValue
        public var priorityRaw: Int = TaskPriority.medium.rawValue
        public var order: Int = 0
        public var startDate: Date?
        public var dueDate: Date?
        public var completedAt: Date?
        public var reminderDate: Date?
        public var estimatedHours: Double?
        public var recurrence: RecurrenceRule?
        /// Names of involved people as stored before version 3. Only `ConsistencyService` reads
        /// it, to move the names into ``people``; it is empty afterwards. Use `personNames`.
        @Attribute(.allowsCloudEncryption)
        var involvedPeople: [String] = []
        public var createdAt: Date = Date.now
        public var updatedAt: Date = Date.now

        public var project: Project?
        /// Written only through `TaskItem+Placement.swift`, together with ``statusRaw``.
        public internal(set) var column: BoardColumn?

        @Relationship(deleteRule: .cascade, inverse: \Subtask.task)
        public var subtasks: [Subtask]? = []

        @Relationship(deleteRule: .cascade, inverse: \TaskPerson.task)
        public var people: [TaskPerson]? = []

        @Relationship(deleteRule: .cascade, inverse: \TaskComment.task)
        public var comments: [TaskComment]? = []

        @Relationship(deleteRule: .cascade, inverse: \TaskQuestion.task)
        public var questions: [TaskQuestion]? = []

        @Relationship(deleteRule: .cascade, inverse: \TaskAttachment.task)
        public var attachments: [TaskAttachment]? = []

        @Relationship(deleteRule: .cascade, inverse: \ActivityEntry.task)
        public var activity: [ActivityEntry]? = []

        @Relationship(deleteRule: .cascade, inverse: \CustomFieldValue.task)
        public var customFieldValues: [CustomFieldValue]? = []

        /// Many-to-many. Deleting a task only removes it from the label, never the label itself.
        @Relationship(deleteRule: .nullify, inverse: \TaskLabel.tasks)
        public var labels: [TaskLabel]? = []

        /// Tasks that have to be finished before this one can start.
        @Relationship(deleteRule: .nullify, inverse: \TaskItem.blocking)
        public var blockedBy: [TaskItem]? = []

        /// Tasks that wait for this one. Inverse of ``blockedBy``.
        @Relationship(deleteRule: .nullify)
        public var blocking: [TaskItem]? = []

        public init(title: String, details: String = "", status: TaskStatus = .todo, priority: TaskPriority = .medium) {
            self.title = title
            self.details = details
            self.statusRaw = status.rawValue
            self.priorityRaw = priority.rawValue
        }
    }

    @Model
    public final class Subtask {
        public var id: UUID = UUID()
        @Attribute(.allowsCloudEncryption)
        public var title: String = ""
        public var isCompleted: Bool = false
        public var order: Int = 0
        public var completedAt: Date?
        public var createdAt: Date = Date.now

        public var task: TaskItem?

        public init(title: String, order: Int = 0) {
            self.title = title
            self.order = order
        }
    }

    @Model
    public final class TaskComment {
        public var id: UUID = UUID()
        @Attribute(.allowsCloudEncryption)
        public var text: String = ""
        public var createdAt: Date = Date.now
        public var updatedAt: Date = Date.now
        /// The installation that wrote the comment. Empty for comments from before version 2,
        /// which are always treated as read.
        public var authorDeviceID: String = ""
        /// Set once the comment was viewed on a device other than the author's.
        public var isRead: Bool = false

        public var task: TaskItem?

        public init(text: String) {
            self.text = text
        }
    }

    /// A question about a task that still needs an answer.
    @Model
    public final class TaskQuestion {
        public var id: UUID = UUID()
        @Attribute(.allowsCloudEncryption)
        public var text: String = ""
        public var isAnswered: Bool = false
        public var answeredAt: Date?
        public var order: Int = 0
        public var createdAt: Date = Date.now

        public var task: TaskItem?

        public init(text: String, order: Int = 0) {
            self.text = text
            self.order = order
        }
    }

    /// File content lives in external storage (and as a CKAsset when synced), not inline in SQLite.
    @Model
    public final class TaskAttachment {
        public var id: UUID = UUID()
        @Attribute(.allowsCloudEncryption)
        public var fileName: String = ""
        /// Uniform type identifier, e.g. `public.png`.
        public var contentType: String = "public.data"
        public var byteCount: Int = 0
        @Attribute(.externalStorage, .allowsCloudEncryption)
        public var data: Data?
        public var createdAt: Date = Date.now

        public var task: TaskItem?
        /// Set instead of ``task`` while the task lies in the trash.
        public var trashedTask: TrashedTask?

        public init(fileName: String, contentType: String, data: Data) {
            self.fileName = fileName
            self.contentType = contentType
            self.byteCount = data.count
            self.data = data
        }
    }

    @Model
    public final class ActivityEntry {
        public var id: UUID = UUID()
        public var kindRaw: String = ActivityKind.created.rawValue
        @Attribute(.allowsCloudEncryption)
        public var detail: String?
        public var createdAt: Date = Date.now

        public var task: TaskItem?

        public init(kind: ActivityKind, detail: String? = nil, createdAt: Date) {
            self.kindRaw = kind.rawValue
            self.detail = detail
            self.createdAt = createdAt
        }
    }

    @Model
    public final class TaskLabel {
        public var id: UUID = UUID()
        @Attribute(.allowsCloudEncryption)
        public var name: String = ""
        public var colorHex: String = "#5B5BD6"
        public var order: Int = 0

        public var workspace: Workspace?
        public var tasks: [TaskItem]? = []

        public init(name: String, colorHex: String, order: Int = 0) {
            self.name = name
            self.colorHex = colorHex
            self.order = order
        }
    }

    @Model
    public final class CustomFieldDefinition {
        public var id: UUID = UUID()
        @Attribute(.allowsCloudEncryption)
        public var name: String = ""
        public var typeRaw: String = CustomFieldType.text.rawValue
        @Attribute(.allowsCloudEncryption)
        public var options: [String] = []
        public var isRequired: Bool = false
        public var order: Int = 0

        public var project: Project?

        @Relationship(deleteRule: .cascade, inverse: \CustomFieldValue.definition)
        public var values: [CustomFieldValue]? = []

        public init(name: String, type: CustomFieldType, options: [String] = [], isRequired: Bool = false, order: Int = 0) {
            self.name = name
            self.typeRaw = type.rawValue
            self.options = options
            self.isRequired = isRequired
            self.order = order
        }
    }

    @Model
    public final class CustomFieldValue {
        public var id: UUID = UUID()
        /// Normalised by `CustomFieldCodec`.
        @Attribute(.allowsCloudEncryption)
        public var value: String = ""

        public var definition: CustomFieldDefinition?
        public var task: TaskItem?

        public init(value: String) {
            self.value = value
        }
    }

    @Model
    public final class TaskTemplate {
        public var id: UUID = UUID()
        @Attribute(.allowsCloudEncryption)
        public var name: String = ""
        public var categoryRaw: String = TemplateCategory.general.rawValue
        @Attribute(.allowsCloudEncryption)
        public var taskTitle: String = ""
        @Attribute(.allowsCloudEncryption)
        public var taskDetails: String = ""
        public var priorityRaw: Int = TaskPriority.medium.rawValue
        public var estimatedHours: Double?
        @Attribute(.allowsCloudEncryption)
        public var subtaskTitles: [String] = []
        public var usageCount: Int = 0
        public var createdAt: Date = Date.now

        public var workspace: Workspace?

        public init(name: String, category: TemplateCategory, taskTitle: String) {
            self.name = name
            self.categoryRaw = category.rawValue
            self.taskTitle = taskTitle
        }
    }

    /// A person involved in a task. Free text, unique per task ignoring case (`ConsistencyService`
    /// merges duplicates that two devices created at the same time).
    @Model
    public final class TaskPerson {
        public var id: UUID = UUID()
        @Attribute(.allowsCloudEncryption)
        public var name: String = ""
        public var createdAt: Date = Date.now

        public var task: TaskItem?

        public init(name: String, createdAt: Date) {
            self.name = name
            self.createdAt = createdAt
        }
    }

    /// A deleted task in the trash. The task itself is deleted; this entry holds what is needed
    /// to restore it (`payload`, a JSON `TrashPayload`) and keeps its attachments.
    @Model
    public final class TrashedTask {
        public var id: UUID = UUID()
        /// The identifier of the deleted task; a restored task gets it back.
        public var taskID: UUID = UUID()
        @Attribute(.allowsCloudEncryption)
        public var title: String = ""
        public var projectID: UUID = UUID()
        /// Shown in the trash, also after the project was deleted.
        @Attribute(.allowsCloudEncryption)
        public var projectName: String = ""
        public var deletedAt: Date = Date.now
        @Attribute(.externalStorage, .allowsCloudEncryption)
        public var payload: Data?

        @Relationship(deleteRule: .cascade, inverse: \TaskAttachment.trashedTask)
        public var attachments: [TaskAttachment]? = []

        public init(taskID: UUID, title: String, projectID: UUID, projectName: String, deletedAt: Date, payload: Data) {
            self.taskID = taskID
            self.title = title
            self.projectID = projectID
            self.projectName = projectName
            self.deletedAt = deletedAt
            self.payload = payload
        }
    }

    /// A named task filter ("smart list") shown in the sidebar.
    @Model
    public final class SavedFilter {
        public var id: UUID = UUID()
        @Attribute(.allowsCloudEncryption)
        public var name: String = ""
        public var symbolName: String = "line.3.horizontal.decrease.circle"
        public var colorHex: String = "#5B5BD6"
        /// A JSON `SavedFilterDefinition` (filter and sort order).
        @Attribute(.allowsCloudEncryption)
        public var definition: Data?
        public var order: Int = 0
        public var createdAt: Date = Date.now
        public var updatedAt: Date = Date.now

        public init(name: String, symbolName: String, colorHex: String, definition: Data, order: Int) {
            self.name = name
            self.symbolName = symbolName
            self.colorHex = colorHex
            self.definition = definition
            self.order = order
        }
    }
}
