import Foundation
import ProjectsData

/// Builds the models of feature screens. Each model receives only the service roles it uses, so
/// a screen cannot reach beyond its job and its tests need only those roles.
extension AppDependencies {
    func makeTaskListModel() -> TaskListModel {
        TaskListModel(tasks: tasks, savedFilters: savedFilters, deletion: deletion, errors: errors)
    }

    func makeQuickAddModel(projectID: UUID?) -> QuickAddModel {
        QuickAddModel(tasks: tasks, projects: projects, errors: errors, toasts: toasts, preferredProjectID: projectID)
    }

    func makeImportModel() -> ImportModel {
        ImportModel(backgroundWork: backgroundWork, projects: projects, reminders: EventKitRemindersClient(), errors: errors, toasts: toasts)
    }

    func makeTrashModel() -> TrashModel {
        TrashModel(trash: trash, projects: projects, errors: errors, toasts: toasts)
    }

    func makeTaskDetailModel(for task: TaskItem) -> TaskDetailModel {
        TaskDetailModel(
            task: task,
            workflow: tasks,
            bulk: tasks,
            content: tasks,
            collaboration: tasks,
            backgroundWork: backgroundWork,
            errors: errors,
            installation: environment.installation
        )
    }
}
