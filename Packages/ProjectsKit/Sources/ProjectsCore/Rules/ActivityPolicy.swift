import Foundation

/// Limits for the activity history of a task. Every entry is a record that iCloud syncs to all
/// devices, so the history keeps only the most recent entries.
public enum ActivityPolicy {
    /// The number of entries kept per task. Older entries are removed when a new one is added.
    public static let maxEntriesPerTask = 100
}
