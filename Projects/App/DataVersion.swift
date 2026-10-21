import Observation

/// Counts data changes. Views that show derived values (statistics) use it as a `task(id:)`
/// trigger, because those values do not come from an `@Query` that would refresh by itself.
@Observable
final class DataVersion {
    private(set) var value = 0

    func bump() {
        value += 1
    }
}
