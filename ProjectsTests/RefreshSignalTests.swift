import Foundation
import Testing
@testable import Projects

@Suite("RefreshSignal")
struct RefreshSignalTests {
    /// A clock the test moves by hand.
    private final class TestClock {
        var now = Date(timeIntervalSinceReferenceDate: 800_000_000)
    }

    @Test func dataChangesProduceANewKey() {
        let clock = TestClock()
        let signal = RefreshSignal(clock: { clock.now }, nextChange: { $0.addingTimeInterval(3600) })
        let before = signal.key

        signal.dataDidChange()

        #expect(signal.key.dataVersion == before.dataVersion + 1)
        #expect(signal.key != before)
    }

    @Test("Passing time changes the reference time but not the data version")
    func timePassing() {
        let clock = TestClock()
        let signal = RefreshSignal(clock: { clock.now }, nextChange: { $0.addingTimeInterval(3600) })
        let before = signal.key
        clock.now += 60

        signal.timeDidPass()

        #expect(signal.key.dataVersion == before.dataVersion)
        #expect(signal.key.now == clock.now)
    }

    @Test("After start, a refresh is scheduled for the next boundary and follows data changes")
    func schedulesTheNextBoundary() {
        let clock = TestClock()
        var boundary = clock.now.addingTimeInterval(7200)
        let signal = RefreshSignal(clock: { clock.now }, nextChange: { _ in boundary })
        #expect(signal.scheduledRefresh == nil, "Nothing is scheduled before start")

        signal.start()
        #expect(signal.scheduledRefresh == boundary.addingTimeInterval(RefreshSignal.margin))

        boundary = clock.now.addingTimeInterval(600)
        signal.dataDidChange()
        #expect(signal.scheduledRefresh == boundary.addingTimeInterval(RefreshSignal.margin), "A nearer due date moves the refresh")
    }
}
