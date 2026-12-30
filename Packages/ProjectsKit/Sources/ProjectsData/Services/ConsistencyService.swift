import Foundation
import SwiftData
import ProjectsCore

/// What ``ConsistencyService/repair()`` changed.
public struct RepairReport: Equatable, Sendable {
    /// Tasks moved into a column that matches their status, or into their own project's board.
    public var movedToMatchingColumn = 0
    /// Tasks whose completion date did not match their status.
    public var completionDateFixed = 0
    /// Columns whose tasks shared sort keys and were renumbered.
    public var columnsRenumbered = 0
    /// Tasks whose people were moved from the pre-version-3 array into records, or whose duplicate
    /// people (added on two devices at the same time) were merged.
    public var peopleNormalized = 0

    public var isEmpty: Bool { self == RepairReport() }
}

/// Restores the invariants of the board after changes the services could not control: iCloud
/// merges of edits made on two devices, backups written by other versions, or crashes mid-write.
///
/// The services keep these invariants themselves; the repair only covers what they cannot control:
/// 1. The placement rule of ``TaskItem/ensurePlacement()``: a task lies in a column of its own
///    project that represents its status, if there is one. The status is never changed.
/// 2. `completedAt` is set exactly for completed tasks.
/// 3. Tasks of a column have distinct sort keys, so the order is stable on every device.
/// 4. A task's people are records, unique by name ignoring case (``TaskItem/normalizePeople(in:)``).
public final class ConsistencyService {
    private let environment: ServiceEnvironment

    public init(environment: ServiceEnvironment) {
        self.environment = environment
    }

    /// Checks every task and fixes what is inconsistent. Saves only when something changed.
    @discardableResult
    public func repair() throws -> RepairReport {
        var report = RepairReport()
        var changed: [TaskItem] = []
        let projects = try environment.fetch(FetchDescriptor<Project>())

        for project in projects {
            for task in project.taskList where task.normalizePeople(in: environment.context) {
                report.peopleNormalized += 1
                changed.append(task)
            }
            let columns = project.sortedColumns
            guard !columns.isEmpty else { continue }
            for task in project.taskList where repair(task, report: &report) {
                changed.append(task)
            }
            for column in columns where hasDuplicateKeys(column) {
                for (task, key) in zip(column.sortedTasks, SparseOrder.renumbered(count: column.sortedTasks.count)) {
                    task.order = key
                }
                report.columnsRenumbered += 1
            }
        }

        if !report.isEmpty {
            var reported = Set<UUID>()
            try environment.save(changed: changed.filter { reported.insert($0.id).inserted })
            Log.services.notice("Repaired board consistency: \(String(describing: report), privacy: .public)")
        }
        return report
    }

    /// Fixes the column and completion date of one task.
    /// - Returns: `true` when the task changed.
    private func repair(_ task: TaskItem, report: inout RepairReport) -> Bool {
        var didChange = false
        if task.ensurePlacement() {
            report.movedToMatchingColumn += 1
            didChange = true
        }
        if task.isCompleted != (task.completedAt != nil) {
            task.completedAt = task.isCompleted ? task.updatedAt : nil
            report.completionDateFixed += 1
            didChange = true
        }
        return didChange
    }

    private func hasDuplicateKeys(_ column: BoardColumn) -> Bool {
        let keys = (column.tasks ?? []).map(\.order)
        return Set(keys).count != keys.count
    }
}
