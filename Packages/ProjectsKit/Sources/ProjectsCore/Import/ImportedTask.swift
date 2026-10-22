import Foundation

/// A task read from another app or file, before it is created. The same shape for every source
/// (CSV, Todoist, Apple Reminders), so one service creates them all.
public struct ImportedTask: Equatable, Sendable {
    public var title: String
    public var details: String
    public var priority: TaskPriority
    public var dueDate: Date?
    public var isCompleted: Bool
    public var labelNames: [String]
    public var personNames: [String]
    public var subtaskTitles: [String]
    public var comments: [String]

    public init(
        title: String,
        details: String = "",
        priority: TaskPriority = .medium,
        dueDate: Date? = nil,
        isCompleted: Bool = false,
        labelNames: [String] = [],
        personNames: [String] = [],
        subtaskTitles: [String] = [],
        comments: [String] = []
    ) {
        self.title = title
        self.details = details
        self.priority = priority
        self.dueDate = dueDate
        self.isCompleted = isCompleted
        self.labelNames = labelNames
        self.personNames = personNames
        self.subtaskTitles = subtaskTitles
        self.comments = comments
    }
}
