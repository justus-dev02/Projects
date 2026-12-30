import EventKit
import Foundation
import ProjectsCore

/// A list in Apple Reminders.
struct ReminderList: Identifiable, Hashable, Sendable {
    let id: String
    let title: String
}

/// The part of EventKit the import uses, so the import flow can be tested without access to the
/// user's reminders.
protocol RemindersClient: AnyObject {
    /// Asks for access if the user has not decided yet. `false` when access is denied.
    func requestAccess() async throws -> Bool
    func lists() -> [ReminderList]
    func reminders(inLists ids: Set<String>, includeCompleted: Bool) async -> [ImportedTask]
}

/// Reads Apple Reminders through EventKit.
final class EventKitRemindersClient: RemindersClient {
    private let store = EKEventStore()

    func requestAccess() async throws -> Bool {
        switch EKEventStore.authorizationStatus(for: .reminder) {
        case .fullAccess: true
        case .notDetermined: try await store.requestFullAccessToReminders()
        default: false
        }
    }

    func lists() -> [ReminderList] {
        store.calendars(for: .reminder)
            .map { ReminderList(id: $0.calendarIdentifier, title: $0.title) }
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    func reminders(inLists ids: Set<String>, includeCompleted: Bool) async -> [ImportedTask] {
        let calendars = store.calendars(for: .reminder).filter { ids.contains($0.calendarIdentifier) }
        guard !calendars.isEmpty else { return [] }
        let predicate = includeCompleted
            ? store.predicateForReminders(in: calendars)
            : store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: calendars)
        let calendar = Calendar.current
        return await withCheckedContinuation { continuation in
            store.fetchReminders(matching: predicate) { reminders in
                let tasks = (reminders ?? []).map { reminder in
                    Self.importedTask(
                        title: reminder.title ?? "",
                        notes: reminder.notes ?? "",
                        priority: reminder.priority,
                        due: reminder.dueDateComponents,
                        isCompleted: reminder.isCompleted,
                        calendar: calendar
                    )
                }
                continuation.resume(returning: tasks)
            }
        }
    }

    /// Maps the values of a reminder. Reminders' priority is 1–4 for high ("!!!"), 5 for medium
    /// and 6–9 for low; 0 means none. A due date without a time gets ``DueDateDefaults/hour``.
    nonisolated static func importedTask(
        title: String,
        notes: String,
        priority: Int,
        due: DateComponents?,
        isCompleted: Bool,
        calendar: Calendar
    ) -> ImportedTask {
        let taskPriority: TaskPriority = switch priority {
        case 1...4: .high
        case 6...9: .low
        default: .medium
        }
        var dueDate: Date?
        if let due, let day = calendar.date(from: DateComponents(year: due.year, month: due.month, day: due.day)) {
            if let hour = due.hour {
                dueDate = calendar.date(bySettingHour: hour, minute: due.minute ?? 0, second: 0, of: day)
            } else {
                dueDate = DueDateDefaults.endOfWorkday(on: day, calendar: calendar)
            }
        }
        return ImportedTask(title: title, details: notes, priority: taskPriority, dueDate: dueDate, isCompleted: isCompleted)
    }
}
