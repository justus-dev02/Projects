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

    /// The saved filter applied last. Offered for "Update with Current Filter" once the filter
    /// was changed from it.
    private(set) var appliedSavedFilterID: UUID?

    /// Selected tasks. On iOS only while ``isSelecting``; on the Mac through the table.
    var selection = Set<UUID>()
    private(set) var isSelecting = false

    @ObservationIgnored private let tasks: any TaskLookup & TaskBulkEditing
    @ObservationIgnored private let savedFilters: any SavedFilterServicing
    @ObservationIgnored private let deletion: TaskDeletion
    @ObservationIgnored private let errors: ErrorCenter
    @ObservationIgnored private let defaults: UserDefaults

    init(
        tasks: any TaskLookup & TaskBulkEditing,
        savedFilters: any SavedFilterServicing,
        deletion: TaskDeletion,
        errors: ErrorCenter,
        defaults: UserDefaults = .standard,
        filter: TaskFilter = TaskFilter(includeCompleted: false)
    ) {
        self.tasks = tasks
        self.savedFilters = savedFilters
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

    // MARK: Saved filters

    /// The current filter and sort order as they would be saved.
    var currentDefinition: SavedFilterDefinition {
        SavedFilterDefinition(filter: filter, sort: sort)
    }

    /// The saved filter that matches the list exactly, if any. Shown as the list's name.
    func matchingSavedFilter(among saved: [SavedFilter]) -> SavedFilter? {
        let current = currentDefinition
        return saved.first { $0.savedDefinition == current }
    }

    /// The applied saved filter when the list no longer matches it, so it can be updated.
    func modifiedSavedFilter(among saved: [SavedFilter]) -> SavedFilter? {
        guard let applied = saved.first(where: { $0.id == appliedSavedFilterID }) else { return nil }
        return applied.savedDefinition == currentDefinition ? nil : applied
    }

    func apply(_ saved: SavedFilter) {
        guard let definition = saved.savedDefinition else { return }
        filter = definition.filter
        sort = definition.sort
        appliedSavedFilterID = saved.id
    }

    /// Saves the current filter under `name`.
    /// - Returns: `true` when it was saved.
    @discardableResult
    func saveCurrentFilter(named name: String) -> Bool {
        let definition = currentDefinition
        guard let saved = errors.attempt({ try savedFilters.create(name: name, definition: definition) }) else { return false }
        appliedSavedFilterID = saved.id
        return true
    }

    func updateSavedFilter(_ saved: SavedFilter) {
        let definition = currentDefinition
        errors.perform { try savedFilters.update(saved, definition: definition) }
    }

    func renameSavedFilter(_ saved: SavedFilter, to name: String) {
        errors.perform { try savedFilters.rename(saved, to: name) }
    }

    func deleteSavedFilters(at offsets: IndexSet, in saved: [SavedFilter]) {
        for index in offsets where saved.indices.contains(index) {
            if saved[index].id == appliedSavedFilterID { appliedSavedFilterID = nil }
            errors.perform { try savedFilters.delete(saved[index]) }
        }
    }

    func moveSavedFilters(fromOffsets source: IndexSet, toOffset destination: Int) {
        errors.perform { try savedFilters.move(fromOffsets: source, toOffset: destination) }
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

    /// Sets the due date of the selected tasks to the end of the working day `dayOffset` days
    /// from `now`.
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

    /// The due date bulk actions set: the end of the working day (``DueDateDefaults``).
    static func dueDate(dayOffset: Int, now: Date, calendar: Calendar) -> Date {
        let start = calendar.startOfDay(for: now)
        let day = calendar.date(byAdding: .day, value: dayOffset, to: start) ?? start
        return DueDateDefaults.endOfWorkday(on: day, calendar: calendar)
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
