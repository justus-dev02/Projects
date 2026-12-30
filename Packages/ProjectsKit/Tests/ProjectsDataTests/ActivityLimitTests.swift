import Foundation
import SwiftData
import Synchronization
import Testing
import ProjectsCore
@testable import ProjectsData

@Suite("Activity history")
struct ActivityLimitTests {
    /// A clock that advances by one second whenever it is read, so every entry has its own time.
    nonisolated private final class TickingClock: Sendable {
        private let current = Mutex(Date(timeIntervalSinceReferenceDate: 800_000_000))
        func next() -> Date {
            current.withLock { date in
                date += 1
                return date
            }
        }
    }

    @Test("Only the most recent entries are kept")
    func historyIsCapped() throws {
        let container = try PersistenceController.makeContainer(.inMemory)
        let clock = TickingClock()
        let environment = ServiceEnvironment(context: container.mainContext, now: { clock.next() })
        let workspace = try WorkspaceService(environment: environment).create(name: "W")
        let project = try ProjectService(environment: environment).create(ProjectDraft(name: "P"), in: workspace)
        let tasks = TaskService(environment: environment)
        let task = try tasks.create(TaskDraft(title: "Busy"), in: project)

        let extra = 5
        for index in 0..<(ActivityPolicy.maxEntriesPerTask + extra) {
            try tasks.setPriority([task], to: index.isMultiple(of: 2) ? .high : .low)
        }

        let kept = task.sortedActivity
        #expect(kept.count == ActivityPolicy.maxEntriesPerTask)
        #expect(!kept.contains { $0.kind == .created }, "The oldest entries were removed")
        #expect(try container.mainContext.fetchCount(FetchDescriptor<ActivityEntry>()) == ActivityPolicy.maxEntriesPerTask)
    }
}
