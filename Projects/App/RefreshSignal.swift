import Foundation
import Observation
import OSLog

/// Tells views when values that no `@Query` keeps current have to be computed again: dashboard
/// statistics, and every list that compares with the current time ("Today", "Overdue").
///
/// Two things make those values stale:
/// - **data changes**, reported through ``dataDidChange()`` (services, merges, background work),
/// - **time passing**: at midnight, when the clock or time zone changes, and when the next open
///   task becomes overdue. After ``start()`` the signal keeps one timer for the earliest of these
///   moments (``DashboardServicing/nextChange(after:)``) and observes the system notifications.
///
/// Views use ``key`` as their `task(id:)` trigger and pass ``Key/now`` to queries instead of
/// reading the clock, so a list and its statistics always refer to the same moment.
@Observable
final class RefreshSignal {
    struct Key: Hashable {
        let dataVersion: Int
        /// The moment derived values refer to.
        let now: Date
    }

    private(set) var key: Key

    /// When the timer fires next; `nil` before ``start()``.
    @ObservationIgnored private(set) var scheduledRefresh: Date?

    @ObservationIgnored private let clock: () -> Date
    @ObservationIgnored private let nextChange: (Date) throws -> Date
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var observations: [NSObjectProtocol] = []

    /// Fire this long after a boundary, so a task due at the boundary already counts as overdue.
    static let margin: TimeInterval = 1

    private static let logger = Logger(subsystem: SharedConfiguration.logSubsystem, category: "refresh")

    /// - Parameters:
    ///   - clock: The current time.
    ///   - nextChange: The next moment after a date at which derived values change by themselves.
    init(clock: @escaping () -> Date, nextChange: @escaping (Date) throws -> Date) {
        self.clock = clock
        self.nextChange = nextChange
        key = Key(dataVersion: 0, now: clock())
    }

    /// Starts following the time. Called once at launch.
    func start() {
        guard observations.isEmpty else { return }
        let names: [Notification.Name] = [.NSCalendarDayChanged, .NSSystemClockDidChange, .NSSystemTimeZoneDidChange]
        observations = names.map { name in
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.timeDidPass() }
            }
        }
        timeDidPass()
    }

    func dataDidChange() {
        key = Key(dataVersion: key.dataVersion + 1, now: clock())
        reschedule()
    }

    /// Recomputes time-dependent values, e.g. when the app becomes active again.
    func timeDidPass() {
        key = Key(dataVersion: key.dataVersion, now: clock())
        reschedule()
    }

    /// Schedules the timer for the next boundary. A data change may bring a nearer due date, so
    /// this runs after every change, but only once ``start()`` was called.
    private func reschedule() {
        guard !observations.isEmpty else { return }
        let boundary: Date
        do {
            boundary = try nextChange(key.now)
        } catch {
            Self.logger.error("Computing the next refresh failed")
            return
        }
        let fireDate = boundary.addingTimeInterval(Self.margin)
        guard fireDate != scheduledRefresh else { return }
        timer?.invalidate()
        let timer = Timer(fire: fireDate, interval: 0, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.timeDidPass() }
        }
        timer.tolerance = Self.margin
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        scheduledRefresh = fireDate
    }
}
