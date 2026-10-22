import Foundation
import Testing
@testable import ProjectsCore

@Suite("QuickAddParser")
struct QuickAddParserTests {
    /// Wednesday, 14 October 2026, 10:00 in Berlin; weeks start on Monday.
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        calendar.firstWeekday = 2
        return calendar
    }()

    private static let now = calendar.date(from: DateComponents(year: 2026, month: 10, day: 14, hour: 10))!

    private func parse(_ text: String, projects: [String] = ["Website Relaunch", "Privat"], labels: [String] = ["Bug", "Kunde"]) -> QuickAddResult {
        QuickAddParser(now: Self.now, calendar: Self.calendar, projectNames: projects, labelNames: labels).parse(text)
    }

    private func date(_ month: Int, _ day: Int, _ hour: Int = DueDateDefaults.hour, _ minute: Int = 0, year: Int = 2026) -> Date {
        Self.calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    @Test("Plain text stays the title")
    func plainText() {
        let result = parse("Call 3 customers about the invoice")
        #expect(result.title == "Call 3 customers about the invoice")
        #expect(result.dueDate == nil && result.priority == nil && result.tokens.isEmpty)
    }

    @Test("Relative days and weekdays", arguments: [
        ("Zahnarzt heute", 10, 14),
        ("Zahnarzt morgen", 10, 15),
        ("Zahnarzt übermorgen", 10, 16),
        ("Dentist tomorrow", 10, 15),
        ("Zahnarzt Freitag", 10, 16),
        ("Zahnarzt am Mittwoch", 10, 21),
        ("Dentist next monday", 10, 19),
        ("Zahnarzt nächste Woche", 10, 19),
        ("Zahnarzt in 3 Tagen", 10, 17),
        ("Dentist in 2 weeks", 10, 28),
    ])
    func days(text: String, month: Int, day: Int) {
        let result = parse(text)
        #expect(result.dueDate == date(month, day), "\(text)")
        #expect(result.title == (text.hasPrefix("Dentist") ? "Dentist" : "Zahnarzt"))
    }

    @Test("Explicit dates", arguments: [
        ("Steuer 24.12.", 2026, 12, 24),
        ("Steuer 24.12", 2026, 12, 24),
        ("Steuer 3.1.2027", 2027, 1, 3),
        ("Steuer 2026-11-02", 2026, 11, 2),
        ("Steuer 1.3.", 2027, 3, 1),
    ])
    func explicitDates(text: String, year: Int, month: Int, day: Int) {
        #expect(parse(text).dueDate == date(month, day, year: year), "A day that has passed this year means next year")
        #expect(parse(text).title == "Steuer")
    }

    @Test("Invalid dates stay in the title")
    func invalidDates() {
        let result = parse("Report 31.02.")
        #expect(result.dueDate == nil)
        #expect(result.title == "Report 31.02.")
    }

    @Test("Times with a day, and alone", arguments: [
        ("Meeting morgen 9 Uhr", 10, 15, 9, 0),
        ("Meeting morgen um 14:30", 10, 15, 14, 30),
        ("Meeting tomorrow at 9am", 10, 15, 9, 0),
        ("Meeting Freitag 2 pm", 10, 16, 14, 0),
        ("Meeting 14h", 10, 14, 14, 0),
        ("Meeting 9 Uhr", 10, 15, 9, 0),
    ])
    func times(text: String, month: Int, day: Int, hour: Int, minute: Int) {
        let result = parse(text)
        #expect(result.dueDate == date(month, day, hour, minute), "\(text)")
        #expect(result.title == "Meeting")
    }

    @Test("Priorities", arguments: [
        ("Fix !1", TaskPriority.urgent), ("Fix !hoch", .high), ("Fix !high", .high),
        ("Fix !3", .medium), ("Fix !niedrig", .low), ("Fix !LOW", .low),
    ])
    func priorities(text: String, priority: TaskPriority) {
        let result = parse(text)
        #expect(result.priority == priority)
        #expect(result.title == "Fix")
    }

    @Test("Known labels and projects are recognized and spelled as stored")
    func labelsAndProjects() {
        let result = parse("Login prüfen #bug #kunde @websiterelaunch morgen")
        #expect(result.title == "Login prüfen")
        #expect(result.labelNames == ["Bug", "Kunde"])
        #expect(result.projectName == "Website Relaunch")
        #expect(result.tokens.map(\.kind) == [.dueDate, .label, .label, .project])
        #expect(parse("Einkaufen @pri").projectName == "Privat", "A unique beginning is enough")
    }

    @Test("Unknown labels and projects stay in the title")
    func unknownTags() {
        let result = parse("Ticket #unbekannt @nirgends !wichtig")
        #expect(result.title == "Ticket #unbekannt @nirgends !wichtig")
        #expect(result.labelNames.isEmpty && result.projectName == nil && result.priority == nil)
    }

    @Test("Only the first date counts; later ones stay in the title")
    func firstDateWins() {
        let result = parse("Bericht morgen statt heute")
        #expect(result.dueDate == date(10, 15))
        #expect(result.title == "Bericht statt heute")
    }

    @Test("Punctuation after a date word is ignored")
    func punctuation() {
        let result = parse("Anruf morgen, wegen Angebot")
        #expect(result.dueDate == date(10, 15))
        #expect(result.title == "Anruf wegen Angebot")
    }
}
