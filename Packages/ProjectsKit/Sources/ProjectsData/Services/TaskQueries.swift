import Foundation
import SwiftData
import ProjectsCore

/// Builds fetch descriptors for task lists so that filtering and sorting run inside SQLite
/// instead of loading every task into memory.
public enum TaskQueries {
    /// Tasks whose project is not archived and does not lie in an archived workspace: the store
    /// form of ``TaskItem/isInArchive``. Every query that spans projects (task list, "Today",
    /// reminders, widget, Spotlight, Siri) includes it; queries for one project do not, so an
    /// archived project still shows its own tasks.
    public static func activeProjects() -> Predicate<TaskItem> {
        // Written with nested closures instead of `task.project?.workspace?.isArchived`: older
        // SwiftData runtimes (iOS 26.2–26.5) cannot translate a key path applied to the result of
        // optional chaining ("Unsupported function expression TERNARY(…).isArchived") and crash.
        // Here every key path starts at a variable. Verified by `ArchiveTests` on iOS 26.5.
        #Predicate<TaskItem> { task in
            task.project.flatMap { project in
                !project.isArchived && project.workspace.flatMap { workspace in !workspace.isArchived } == true
            } == true
        }
    }

    /// A descriptor for the task list. Every criterion of `filter`, labels included, runs in the
    /// store, so `fetchLimit` pages count matching tasks only. Without `projectID` the list spans
    /// all ``activeProjects()``; with it, exactly that project, archived or not.
    public static func descriptor(
        filter: TaskFilter,
        sort: TaskSortOption,
        projectID: UUID? = nil,
        now: Date,
        calendar: Calendar,
        limit: Int? = nil
    ) -> FetchDescriptor<TaskItem> {
        var descriptor = FetchDescriptor<TaskItem>(
            predicate: predicate(filter: filter, projectID: projectID, now: now, calendar: calendar),
            sortBy: sortDescriptors(for: sort)
        )
        descriptor.fetchLimit = limit
        return descriptor
    }

    public static func predicate(filter: TaskFilter, projectID: UUID?, now: Date, calendar: Calendar) -> Predicate<TaskItem> {
        let doneRaw = TaskStatus.done.rawValue
        let excludeCompleted = !filter.includeCompleted || filter.due == .overdue
        let statusRaws = filter.statuses.map(\.rawValue)
        let filterStatus = !statusRaws.isEmpty
        let priorityRaws = filter.priorities.map(\.rawValue)
        let filterPriority = !priorityRaws.isEmpty
        let search = filter.trimmedSearchText
        let filterSearch = !search.isEmpty
        let range = filter.due.dateRange(now: now, calendar: calendar)
        let filterRange = range != nil
        let lowerBound = range?.lowerBound ?? .distantPast
        let upperBound = range?.upperBound ?? .distantFuture
        let requireNoDueDate = filter.due == .noDueDate
        let labelIDs = Array(filter.labelIDs)
        let filterLabels = !labelIDs.isEmpty
        let filterProject = projectID != nil
        let project = projectID ?? UUID()
        // A missing due date maps to `farPast` for the lower and `farFuture` for the upper bound
        // check, so it can never satisfy both and is excluded from every date range.
        let farFuture = Date.distantFuture
        let farPast = Date.distantPast

        let statusPredicate = #Predicate<TaskItem> { task in
            (!excludeCompleted || task.statusRaw != doneRaw)
                && (!filterStatus || statusRaws.contains(task.statusRaw))
                && (!filterPriority || priorityRaws.contains(task.priorityRaw))
        }
        let datePredicate = #Predicate<TaskItem> { task in
            (!requireNoDueDate || task.dueDate == nil)
                && (!filterRange || ((task.dueDate ?? farPast) >= lowerBound && (task.dueDate ?? farFuture) < upperBound))
        }
        let textPredicate = #Predicate<TaskItem> { task in
            !filterSearch || task.title.localizedStandardContains(search) || task.details.localizedStandardContains(search)
        }
        // The texts of ``TaskItem/relatedSearchTexts``, each a subquery on a to-many relationship.
        let childTextPredicate = #Predicate<TaskItem> { task in
            task.subtasks.flatMap { items in items.contains { $0.title.localizedStandardContains(search) } } == true
                || task.comments.flatMap { items in items.contains { $0.text.localizedStandardContains(search) } } == true
        }
        let nameTextPredicate = #Predicate<TaskItem> { task in
            task.labels.flatMap { items in items.contains { $0.name.localizedStandardContains(search) } } == true
                || task.people.flatMap { items in items.contains { $0.name.localizedStandardContains(search) } } == true
        }
        let searchPredicate = #Predicate<TaskItem> { task in
            !filterSearch || textPredicate.evaluate(task) || childTextPredicate.evaluate(task) || nameTextPredicate.evaluate(task)
        }
        let active = activeProjects()
        let scopePredicate = #Predicate<TaskItem> { task in
            (filterProject && task.project?.id == project) || (!filterProject && active.evaluate(task))
        }
        // Any of the selected labels matches. The store evaluates this as a subquery on the
        // many-to-many relationship.
        let labelPredicate = #Predicate<TaskItem> { task in
            !filterLabels || task.labels.flatMap { labels in labels.contains { labelIDs.contains($0.id) } } == true
        }
        return #Predicate<TaskItem> { task in
            statusPredicate.evaluate(task) && datePredicate.evaluate(task) && searchPredicate.evaluate(task)
                && labelPredicate.evaluate(task) && scopePredicate.evaluate(task)
        }
    }

    public static func sortDescriptors(for sort: TaskSortOption) -> [SortDescriptor<TaskItem>] {
        switch sort {
        case .dueDate:
            [SortDescriptor(\.dueDate), SortDescriptor(\.priorityRaw, order: .reverse), SortDescriptor(\.createdAt)]
        case .priority:
            [SortDescriptor(\.priorityRaw, order: .reverse), SortDescriptor(\.dueDate), SortDescriptor(\.createdAt)]
        case .createdAt:
            [SortDescriptor(\.createdAt, order: .reverse)]
        case .title:
            [SortDescriptor(\.title, comparator: .localizedStandard), SortDescriptor(\.createdAt)]
        }
    }

    /// SQLite sorts `NULL` first. For due date sorting, tasks without a due date belong at the end.
    /// Because the store returns them as one contiguous block at the start, rotating that block
    /// is O(n) and does not touch any other property.
    public static func finalize(_ tasks: [TaskItem], sort: TaskSortOption) -> [TaskItem] {
        guard sort == .dueDate else { return tasks }
        let withoutDate = tasks.prefix { $0.dueDate == nil }
        return Array(tasks.dropFirst(withoutDate.count)) + withoutDate
    }

    /// Tasks of ``activeProjects()`` whose status is one of `statuses`, e.g. for dashboard counts.
    public static func active(withStatusIn statuses: Set<TaskStatus>) -> FetchDescriptor<TaskItem> {
        let raws = statuses.map(\.rawValue)
        let active = activeProjects()
        return FetchDescriptor<TaskItem>(predicate: #Predicate { task in
            raws.contains(task.statusRaw) && active.evaluate(task)
        })
    }

    /// Tasks of ``activeProjects()`` completed at or after `date`.
    public static func completed(since date: Date) -> FetchDescriptor<TaskItem> {
        let doneRaw = TaskStatus.done.rawValue
        let farPast = Date.distantPast
        let active = activeProjects()
        return FetchDescriptor<TaskItem>(predicate: #Predicate { task in
            task.statusRaw == doneRaw && (task.completedAt ?? farPast) >= date && active.evaluate(task)
        })
    }

    /// Open tasks of ``activeProjects()`` due within `range`, earliest first.
    public static func open(dueIn range: Range<Date>, limit: Int? = nil) -> FetchDescriptor<TaskItem> {
        let doneRaw = TaskStatus.done.rawValue
        let lower = range.lowerBound
        let upper = range.upperBound
        let farFuture = Date.distantFuture
        let farPast = Date.distantPast
        let active = activeProjects()
        var descriptor = FetchDescriptor<TaskItem>(
            predicate: #Predicate { task in
                task.statusRaw != doneRaw
                    && (task.dueDate ?? farPast) >= lower
                    && (task.dueDate ?? farFuture) < upper
                    && active.evaluate(task)
            },
            sortBy: [SortDescriptor(\.dueDate), SortDescriptor(\.priorityRaw, order: .reverse)]
        )
        descriptor.fetchLimit = limit
        return descriptor
    }

    /// Open tasks whose due date lies before `now`.
    public static func overdue(now: Date, limit: Int? = nil) -> FetchDescriptor<TaskItem> {
        open(dueIn: Date.distantPast..<now, limit: limit)
    }

    /// Open tasks due on the calendar day of `now` (including earlier hours of that day).
    public static func dueToday(now: Date, calendar: Calendar, limit: Int? = nil) -> FetchDescriptor<TaskItem> {
        let range = DueFilter.today.dateRange(now: now, calendar: calendar) ?? now..<now
        return open(dueIn: range, limit: limit)
    }

    /// The open task of ``activeProjects()`` that becomes overdue next, i.e. the earliest due date
    /// after `now`. Used to refresh "Overdue" exactly when it changes.
    public static func nextDue(after now: Date) -> FetchDescriptor<TaskItem> {
        let doneRaw = TaskStatus.done.rawValue
        let farPast = Date.distantPast
        let active = activeProjects()
        var descriptor = FetchDescriptor<TaskItem>(
            predicate: #Predicate { task in
                task.statusRaw != doneRaw && (task.dueDate ?? farPast) > now && active.evaluate(task)
            },
            sortBy: [SortDescriptor(\.dueDate)]
        )
        descriptor.fetchLimit = 1
        return descriptor
    }

    /// Open tasks of ``activeProjects()`` with a reminder in the future. Used to rebuild the
    /// notification schedule.
    public static func upcomingReminders(now: Date, limit: Int) -> FetchDescriptor<TaskItem> {
        let doneRaw = TaskStatus.done.rawValue
        let farPast = Date.distantPast
        let active = activeProjects()
        var descriptor = FetchDescriptor<TaskItem>(
            predicate: #Predicate { task in
                task.statusRaw != doneRaw && (task.reminderDate ?? farPast) > now && active.evaluate(task)
            },
            sortBy: [SortDescriptor(\.reminderDate)]
        )
        descriptor.fetchLimit = limit
        return descriptor
    }

    /// Text search across the tasks of ``activeProjects()``, used by App Intents. Finds tasks by
    /// title, notes, subtasks, comments, labels and people, like the task list.
    public static func search(_ text: String, limit: Int) -> FetchDescriptor<TaskItem> {
        descriptor(
            filter: TaskFilter(searchText: text),
            sort: .dueDate,
            now: .now,
            calendar: .current,
            limit: limit
        )
    }
}
