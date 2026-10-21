import Foundation
import SwiftData
import Testing
import ProjectsCore
@testable import ProjectsData

@Suite("Saved filters")
struct SavedFilterTests {
    private let definition = SavedFilterDefinition(
        filter: TaskFilter(searchText: "Bericht", priorities: [.high, .urgent], due: .next7Days, includeCompleted: false),
        sort: .priority
    )

    @Test("A saved filter keeps its criteria and sort order")
    func roundTrip() throws {
        let stack = try TestStack()
        let service = SavedFilterService(environment: stack.environment)

        let saved = try service.create(name: "  Urgent this week ", definition: definition)

        #expect(saved.name == "Urgent this week")
        #expect(saved.savedDefinition == definition)
    }

    @Test("Names are validated")
    func nameValidation() throws {
        let stack = try TestStack()
        let service = SavedFilterService(environment: stack.environment)
        #expect(throws: ProjectsError.emptyField(.filterName)) {
            try service.create(name: "  ", definition: definition)
        }
    }

    @Test("Filters keep their order and can be reordered, renamed, updated and deleted")
    func editing() throws {
        let stack = try TestStack()
        let service = SavedFilterService(environment: stack.environment)
        let first = try service.create(name: "First", definition: definition)
        let second = try service.create(name: "Second", definition: definition)
        #expect(try service.savedFilters().map(\.id) == [first.id, second.id])

        try service.move(fromOffsets: [1], toOffset: 0)
        #expect(try service.savedFilters().map(\.id) == [second.id, first.id])

        try service.rename(first, to: "Renamed")
        let changed = SavedFilterDefinition(filter: .all, sort: .title)
        try service.update(first, definition: changed)
        #expect(first.name == "Renamed")
        #expect(first.savedDefinition == changed)

        try service.delete(second)
        #expect(try service.savedFilters().map(\.id) == [first.id])
    }

    @Test("Definitions from a newer version are not applied")
    func newerVersionsAreIgnored() throws {
        var future = definition
        future.version = SavedFilterDefinition.currentVersion + 1
        #expect(SavedFilterDefinition.decode(try future.encoded()) == nil)
    }

    @Test("Backups contain saved filters")
    func backupRoundTrip() throws {
        let stack = try TestStack()
        _ = try SavedFilterService(environment: stack.environment).create(name: "Urgent", definition: definition)
        let data = try stack.backup.exportJSON()

        let target = try TestStack()
        try target.backup.importJSON(data, mode: .replaceAll)

        let restored = try SavedFilterService(environment: target.environment).savedFilters()
        #expect(restored.map(\.name) == ["Urgent"])
        #expect(restored.first?.savedDefinition == definition)

        try target.backup.importJSON(data, mode: .merge)
        #expect(try target.count(SavedFilter.self) == 1, "Merging skips filters that exist")
    }
}
