import CoreSpotlight
import Foundation
import UserNotifications
import ProjectsCore
import ProjectsData
@testable import Projects

/// Records what the app asks the notification center to do.
final class FakeNotificationCenter: NotificationCenterClient {
    var status: UNAuthorizationStatus = .authorized
    var grantsAuthorization = true
    private(set) var pending: [String: UNNotificationRequest] = [:]
    private(set) var categories: Set<UNNotificationCategory> = []
    private(set) var authorizationRequests = 0

    func authorizationStatus() async -> UNAuthorizationStatus { status }

    func requestAuthorization() async throws -> Bool {
        authorizationRequests += 1
        status = grantsAuthorization ? .authorized : .denied
        return grantsAuthorization
    }

    func add(_ request: UNNotificationRequest) async throws {
        pending[request.identifier] = request
    }

    func removePendingRequests(withIdentifiers identifiers: [String]) {
        for identifier in identifiers {
            pending[identifier] = nil
        }
    }

    func pendingRequestIdentifiers() async -> [String] { Array(pending.keys) }

    func setCategories(_ categories: Set<UNNotificationCategory>) {
        self.categories = categories
    }
}

/// Records indexing calls.
final class FakeSearchIndex: SearchIndexClient {
    private(set) var indexed: [String: CSSearchableItem] = [:]
    private(set) var deleteAllCount = 0

    func indexSearchableItems(_ items: [CSSearchableItem]) async throws {
        for item in items {
            indexed[item.uniqueIdentifier] = item
        }
    }

    func deleteSearchableItems(withIdentifiers identifiers: [String]) async throws {
        for identifier in identifiers {
            indexed[identifier] = nil
        }
    }

    func deleteAllSearchableItems() async throws {
        deleteAllCount += 1
        indexed.removeAll()
    }
}

/// Waits until a condition becomes true. Platform work is dispatched to unstructured tasks,
/// so tests poll instead of sleeping for a fixed time.
func eventually(timeout: Duration = .seconds(2), _ condition: () -> Bool) async -> Bool {
    let deadline = ContinuousClock.now + timeout
    while ContinuousClock.now < deadline {
        if condition() { return true }
        try? await Task.sleep(for: .milliseconds(10))
    }
    return condition()
}

/// A task service that records the calls the app makes and returns prepared tasks.
///
/// Calls a test did not expect throw ``FakeTaskService/UnexpectedCall``, so the code under test
/// reports them through its error handling and the test sees them in `unexpectedCalls`.
final class FakeTaskService: TaskServicing {
    struct UnexpectedCall: Error {
        let name: String
    }

    /// Tasks that `task(id:)` returns.
    var tasksByID: [UUID: TaskItem] = [:]
    /// Thrown by every recorded write instead of performing it.
    var failure: (any Error)?

    private(set) var statusChanges: [(taskID: UUID, status: TaskStatus)] = []
    private(set) var snoozes: [(taskID: UUID, interval: TimeInterval)] = []
    private(set) var undoableDeletions: [[UUID]] = []
    private(set) var restoreCount = 0
    private(set) var unexpectedCalls: [String] = []

    func task(id: UUID) throws -> TaskItem? { tasksByID[id] }

    func setStatus(_ task: TaskItem, to status: TaskStatus) throws -> TaskItem? {
        if let failure { throw failure }
        statusChanges.append((task.id, status))
        return nil
    }

    func snoozeReminder(of task: TaskItem, by interval: TimeInterval) throws {
        if let failure { throw failure }
        snoozes.append((task.id, interval))
    }

    func deleteUndoably(_ tasks: [TaskItem]) throws -> DeletedTasks {
        if let failure { throw failure }
        undoableDeletions.append(tasks.map(\.id))
        return .none
    }

    func restore(_ deleted: DeletedTasks) throws -> [TaskItem] {
        if let failure { throw failure }
        restoreCount += 1
        return []
    }

    // MARK: Not used by the code under test

    private func unexpected(_ name: String = #function) -> UnexpectedCall {
        unexpectedCalls.append(name)
        return UnexpectedCall(name: name)
    }

    func create(_ draft: TaskDraft, in project: Project, column: BoardColumn?) throws -> TaskItem { throw unexpected() }
    func update(_ task: TaskItem, with draft: TaskDraft) throws { throw unexpected() }
    func toggleCompletion(_ task: TaskItem) throws -> TaskItem? { throw unexpected() }
    func move(_ task: TaskItem, to column: BoardColumn, at index: Int) throws -> TaskItem? { throw unexpected() }
    func duplicate(_ task: TaskItem) throws -> TaskItem { throw unexpected() }
    func delete(_ task: TaskItem) throws { throw unexpected() }
    func delete(_ tasks: [TaskItem]) throws { throw unexpected() }
    func setStatus(_ tasks: [TaskItem], to status: TaskStatus) throws -> Int { throw unexpected() }
    func setPriority(_ tasks: [TaskItem], to priority: TaskPriority) throws { throw unexpected() }
    func setDueDate(_ tasks: [TaskItem], to dueDate: Date?) throws { throw unexpected() }
    func addSubtask(to task: TaskItem, title: String) throws -> Subtask { throw unexpected() }
    func toggleSubtask(_ subtask: Subtask) throws { throw unexpected() }
    func renameSubtask(_ subtask: Subtask, to title: String) throws { throw unexpected() }
    func deleteSubtask(_ subtask: Subtask) throws { throw unexpected() }
    func moveSubtasks(of task: TaskItem, fromOffsets source: IndexSet, toOffset destination: Int) throws { throw unexpected() }
    func addAttachment(to task: TaskItem, fileName: String, contentType: String, data: Data) throws -> TaskAttachment { throw unexpected() }
    func deleteAttachment(_ attachment: TaskAttachment) throws { throw unexpected() }
    func addDependency(_ task: TaskItem, blockedBy blocker: TaskItem) throws { throw unexpected() }
    func removeDependency(_ task: TaskItem, blockedBy blocker: TaskItem) throws { throw unexpected() }
    func toggleLabel(_ label: TaskLabel, on task: TaskItem) throws { throw unexpected() }
    func setCustomFieldValue(_ raw: String, for definition: CustomFieldDefinition, on task: TaskItem) throws { throw unexpected() }
    func addComment(to task: TaskItem, text: String) throws -> TaskComment { throw unexpected() }
    func editComment(_ comment: TaskComment, text: String) throws { throw unexpected() }
    func markCommentsRead(of task: TaskItem) throws { throw unexpected() }
    func deleteComment(_ comment: TaskComment) throws { throw unexpected() }
    func addPerson(named name: String, to task: TaskItem) throws { throw unexpected() }
    func removePerson(named name: String, from task: TaskItem) throws { throw unexpected() }
    func addQuestion(to task: TaskItem, text: String) throws -> TaskQuestion { throw unexpected() }
    func toggleQuestion(_ question: TaskQuestion) throws { throw unexpected() }
    func editQuestion(_ question: TaskQuestion, text: String) throws { throw unexpected() }
    func deleteQuestion(_ question: TaskQuestion) throws { throw unexpected() }
}
