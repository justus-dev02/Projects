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

/// A task service for the coordinators: the workflow role (notification actions) and the
/// deleting role (delete with undo). Records the calls and returns prepared tasks.
///
/// Calls a test did not expect throw ``FakeTaskService/UnexpectedCall``, so the code under test
/// reports them through its error handling and the test sees them in `unexpectedCalls`.
final class FakeTaskService: TaskWorkflow, TaskDeleting {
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

    func toggleCompletion(_ task: TaskItem) throws -> TaskItem? { throw unexpected() }
    func move(_ task: TaskItem, to column: BoardColumn, at index: Int) throws -> TaskItem? { throw unexpected() }
    func addDependency(_ task: TaskItem, blockedBy blocker: TaskItem) throws { throw unexpected() }
    func removeDependency(_ task: TaskItem, blockedBy blocker: TaskItem) throws { throw unexpected() }
    func delete(_ task: TaskItem) throws { throw unexpected() }
    func delete(_ tasks: [TaskItem]) throws { throw unexpected() }
}
