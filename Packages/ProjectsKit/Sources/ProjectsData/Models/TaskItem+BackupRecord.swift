import Foundation
import SwiftData
import ProjectsCore

extension TaskItem {
    /// The task as a value type, used by the JSON backup and by "Undo delete".
    var backupRecord: BackupDocument.TaskRecord {
        BackupDocument.TaskRecord(
            id: id,
            title: title,
            details: details,
            status: status,
            priority: priority,
            columnID: column?.id,
            order: order,
            startDate: startDate,
            dueDate: dueDate,
            completedAt: completedAt,
            reminderDate: reminderDate,
            estimatedHours: estimatedHours,
            recurrence: recurrence,
            createdAt: createdAt,
            updatedAt: updatedAt,
            labelIDs: sortedLabels.map(\.id),
            blockedByIDs: blockers.map(\.id),
            subtasks: sortedSubtasks.map { .init(id: $0.id, title: $0.title, isCompleted: $0.isCompleted, order: $0.order) },
            comments: sortedComments.map {
                .init(
                    id: $0.id, text: $0.text, createdAt: $0.createdAt, updatedAt: $0.updatedAt,
                    authorDeviceID: $0.authorDeviceID, isRead: $0.isRead
                )
            },
            customFieldValues: (customFieldValues ?? []).compactMap { value in
                value.definition.map { .init(fieldID: $0.id, value: value.value) }
            },
            involvedPeople: personNames,
            questions: sortedQuestions.map {
                .init(id: $0.id, text: $0.text, isAnswered: $0.isAnswered, answeredAt: $0.answeredAt, order: $0.order, createdAt: $0.createdAt)
            }
        )
    }
}

extension TaskItem {
    /// Inserts a task from a record with its identifier, dates, status, subtasks, people, comments,
    /// questions, labels and custom field values. The backup import and "Undo delete" both restore
    /// tasks through this method.
    ///
    /// The task goes back into its recorded column (see ``restorePlacement(in:order:)``). Labels and
    /// fields missing from the lookups are skipped. Dependencies are not restored because they
    /// reference other tasks; callers wire them once all tasks exist. Does not save.
    static func insert(
        from record: BackupDocument.TaskRecord,
        into project: Project,
        labels: [UUID: TaskLabel],
        fields: [UUID: CustomFieldDefinition],
        in context: ModelContext
    ) -> TaskItem {
        let task = TaskItem(title: record.title, details: record.details, status: record.status, priority: record.priority)
        task.id = record.id
        task.startDate = record.startDate
        task.dueDate = record.dueDate
        task.completedAt = record.completedAt
        task.reminderDate = record.reminderDate
        task.estimatedHours = record.estimatedHours
        task.recurrence = record.recurrence
        task.createdAt = record.createdAt
        task.updatedAt = record.updatedAt
        context.insert(task)
        task.project = project
        task.restorePlacement(in: project.sortedColumns.first { $0.id == record.columnID }, order: record.order)
        task.labels = record.labelIDs.compactMap { labels[$0] }

        for subtaskRecord in record.subtasks {
            let subtask = Subtask(title: subtaskRecord.title, order: subtaskRecord.order)
            subtask.id = subtaskRecord.id
            subtask.isCompleted = subtaskRecord.isCompleted
            context.insert(subtask)
            subtask.task = task
        }
        task.restoreChildren(from: record, in: context)
        for valueRecord in record.customFieldValues {
            guard let field = fields[valueRecord.fieldID] else { continue }
            let value = CustomFieldValue(value: valueRecord.value)
            context.insert(value)
            value.definition = field
            value.task = task
        }
        return task
    }

    /// People, comments and questions of a record. The task must already be inserted.
    private func restoreChildren(from record: BackupDocument.TaskRecord, in context: ModelContext) {
        let names = (record.involvedPeople ?? [])
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        for name in names {
            insertPerson(named: name, createdAt: record.createdAt, in: context)
        }
        for commentRecord in record.comments {
            let comment = TaskComment(text: commentRecord.text)
            comment.id = commentRecord.id
            comment.createdAt = commentRecord.createdAt
            comment.updatedAt = commentRecord.updatedAt
            comment.authorDeviceID = commentRecord.authorDeviceID ?? ""
            comment.isRead = commentRecord.isRead ?? false
            context.insert(comment)
            comment.task = self
        }
        for questionRecord in record.questions ?? [] {
            let question = TaskQuestion(text: questionRecord.text, order: questionRecord.order)
            question.id = questionRecord.id
            question.isAnswered = questionRecord.isAnswered
            question.answeredAt = questionRecord.answeredAt
            question.createdAt = questionRecord.createdAt
            context.insert(question)
            question.task = self
        }
    }
}
