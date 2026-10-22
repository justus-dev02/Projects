import Foundation
import SwiftData
import ProjectsCore

/// A quick-add text read against the user's projects and labels: what would be created.
public struct QuickAddPlan {
    public let parsed: QuickAddResult
    /// The project named with `@…`, otherwise the default project. `nil` when there is none.
    public let project: Project?
    /// The labels named with `#…` that exist in the project's workspace.
    public let labelIDs: Set<UUID>

    /// The task as the editor would describe it.
    public var draft: TaskDraft {
        TaskDraft(
            title: parsed.title,
            priority: parsed.priority ?? .medium,
            dueDate: parsed.dueDate,
            labelIDs: labelIDs
        )
    }

    /// `true` when a task can be created: it has a title and a project.
    public var canAdd: Bool {
        project != nil && !parsed.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

/// Creating a task from one line of text ("Zahnarzt morgen 9 Uhr !hoch #privat"), see
/// ``QuickAddParser``. Used by the Quick Add field and by Siri's "Add Task".
extension TaskService {
    /// Reads the text. A `@project` must be one of the active projects; labels are looked up in
    /// that project's workspace, so `#Bug` means the label of the project the task goes to.
    public func quickAddPlan(for text: String, defaultProject: Project?) throws -> QuickAddPlan {
        let projects = try environment.fetch(FetchDescriptor<Project>(predicate: ProjectQueries.active, sortBy: [SortDescriptor(\.name)]))
        let projectNames = projects.map(\.name)
        let now = environment.now()
        let calendar = environment.calendar

        // First find the project, then read the labels of its workspace.
        let first = QuickAddParser(now: now, calendar: calendar, projectNames: projectNames).parse(text)
        let project = first.projectName.flatMap { name in projects.first { $0.name == name } } ?? defaultProject
        let labels = project?.workspace?.sortedLabels ?? []
        let parsed = QuickAddParser(now: now, calendar: calendar, projectNames: projectNames, labelNames: labels.map(\.name)).parse(text)
        let labelIDs = Set(labels.filter { parsed.labelNames.contains($0.name) }.map(\.id))
        return QuickAddPlan(parsed: parsed, project: project, labelIDs: labelIDs)
    }

    /// Creates the planned task at the end of its project's first "To Do" column.
    /// - Throws: ``ProjectsError/notFound(_:)`` without a project, or a validation error for an
    ///   empty title.
    @discardableResult
    public func quickAdd(_ plan: QuickAddPlan) throws -> TaskItem {
        guard let project = plan.project else { throw ProjectsError.notFound(.project) }
        return try create(plan.draft, in: project)
    }
}
