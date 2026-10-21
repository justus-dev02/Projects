import Foundation

/// How long deleted tasks stay in the trash.
public enum TrashPolicy {
    public static let retentionDays = 30

    /// When a task deleted at `deletedAt` is removed for good.
    public static func expiryDate(deletedAt: Date, calendar: Calendar) -> Date {
        calendar.date(byAdding: .day, value: retentionDays, to: deletedAt) ?? deletedAt
    }

    /// Entries deleted before this date have expired.
    public static func expiryCutoff(now: Date, calendar: Calendar) -> Date {
        calendar.date(byAdding: .day, value: -retentionDays, to: now) ?? now
    }

    /// Whole days until the entry is removed, never negative.
    public static func daysRemaining(deletedAt: Date, now: Date, calendar: Calendar) -> Int {
        let expiry = expiryDate(deletedAt: deletedAt, calendar: calendar)
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: expiry)).day ?? 0
        return max(days, 0)
    }
}
