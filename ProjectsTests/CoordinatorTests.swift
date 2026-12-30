import Foundation
import SwiftData
import Testing
import ProjectsCore
import ProjectsData
@testable import Projects

/// The coordinators depend on ``TaskServicing`` only, so these tests run them against a fake
/// service: no store writes, no platform integrations.
@MainActor
struct CoordinatorTests {
    /// Model objects for the fake to return. They live in a context that is never saved.
    private let container: ModelContainer

    init() throws {
        container = try PersistenceController.makeContainer(.inMemory)
    }

    private func makeTask(_ title: String = "Task", status: TaskStatus = .todo) -> TaskItem {
        let task = TaskItem(title: title, status: status)
        container.mainContext.insert(task)
        return task
    }

    // MARK: NotificationActionHandler

    @Test func completeActionCompletesAnOpenTask() {
        let service = FakeTaskService()
        let task = makeTask()
        service.tasksByID[task.id] = task
        let handler = NotificationActionHandler(tasks: service, errors: ErrorCenter(), router: AppRouter())

        handler.handle(ReminderScheduler.completeActionIdentifier, taskID: task.id)

        #expect(service.statusChanges.map(\.taskID) == [task.id])
        #expect(service.statusChanges.map(\.status) == [.done])
    }

    @Test func completeActionLeavesACompletedTaskAlone() {
        let service = FakeTaskService()
        let task = makeTask(status: .done)
        service.tasksByID[task.id] = task
        let handler = NotificationActionHandler(tasks: service, errors: ErrorCenter(), router: AppRouter())

        handler.handle(ReminderScheduler.completeActionIdentifier, taskID: task.id)

        #expect(service.statusChanges.isEmpty)
    }

    @Test func snoozeActionMovesTheReminderByOneHour() {
        let service = FakeTaskService()
        let task = makeTask()
        service.tasksByID[task.id] = task
        let handler = NotificationActionHandler(tasks: service, errors: ErrorCenter(), router: AppRouter())

        handler.handle(ReminderScheduler.snoozeActionIdentifier, taskID: task.id)

        #expect(service.snoozes.map(\.taskID) == [task.id])
        #expect(service.snoozes.map(\.interval) == [3600])
    }

    @Test("Actions for a task deleted in the meantime do nothing")
    func actionsForAMissingTask() {
        let service = FakeTaskService()
        let errors = ErrorCenter()
        let handler = NotificationActionHandler(tasks: service, errors: errors, router: AppRouter())

        handler.handle(ReminderScheduler.completeActionIdentifier, taskID: UUID())
        handler.handle(ReminderScheduler.snoozeActionIdentifier, taskID: UUID())

        #expect(service.statusChanges.isEmpty && service.snoozes.isEmpty)
        #expect(errors.current == nil)
    }

    @Test func serviceErrorsAreShown() {
        let service = FakeTaskService()
        let task = makeTask()
        service.tasksByID[task.id] = task
        service.failure = ProjectsError.persistenceFailed
        let errors = ErrorCenter()
        let handler = NotificationActionHandler(tasks: service, errors: errors, router: AppRouter())

        handler.handle(ReminderScheduler.completeActionIdentifier, taskID: task.id)

        #expect(errors.current?.message.contains(ProjectsError.persistenceFailed.errorDescription ?? "-") == true)
    }

    @Test func tappingTheNotificationOpensTheTask() {
        let service = FakeTaskService()
        let router = AppRouter()
        let handler = NotificationActionHandler(tasks: service, errors: ErrorCenter(), router: router)
        let id = UUID()

        handler.handle("com.apple.UNNotificationDefaultActionIdentifier", taskID: id)

        #if os(macOS)
        #expect(router.inspectedTaskID == id)
        #else
        #expect(router.todayPath == [.task(id)])
        #endif
        #expect(service.unexpectedCalls.isEmpty)
    }

    // MARK: TaskDeletion

    @Test("Deleting offers Undo in a toast, which restores the snapshot once")
    func deleteOffersUndoInAToast() {
        let service = FakeTaskService()
        let toasts = ToastCenter()
        let deletion = TaskDeletion(tasks: service, errors: ErrorCenter(), toasts: toasts)
        let tasks = [makeTask("A"), makeTask("B")]

        deletion.delete(tasks, undoManager: nil)

        #expect(service.undoableDeletions == [tasks.map(\.id)])
        #expect(toasts.current?.actionTitle != nil)
        toasts.runAction()
        toasts.runAction()
        #expect(service.restoreCount == 1)
    }

    @Test func deleteRegistersWithTheUndoManager() {
        let service = FakeTaskService()
        let toasts = ToastCenter()
        let deletion = TaskDeletion(tasks: service, errors: ErrorCenter(), toasts: toasts)
        let undoManager = UndoManager()
        undoManager.groupsByEvent = false

        deletion.delete([makeTask()], undoManager: undoManager)
        #expect(undoManager.canUndo)

        // The toast's Undo goes through the undo manager, so Edit ▸ Redo stays consistent.
        toasts.runAction()
        #expect(service.restoreCount == 1)
        #expect(!undoManager.canUndo)
    }

    @Test func aFailedDeletionShowsTheErrorAndNoToast() {
        let service = FakeTaskService()
        service.failure = ProjectsError.persistenceFailed
        let errors = ErrorCenter()
        let toasts = ToastCenter()
        let deletion = TaskDeletion(tasks: service, errors: errors, toasts: toasts)

        deletion.delete([makeTask()], undoManager: nil)

        #expect(errors.current != nil)
        #expect(toasts.current == nil)
    }

    @Test func deletingNothingDoesNothing() {
        let service = FakeTaskService()
        let toasts = ToastCenter()
        TaskDeletion(tasks: service, errors: ErrorCenter(), toasts: toasts).delete([], undoManager: nil)

        #expect(service.undoableDeletions.isEmpty)
        #expect(toasts.current == nil)
    }
}
