import Foundation
import SwiftData
import ProjectsCore

/// What an import created.
public struct TaskImportSummary: Equatable, Sendable {
    public var importedTasks = 0
    public var createdLabels = 0
    /// Tasks whose title or notes were too long and were shortened.
    public var shortenedTasks = 0

    public init(importedTasks: Int = 0, createdLabels: Int = 0, shortenedTasks: Int = 0) {
        self.importedTasks = importedTasks
        self.createdLabels = createdLabels
        self.shortenedTasks = shortenedTasks
    }
}

/// Creates tasks read from other apps (``ImportedTask``: CSV, Todoist, Apple Reminders) in one
/// project. New tasks are built like any other (`insertTask`), completed ones are placed with
/// the placement API (ADR 0007), and everything is saved once, so thousands of tasks import as
/// one transaction.
extension TaskService {
    static let maxImportedLabelLength = 40

    /// - Parameter createMissingLabels: Creates labels that the project's workspace does not have
    ///   yet; otherwise unknown label names are ignored.
    @discardableResult
    public func importTasks(_ imported: [ImportedTask], into project: Project, createMissingLabels: Bool = true) throws -> TaskImportSummary {
        var summary = TaskImportSummary()
        var labels = Dictionary((project.workspace?.sortedLabels ?? []).map { (Self.labelKey($0.name), $0) }) { first, _ in first }
        let now = environment.now()
        var created: [TaskItem] = []

        for item in imported {
            var shortened = false
            let title = Self.shortened(item.title, to: Self.maxTitleLength, didShorten: &shortened)
            guard !title.isEmpty else { continue }
            let details = Self.shortened(item.details, to: Validation.maxDetailsLength, didShorten: &shortened)

            var labelIDs = Set<UUID>()
            for name in item.labelNames {
                let name = Self.shortened(name, to: Self.maxImportedLabelLength, didShorten: &shortened)
                guard !name.isEmpty else { continue }
                if let label = labels[Self.labelKey(name)] {
                    labelIDs.insert(label.id)
                } else if createMissingLabels, let workspace = project.workspace {
                    let label = TaskLabel(name: name, colorHex: ColorPalette.gray, order: labels.count)
                    context.insert(label)
                    label.workspace = workspace
                    labels[Self.labelKey(name)] = label
                    labelIDs.insert(label.id)
                    summary.createdLabels += 1
                }
            }

            let draft = try validated(TaskDraft(
                title: title,
                details: details,
                priority: item.priority,
                dueDate: item.dueDate,
                labelIDs: labelIDs,
                personNames: item.personNames.map { Self.shortened($0, to: Self.maxPersonNameLength, didShorten: &shortened) }
            ))
            let task = insertTask(from: draft, in: project, column: nil)
            for (index, subtaskTitle) in item.subtaskTitles.enumerated() {
                let subtask = Subtask(title: Self.shortened(subtaskTitle, to: Self.maxTitleLength, didShorten: &shortened), order: index * SparseOrder.spacing)
                subtask.createdAt = now
                context.insert(subtask)
                subtask.task = task
            }
            for text in item.comments {
                let comment = TaskComment(text: Self.shortened(text, to: Validation.maxDetailsLength, didShorten: &shortened))
                comment.createdAt = now
                comment.updatedAt = now
                comment.authorDeviceID = environment.installation.id
                context.insert(comment)
                comment.task = task
            }
            if item.isCompleted {
                task.changeStatus(to: .done, now: now)
            }
            if shortened { summary.shortenedTasks += 1 }
            created.append(task)
        }

        try environment.save(changed: created)
        summary.importedTasks = created.count
        Log.services.info("Imported \(created.count) tasks")
        return summary
    }

    private static func labelKey(_ name: String) -> String {
        name.folding(options: [.caseInsensitive], locale: nil)
    }

    /// Trimmed and cut to `maxLength` characters, so a long cell does not stop the whole import.
    private static func shortened(_ text: String, to maxLength: Int, didShorten: inout Bool) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > maxLength else { return trimmed }
        didShorten = true
        return String(trimmed.prefix(maxLength)).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
