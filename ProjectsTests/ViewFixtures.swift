import Foundation
import SwiftData
import Testing
import ProjectsCore
import ProjectsData
@testable import Projects

/// A store that exercises every branch the screens have: the seeded sample data plus a task with
/// everything attached, a blocked task, an overdue recurring task, a trashed task, an archived
/// project, a saved filter, custom fields and a template.
@MainActor
struct RichFixture {
    let dependencies: AppDependencies
    let workspace: Workspace
    let project: Project
    let secondProject: Project
    /// Subtasks, comments, attachment, people, question, label, custom fields, recurrence.
    let richTask: TaskItem
    /// Blocked by `richTask`.
    let blockedTask: TaskItem
    let overdueTask: TaskItem
    let doneTask: TaskItem
    let archivedProject: Project
    let customField: CustomFieldDefinition
    let template: TaskTemplate
    let savedFilter: SavedFilter

    init() throws {
        let dependencies = AppDependencies.makeInMemory(seed: true)
        self.dependencies = dependencies
        let context = dependencies.container.mainContext
        let workspaces = try context.fetch(FetchDescriptor<Workspace>(sortBy: [SortDescriptor(\Workspace.createdAt)]))
        let workspace = try #require(workspaces.first)
        self.workspace = workspace
        let projects = try dependencies.projects.activeProjects()
            .filter { $0.workspace?.id == workspace.id }
            .sorted { $0.createdAt < $1.createdAt }
        let project = try #require(projects.first)
        self.project = project
        secondProject = try dependencies.projects.create(ProjectDraft(name: "Second", status: .onHold), in: workspace)

        let now = dependencies.environment.now()
        let calendar = dependencies.environment.calendar
        let yesterday = calendar.date(byAdding: .day, value: -1, to: now) ?? now
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: now) ?? now
        let label = try #require(workspace.sortedLabels.first)

        let field = try dependencies.projects.addCustomField(to: project, name: "Estimate", type: .number)
        let choice = try dependencies.projects.addCustomField(to: project, name: "Stage", type: .choice, options: ["Alpha", "Beta"], isRequired: true)
        _ = try dependencies.projects.addCustomField(to: project, name: "Spec", type: .url)
        _ = try dependencies.projects.addCustomField(to: project, name: "Ship date", type: .date)
        _ = try dependencies.projects.addCustomField(to: project, name: "Reviewed", type: .checkbox)
        _ = try dependencies.projects.addCustomField(to: project, name: "Notes", type: .text)
        customField = field

        let rich = try dependencies.tasks.create(TaskDraft(
            title: "Rich task",
            details: "Everything attached",
            priority: .urgent,
            startDate: yesterday,
            dueDate: tomorrow,
            reminderDate: tomorrow,
            estimatedHours: 3.5,
            recurrence: RecurrenceRule(frequency: .weekly, interval: 2),
            labelIDs: [label.id],
            personNames: ["Ada", "Grace"]
        ), in: project)
        let first = try dependencies.tasks.addSubtask(to: rich, title: "Sub one")
        try dependencies.tasks.addSubtask(to: rich, title: "Sub two")
        try dependencies.tasks.toggleSubtask(first)
        try dependencies.tasks.addComment(to: rich, text: "First comment")
        try dependencies.tasks.addQuestion(to: rich, text: "Who signs off?")
        let answered = try dependencies.tasks.addQuestion(to: rich, text: "Is it done?")
        try dependencies.tasks.toggleQuestion(answered)
        try dependencies.tasks.addAttachment(to: rich, fileName: "note.txt", contentType: "text/plain", data: Data("hello".utf8))
        try dependencies.tasks.setCustomFieldValue("4.5", for: field, on: rich)
        try dependencies.tasks.setCustomFieldValue("Beta", for: choice, on: rich)
        richTask = rich

        let blocked = try dependencies.tasks.create(TaskDraft(title: "Blocked task", priority: .high), in: project)
        try dependencies.tasks.addDependency(blocked, blockedBy: rich)
        blockedTask = blocked

        overdueTask = try dependencies.tasks.create(TaskDraft(
            title: "Overdue task",
            dueDate: yesterday,
            recurrence: RecurrenceRule(frequency: .daily)
        ), in: project)

        let done = try dependencies.tasks.create(TaskDraft(title: "Finished task", priority: .low), in: project)
        try dependencies.tasks.setStatus(done, to: .done)
        doneTask = done

        let trashed = try dependencies.tasks.create(TaskDraft(title: "Trashed task"), in: secondProject)
        try dependencies.tasks.delete(trashed)

        archivedProject = try dependencies.projects.create(ProjectDraft(name: "Archived"), in: workspace)
        try dependencies.projects.setArchived(archivedProject, true)

        template = try dependencies.templates.create(
            TemplateDraft(name: "Bug report", category: .bug, taskTitle: "Fix bug", taskDetails: "Steps", priority: .high, subtaskTitles: ["Reproduce", "Fix"]),
            in: workspace
        )
        savedFilter = try dependencies.savedFilters.create(
            name: "Urgent",
            definition: SavedFilterDefinition(filter: TaskFilter(priorities: [.urgent]), sort: .priority)
        )
    }
}
