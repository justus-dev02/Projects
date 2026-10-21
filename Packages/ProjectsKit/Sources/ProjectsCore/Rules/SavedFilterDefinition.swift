import Foundation

/// What a saved filter ("smart list") stores: the criteria of the task list and its sort order.
///
/// Stored as JSON in `SavedFilter.definition` and in backups. Label identifiers that no longer
/// exist simply match nothing, like a filter on a deleted label in the list itself.
public struct SavedFilterDefinition: Codable, Equatable, Sendable {
    public static let currentVersion = 1

    public var version: Int
    public var filter: TaskFilter
    public var sort: TaskSortOption

    public init(filter: TaskFilter, sort: TaskSortOption) {
        version = Self.currentVersion
        self.filter = filter
        self.sort = sort
    }

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return try encoder.encode(self)
    }

    /// Decodes a stored definition; `nil` for data written by a newer version or damaged data.
    public static func decode(_ data: Data) -> SavedFilterDefinition? {
        guard let definition = try? JSONDecoder().decode(SavedFilterDefinition.self, from: data),
              definition.version <= currentVersion else { return nil }
        return definition
    }
}
