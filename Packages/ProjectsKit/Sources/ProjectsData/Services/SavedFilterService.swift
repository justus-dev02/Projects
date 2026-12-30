import Foundation
import SwiftData
import ProjectsCore

/// Named task filters ("smart lists"). The filter criteria and sort order are stored as a
/// ``SavedFilterDefinition``; the task list applies them like any other filter.
public final class SavedFilterService {
    static let maxNameLength = 60

    private let environment: ServiceEnvironment

    public init(environment: ServiceEnvironment) {
        self.environment = environment
    }

    private var context: ModelContext { environment.context }

    /// All saved filters in their order.
    public func savedFilters() throws -> [SavedFilter] {
        try environment.fetch(FetchDescriptor<SavedFilter>(sortBy: [SortDescriptor(\.order), SortDescriptor(\.createdAt)]))
    }

    /// Saves the definition under a name, at the end of the list.
    @discardableResult
    public func create(name: String, definition: SavedFilterDefinition, symbolName: String, colorHex: String) throws -> SavedFilter {
        let name = try Validation.name(name, field: .filterName, maxLength: Self.maxNameLength)
        let order = SparseOrder.appendKey(after: try savedFilters().map(\.order))
        let saved = SavedFilter(name: name, symbolName: symbolName, colorHex: colorHex, definition: try encode(definition), order: order)
        let now = environment.now()
        saved.createdAt = now
        saved.updatedAt = now
        context.insert(saved)
        try environment.save()
        return saved
    }

    public func rename(_ saved: SavedFilter, to name: String) throws {
        saved.name = try Validation.name(name, field: .filterName, maxLength: Self.maxNameLength)
        saved.updatedAt = environment.now()
        try environment.save()
    }

    /// Replaces the stored criteria, e.g. "Update with Current Filter".
    public func update(_ saved: SavedFilter, definition: SavedFilterDefinition) throws {
        saved.definition = try encode(definition)
        saved.updatedAt = environment.now()
        try environment.save()
    }

    public func delete(_ saved: SavedFilter) throws {
        context.delete(saved)
        try environment.save()
    }

    /// Reorders with `List.onMove` semantics.
    public func move(fromOffsets source: IndexSet, toOffset destination: Int) throws {
        let filters = try savedFilters()
        let ids = OrderedMove.move(filters.map(\.id), fromOffsets: source, toOffset: destination)
        let byID = Dictionary(uniqueKeysWithValues: filters.map { ($0.id, $0) })
        for (id, key) in zip(ids, SparseOrder.renumbered(count: ids.count)) {
            byID[id]?.order = key
        }
        try environment.save()
    }

    private func encode(_ definition: SavedFilterDefinition) throws -> Data {
        do {
            return try definition.encoded()
        } catch {
            throw ProjectsError.persistenceFailed
        }
    }
}
