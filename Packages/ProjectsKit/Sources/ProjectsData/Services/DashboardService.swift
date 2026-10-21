import Foundation
import SwiftData
import ProjectsCore

/// Numbers shown at the top of the dashboard.
public struct DashboardSummary: Equatable, Sendable {
    public let openTasks: Int
    public let dueToday: Int
    public let overdue: Int
    public let inProgress: Int
    public let completedLast7Days: Int

    public static let empty = DashboardSummary(openTasks: 0, dueToday: 0, overdue: 0, inProgress: 0, completedLast7Days: 0)
}

/// Aggregates for the dashboard. Uses `fetchCount` so that the numbers stay cheap even with
/// tens of thousands of tasks (see `docs/PERFORMANCE.md`).
public final class DashboardService {
    /// How many tasks the focus and upcoming lists show unless a caller asks for another number.
    public static let defaultListLimit = 20

    private let environment: ServiceEnvironment

    public init(environment: ServiceEnvironment) {
        self.environment = environment
    }

    /// Counts across the tasks of active projects (``TaskQueries/activeProjects()``).
    public func summary() throws -> DashboardSummary {
        let now = environment.now()
        let calendar = environment.calendar
        let weekAgo = calendar.date(byAdding: .day, value: -7, to: now) ?? now
        let openStatuses = Set(TaskStatus.allCases.filter { !$0.isCompleted })

        return DashboardSummary(
            openTasks: try environment.count(TaskQueries.active(withStatusIn: openStatuses)),
            dueToday: try environment.count(TaskQueries.dueToday(now: now, calendar: calendar)),
            overdue: try environment.count(TaskQueries.overdue(now: now)),
            inProgress: try environment.count(TaskQueries.active(withStatusIn: [.inProgress, .review])),
            completedLast7Days: try environment.count(TaskQueries.completed(since: weekAgo))
        )
    }

    /// Open tasks due today (including overdue ones), most urgent first.
    public func focusTasks(limit: Int = defaultListLimit) throws -> [TaskItem] {
        let now = environment.now()
        let calendar = environment.calendar
        let endOfToday = DueFilter.today.dateRange(now: now, calendar: calendar)?.upperBound ?? now
        return try environment.fetch(TaskQueries.open(dueIn: Date.distantPast..<endOfToday, limit: limit))
    }

    /// Open tasks due in the next seven days after today.
    public func upcomingTasks(limit: Int = defaultListLimit) throws -> [TaskItem] {
        let now = environment.now()
        let calendar = environment.calendar
        let startOfTomorrow = DueFilter.today.dateRange(now: now, calendar: calendar)?.upperBound ?? now
        let end = calendar.date(byAdding: .day, value: 7, to: startOfTomorrow) ?? startOfTomorrow
        return try environment.fetch(TaskQueries.open(dueIn: startOfTomorrow..<end, limit: limit))
    }

    /// The next moment after `date` at which the dashboard changes without any data change:
    /// the earlier of the next midnight and the next due date of an open task (it becomes overdue).
    public func nextChange(after date: Date) throws -> Date {
        let calendar = environment.calendar
        let midnight = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: date)) ?? date.addingTimeInterval(86_400)
        guard let nextDue = try environment.fetch(TaskQueries.nextDue(after: date)).first?.dueDate else {
            return midnight
        }
        return min(midnight, nextDue)
    }
}
