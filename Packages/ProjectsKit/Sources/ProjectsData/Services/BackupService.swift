import Foundation
import SwiftData
import ProjectsCore

/// Exports all data to a ``BackupDocument`` and restores it again.
///
/// Attachments are included on request, because they can make the file large. A backup can be
/// encrypted with a password (``BackupArchive``).
public final class BackupService {
    public enum ImportMode: Sendable {
        /// Adds workspaces from the backup. Workspaces whose identifier already exists are skipped.
        case merge
        /// Deletes all existing data before importing.
        case replaceAll
    }

    public struct ImportSummary: Equatable, Sendable {
        public var importedWorkspaces = 0
        public var skippedWorkspaces = 0
        public var importedProjects = 0
        public var importedTasks = 0
    }

    private let environment: ServiceEnvironment

    public init(environment: ServiceEnvironment) {
        self.environment = environment
    }

    private var context: ModelContext { environment.context }

    // MARK: Export

    public func makeBackup(includingAttachments: Bool = false) throws -> BackupDocument {
        let workspaces = try environment.fetch(FetchDescriptor<Workspace>())
            .sorted { ($0.createdAt, $0.id.uuidString) < ($1.createdAt, $1.id.uuidString) }
        let savedFilters = try environment.fetch(FetchDescriptor<SavedFilter>(sortBy: [SortDescriptor(\.order)]))
        return BackupDocument(
            exportedAt: environment.now(),
            workspaces: workspaces.map { record(for: $0, includingAttachments: includingAttachments) },
            savedFilters: savedFilters.compactMap(record(for:))
        )
    }

    /// The backup file: JSON, or a ``BackupArchive`` when there is a password.
    public func exportJSON(includingAttachments: Bool = false, password: String? = nil) throws -> Data {
        do {
            let json = try makeBackup(includingAttachments: includingAttachments).encoded()
            guard let password else { return json }
            return try BackupArchive.seal(json, password: password)
        } catch let error as ProjectsError {
            throw error
        } catch {
            Log.backup.error("Encoding backup failed: \(String(describing: error), privacy: .public)")
            throw ProjectsError.persistenceFailed
        }
    }

    /// `nil` for a filter whose definition cannot be read.
    private func record(for saved: SavedFilter) -> BackupDocument.SavedFilterRecord? {
        saved.savedDefinition.map {
            BackupDocument.SavedFilterRecord(
                id: saved.id, name: saved.name, symbolName: saved.symbolName,
                colorHex: saved.colorHex, order: saved.order, definition: $0
            )
        }
    }

    private func record(for workspace: Workspace, includingAttachments: Bool) -> BackupDocument.WorkspaceRecord {
        BackupDocument.WorkspaceRecord(
            id: workspace.id,
            name: workspace.name,
            details: workspace.details,
            colorHex: workspace.colorHex,
            symbolName: workspace.symbolName,
            isArchived: workspace.isArchived,
            createdAt: workspace.createdAt,
            labels: workspace.sortedLabels.map {
                .init(id: $0.id, name: $0.name, colorHex: $0.colorHex, order: $0.order)
            },
            templates: workspace.sortedTemplates.map {
                .init(
                    id: $0.id, name: $0.name, category: $0.category, taskTitle: $0.taskTitle,
                    taskDetails: $0.taskDetails, priority: $0.priority, estimatedHours: $0.estimatedHours,
                    subtaskTitles: $0.subtaskTitles, usageCount: $0.usageCount
                )
            },
            projects: workspace.projectList.map { record(for: $0, includingAttachments: includingAttachments) }
        )
    }

    private func record(for project: Project, includingAttachments: Bool) -> BackupDocument.ProjectRecord {
        BackupDocument.ProjectRecord(
            id: project.id,
            name: project.name,
            details: project.details,
            colorHex: project.colorHex,
            symbolName: project.symbolName,
            status: project.status,
            isArchived: project.isArchived,
            startDate: project.startDate,
            dueDate: project.dueDate,
            createdAt: project.createdAt,
            columns: project.sortedColumns.map {
                .init(id: $0.id, name: $0.name, colorHex: $0.colorHex, order: $0.order, status: $0.status)
            },
            customFields: project.sortedCustomFields.map {
                .init(id: $0.id, name: $0.name, type: $0.type, options: $0.options, isRequired: $0.isRequired, order: $0.order)
            },
            tasks: project.taskList.sorted { ($0.createdAt, $0.id.uuidString) < ($1.createdAt, $1.id.uuidString) }.map { task in
                var record = task.backupRecord
                if includingAttachments {
                    record.attachments = task.sortedAttachments.compactMap(self.record(for:))
                }
                return record
            }
        )
    }

    /// `nil` while the content has not been downloaded from iCloud yet.
    private func record(for attachment: TaskAttachment) -> BackupDocument.AttachmentRecord? {
        attachment.data.map {
            BackupDocument.AttachmentRecord(
                id: attachment.id, fileName: attachment.fileName, contentType: attachment.contentType,
                createdAt: attachment.createdAt, data: $0
            )
        }
    }

    // MARK: Import

    /// Restores a backup file. An encrypted one needs its password.
    /// - Throws: Before any data changes when the file or the password is wrong.
    @discardableResult
    public func importJSON(_ data: Data, mode: ImportMode, password: String? = nil) throws -> ImportSummary {
        let json = BackupArchive.isEncrypted(data) ? try BackupArchive.open(data, password: password ?? "") : data
        return try restore(BackupDocument.decode(from: json), mode: mode)
    }

    @discardableResult
    public func restore(_ document: BackupDocument, mode: ImportMode) throws -> ImportSummary {
        var deletedTaskIDs: [UUID] = []
        if mode == .replaceAll {
            let existing = try environment.fetch(FetchDescriptor<Workspace>())
            deletedTaskIDs = existing.flatMap(\.projectList).flatMap(\.taskList).map(\.id)
            for workspace in existing {
                context.delete(workspace)
            }
            for saved in try environment.fetch(FetchDescriptor<SavedFilter>()) {
                context.delete(saved)
            }
        }
        try insertSavedFilters(document.savedFilters ?? [])

        let existingIDs = Set(try environment.fetch(FetchDescriptor<Workspace>()).map(\.id))
        var summary = ImportSummary()
        var importedTasks: [TaskItem] = []

        for record in document.workspaces {
            if mode == .merge, existingIDs.contains(record.id) {
                summary.skippedWorkspaces += 1
                continue
            }
            let tasks = insert(record, summary: &summary)
            importedTasks.append(contentsOf: tasks)
            summary.importedWorkspaces += 1
        }

        do {
            try environment.save(changed: importedTasks, deleted: deletedTaskIDs)
        } catch {
            Log.backup.error("Saving the restored backup failed")
            throw error
        }
        Log.backup.notice("Backup restored: \(summary.importedWorkspaces) workspaces, \(summary.importedTasks) tasks")
        return summary
    }

    /// Inserts saved filters whose identifier does not exist yet. Does not save.
    private func insertSavedFilters(_ records: [BackupDocument.SavedFilterRecord]) throws {
        let existing = Set(try environment.fetch(FetchDescriptor<SavedFilter>()).map(\.id))
        for record in records where !existing.contains(record.id) {
            guard let definition = try? record.definition.encoded() else { continue }
            let saved = SavedFilter(name: record.name, symbolName: record.symbolName, colorHex: record.colorHex, definition: definition, order: record.order)
            saved.id = record.id
            context.insert(saved)
        }
    }

    private func insert(_ record: BackupDocument.WorkspaceRecord, summary: inout ImportSummary) -> [TaskItem] {
        let workspace = Workspace(name: record.name, details: record.details, colorHex: record.colorHex, symbolName: record.symbolName)
        workspace.id = record.id
        workspace.isArchived = record.isArchived
        workspace.createdAt = record.createdAt
        context.insert(workspace)

        var labels: [UUID: TaskLabel] = [:]
        for labelRecord in record.labels {
            let label = TaskLabel(name: labelRecord.name, colorHex: labelRecord.colorHex, order: labelRecord.order)
            label.id = labelRecord.id
            context.insert(label)
            label.workspace = workspace
            labels[label.id] = label
        }

        for templateRecord in record.templates {
            let template = TaskTemplate(name: templateRecord.name, category: templateRecord.category, taskTitle: templateRecord.taskTitle)
            template.id = templateRecord.id
            template.taskDetails = templateRecord.taskDetails
            template.priority = templateRecord.priority
            template.estimatedHours = templateRecord.estimatedHours
            template.subtaskTitles = templateRecord.subtaskTitles
            template.usageCount = templateRecord.usageCount
            context.insert(template)
            template.workspace = workspace
        }

        var tasks: [TaskItem] = []
        for projectRecord in record.projects {
            tasks += insert(projectRecord, into: workspace, labels: labels)
            summary.importedProjects += 1
        }
        summary.importedTasks += tasks.count
        return tasks
    }

    private func insert(_ record: BackupDocument.ProjectRecord, into workspace: Workspace, labels: [UUID: TaskLabel]) -> [TaskItem] {
        let project = Project(name: record.name, details: record.details, colorHex: record.colorHex, symbolName: record.symbolName)
        project.id = record.id
        project.status = record.status
        project.isArchived = record.isArchived
        project.startDate = record.startDate
        project.dueDate = record.dueDate
        project.createdAt = record.createdAt
        context.insert(project)
        project.workspace = workspace

        // Tasks find their recorded column through `project.columns`, so columns come first.
        for (index, columnRecord) in record.columns.sorted(by: { $0.order < $1.order }).enumerated() {
            let column = BoardColumn(name: columnRecord.name, status: columnRecord.status, colorHex: columnRecord.colorHex, order: index)
            column.id = columnRecord.id
            context.insert(column)
            column.project = project
        }
        if record.columns.isEmpty {
            // A board without columns is unusable; recreate a single column.
            let column = BoardColumn(name: TaskStatus.todo.title, status: .todo)
            context.insert(column)
            column.project = project
        }

        var fields: [UUID: CustomFieldDefinition] = [:]
        for fieldRecord in record.customFields {
            let field = CustomFieldDefinition(
                name: fieldRecord.name, type: fieldRecord.type, options: fieldRecord.options,
                isRequired: fieldRecord.isRequired, order: fieldRecord.order
            )
            field.id = fieldRecord.id
            context.insert(field)
            field.project = project
            fields[field.id] = field
        }

        var tasks: [UUID: TaskItem] = [:]
        for taskRecord in record.tasks {
            let task = TaskItem.insert(from: taskRecord, into: project, labels: labels, fields: fields, in: context)
            for attachmentRecord in taskRecord.attachments ?? [] {
                insert(attachmentRecord, into: task)
            }
            tasks[task.id] = task
        }

        // Dependencies are wired in a second pass because they reference other tasks.
        for taskRecord in record.tasks {
            guard let task = tasks[taskRecord.id] else { continue }
            task.blockedBy = taskRecord.blockedByIDs.compactMap { id in id == task.id ? nil : tasks[id] }
        }
        return Array(tasks.values)
    }

    private func insert(_ record: BackupDocument.AttachmentRecord, into task: TaskItem) {
        // A backup is an external file: its names must not point outside the folder a file is written to.
        let attachment = TaskAttachment(
            fileName: AttachmentPolicy.safeFileName(record.fileName), contentType: record.contentType, data: record.data
        )
        attachment.id = record.id
        attachment.createdAt = record.createdAt
        context.insert(attachment)
        attachment.task = task
    }
}
