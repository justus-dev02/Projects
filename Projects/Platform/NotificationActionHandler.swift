import Foundation
import ProjectsCore
import ProjectsData

/// Performs the buttons of a reminder notification and opens the task when the notification
/// itself is tapped.
final class NotificationActionHandler {
    /// How far "Remind Me in 1 Hour" moves the reminder.
    static let snoozeInterval: TimeInterval = 3600

    private let tasks: any TaskServicing
    private let errors: ErrorCenter
    private let router: AppRouter

    init(tasks: any TaskServicing, errors: ErrorCenter, router: AppRouter) {
        self.tasks = tasks
        self.errors = errors
        self.router = router
    }

    func handle(_ actionIdentifier: String, taskID: UUID) {
        switch actionIdentifier {
        case ReminderScheduler.completeActionIdentifier:
            errors.perform {
                guard let task = try tasks.task(id: taskID), !task.isCompleted else { return }
                try tasks.setStatus(task, to: .done)
            }
        case ReminderScheduler.snoozeActionIdentifier:
            errors.perform {
                guard let task = try tasks.task(id: taskID) else { return }
                try tasks.snoozeReminder(of: task, by: Self.snoozeInterval)
            }
        default:
            router.handle(.task(taskID))
        }
    }
}
