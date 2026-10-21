import Foundation
import Observation
import SwiftData
import ProjectsCore
import ProjectsData

/// The state and actions of the task list ("Tasks"): filter, sort order, paging, selection and
/// the bulk actions. The view only lays them out; the rules live here and are unit tested.
///
/// The list itself stays an `@Query` (built from ``descriptor(now:calendar:)``), so it updates
/// by itself when tasks change.
@Observable
final class TaskListModel {
    static let pageSize = 100
    /// Where the sort order is remembered between launches.
    static let sortKey = "tasks.sort"

    /// The filter of the list. Changing it starts again at the first page.
    var filter: TaskFilter {
        didSet {
            if filter != oldValue { limit = Self.pageSize }
        }
    }

    var sort: TaskSortOption {
        didSet { defaults.set(sort.rawValue, forKey: Self.sortKey) }
    }

    /// How many tasks the list shows; grows by ``pageSize`` with ``loadMore()``.
    private(set) var limit = TaskListModel.pageSize

    /// Selected tasks. On iOS only while ``isSelecting``; on the Mac through the table.
    var selection = Set<UUID>()
    private(set) var isSelecting = false

    @ObservationIgnored private let tasks: any TaskLookup & TaskBulkEditing
    @ObservationIgnored private let deletion: TaskDeletion
    @ObservationIgnored private let errors: ErrorCenter
    @ObservationIgnored private let defaults: UserDefaults

    init(
        tasks: any TaskLookup & TaskBulkEditing,
        deletion: TaskDeletion,
        errors: ErrorCenter,
        defaults: UserDefaults = .standard,
        filter: TaskFilter = TaskFilter(includeCompleted: false)
    ) {
        self.tasks = tasks
        self.deletion = deletion
        self.errors = errors
        self.defaults = defaults
        self.filter = filter
        sort = defaults.string(forKey: Self.sortKey).flatMap(TaskSortOption.init(rawValue:)) ?? .dueDate
    }

    // MARK: Paging

    /// The page in the store, with one task more than ``limit`` to tell whether another page exists.
    func descriptor(now: Date, calendar: Calendar) -> FetchDescriptor<TaskItem> {
        TaskQueries.descriptor(filter: filter, sort: sort, now: now, calendar: calendar, limit: limit + 1)
    }

    struct Page {
        let tasks: [TaskItem]
        let hasMore: Bool
    }

    /// The visible tasks of what ``descriptor(now:calendar:)`` fetched.
    func page(of fetched: [TaskItem]) -> Page {
        Page(tasks: TaskQueries.finalize(Array(fetched.prefix(limit)), sort: sort), hasMore: fetched.count > limit)
    }

    func loadMore() {
        limit += Self.pageSize
    }

    // MARK: Quick filters

    func isActive(_ quickFilter: QuickFilter) -> Bool {
        quickFilter.isActive(in: filter)
    }

    /// Applies a quick filter, or removes it when it is active.
    func toggle(_ quickFilter: QuickFilter) {
        filter = quickFilter.toggled(in: filter)
    }

    // MARK: Selection

    func toggleSelecting() {
        isSelecting.toggle()
        if !isSelecting { selection.removeAll() }
    }

    func toggleSelection(of id: UUID) {
        if selection.contains(id) {
            selection.remove(id)
        } else {
            selection.insert(id)
        }
    }

    // MARK: Bulk actions

    func completeSelection() {
        applyToSelection { try tasks.setStatus($0, to: .done) }
    }

    func setPriorityOfSelection(_ priority: TaskPriority) {
        applyToSelection { try tasks.setPriority($0, to: priority) }
    }

    /// Sets the due date of the selected tasks to 17:00 of the day `dayOffset` days from `now`.
    func setDueDateOfSelection(dayOffset: Int, now: Date, calendar: Calendar) {
        let due = Self.dueDate(dayOffset: dayOffset, now: now, calendar: calendar)
        applyToSelection { try tasks.setDueDate($0, to: due) }
    }

    func removeDueDateOfSelection() {
        applyToSelection { try tasks.setDueDate($0, to: nil) }
    }

    /// Deletes the selected tasks with undo and clears the selection.
    func deleteSelection(undoManager: UndoManager?) {
        delete(selection, undoManager: undoManager)
    }

    /// Deletes tasks with undo and removes them from the selection.
    func delete(_ ids: Set<UUID>, undoManager: UndoManager?) {
        let selected = resolve(ids)
        selection.subtract(ids)
        deletion.delete(selected, undoManager: undoManager)
    }

    /// The due date bulk actions set: the end of the working day, 17:00.
    static func dueDate(dayOffset: Int, now: Date, calendar: Calendar) -> Date {
        let start = calendar.startOfDay(for: now)
        let day = calendar.date(byAdding: .day, value: dayOffset, to: start) ?? start
        return calendar.date(bySettingHour: 17, minute: 0, second: 0, of: day) ?? day
    }

    private func applyToSelection(_ action: ([TaskItem]) throws -> Void) {
        let selected = resolve(selection)
        guard !selected.isEmpty else { return }
        errors.perform { try action(selected) }
    }

    /// Selected identifiers may belong to tasks that were deleted on another device meanwhile.
    private func resolve(_ ids: Set<UUID>) -> [TaskItem] {
        ids.compactMap { try? tasks.task(id: $0) }
    }
}
