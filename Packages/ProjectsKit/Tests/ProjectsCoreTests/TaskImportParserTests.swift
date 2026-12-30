import Foundation
import Testing
@testable import ProjectsCore

@Suite("CSV import")
struct TaskImportParserTests {
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return calendar
    }()

    private let parser = TaskImportParser(
        now: calendar.date(from: DateComponents(year: 2026, month: 10, day: 14, hour: 10))!,
        calendar: calendar
    )

    private func data(_ text: String) -> Data { Data(text.utf8) }

    @Test("CSV fields with quotes, delimiters and line breaks")
    func reader() throws {
        let rows = try CSVReader.rows(from: "\u{FEFF}a,\"b, \"\"quoted\"\"\",\"line\r\nbreak\"\r\n\r\nc,,\n")
        #expect(rows == [["a", "b, \"quoted\"", "line\r\nbreak"], ["c", "", ""]])
    }

    @Test("Semicolons as German Excel writes them")
    func semicolons() throws {
        #expect(try CSVReader.rows(from: "Titel;Priorität\n\"A; B\";Hoch") == [["Titel", "Priorität"], ["A; B", "Hoch"]])
    }

    @Test("An unclosed quote is reported")
    func unclosedQuote() {
        #expect(throws: ProjectsError.importUnreadable) { try CSVReader.rows(from: "a,\"b") }
    }

    @Test("The CSV export of Projects in German is read back")
    func projectsExport() throws {
        let csv = """
        Titel,Status,Priorität,Workspace,Projekt,Labels,Fälligkeitsdatum,Erledigt am,Geschätzte Stunden,Unteraufgaben,Beteiligte,Offene Fragen
        Angebot,Erledigt,Hoch,Arbeit,Web,"Kunde, Bug",2026-10-20T15:00:00Z,2026-10-19T10:00:00Z,,1/3,"Anna, Jonas",
        Notiz,Offen,Niedrig,Arbeit,Web,,,,,,,
        """
        let result = try parser.parse(data(csv))

        #expect(result.format == .table)
        #expect(result.tasks.count == 2)
        let first = try #require(result.tasks.first)
        #expect(first.title == "Angebot")
        #expect(first.isCompleted)
        #expect(first.priority == .high)
        #expect(first.labelNames == ["Kunde", "Bug"])
        #expect(first.personNames == ["Anna", "Jonas"])
        #expect(first.subtaskTitles.isEmpty, "The export writes a count, not subtask titles")
        #expect(first.dueDate == ISO8601DateFormatter().date(from: "2026-10-20T15:00:00Z"))
        #expect(result.tasks[1].priority == .low)
        #expect(!result.tasks[1].isCompleted)
    }

    @Test("Other CSV files are read by their column names; rows without a title are skipped")
    func genericTable() throws {
        let csv = """
        Name,Notes,Due,Tags,Done
        Pay rent,Before the 1st,24.10.2026,home,yes
        ,orphan,,,
        Call Anna,,tomorrow,,
        """
        let result = try parser.parse(data(csv))

        #expect(result.tasks.map(\.title) == ["Pay rent", "Call Anna"])
        #expect(result.skippedRows == 1)
        #expect(result.tasks[0].details == "Before the 1st")
        #expect(result.tasks[0].isCompleted)
        #expect(result.tasks[0].labelNames == ["home"])
        #expect(result.tasks[0].dueDate == Self.calendar.date(from: DateComponents(year: 2026, month: 10, day: 24, hour: DueDateDefaults.hour)))
        #expect(result.tasks[1].dueDate == Self.calendar.date(from: DateComponents(year: 2026, month: 10, day: 15, hour: DueDateDefaults.hour)))
    }

    @Test("A file without a title column is rejected")
    func missingTitle() {
        #expect(throws: ProjectsError.importMissingTitleColumn) { try parser.parse(data("Foo,Bar\n1,2")) }
    }

    @Test("Todoist exports: tasks, subtasks, comments, labels and priorities")
    func todoist() throws {
        let csv = """
        TYPE,CONTENT,DESCRIPTION,PRIORITY,INDENT,AUTHOR,RESPONSIBLE,DATE,DATE_LANG,TIMEZONE
        section,Backlog,,,,,,,,
        task,Write report @work @urgent,Quarterly,1,1,Me,,2026-10-20,en,Europe/Berlin
        task,Collect numbers,,4,2,Me,,,en,Europe/Berlin
        note,Ask finance first,,,,Me,,,,
        task,Buy milk,,4,1,Me,,,en,Europe/Berlin
        """
        let result = try parser.parse(data(csv))

        #expect(result.format == .todoist)
        #expect(result.tasks.map(\.title) == ["Write report", "Buy milk"])
        let report = result.tasks[0]
        #expect(report.labelNames == ["work", "urgent"])
        #expect(report.priority == .urgent)
        #expect(report.details == "Quarterly")
        #expect(report.subtaskTitles == ["Collect numbers"])
        #expect(report.comments == ["Ask finance first"])
        #expect(report.dueDate == Self.calendar.date(from: DateComponents(year: 2026, month: 10, day: 20, hour: DueDateDefaults.hour)))
        #expect(result.tasks[1].priority == .low)
    }
}
