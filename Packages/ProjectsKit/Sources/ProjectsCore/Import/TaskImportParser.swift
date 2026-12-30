import Foundation

/// Turns CSV files into ``ImportedTask``s. Two layouts are recognized by their header:
///
/// - **Todoist** (`TYPE`, `CONTENT`, `PRIORITY`, `INDENT`, `DATE` …, the format of Todoist's
///   "Export as CSV"): rows of type `task` become tasks, indented tasks become subtasks of the task
///   above, `note` rows become comments. `@label` words in the content become labels. Todoist's
///   priority 1 is the highest.
/// - **Any other CSV with a header row**, including the CSV export of Projects in English or
///   German: columns are found by their names (title, notes, priority, due date, labels, people,
///   status or completed …, see ``ColumnNames``). Only a title column is required.
///
/// Values are read in English and German: priorities ("High", "Hoch", "1"–"4"), statuses
/// ("Done", "Erledigt"), dates (ISO 8601, "24.12.2026", or anything ``QuickAddParser`` reads).
public struct TaskImportParser: Sendable {
    public enum Format: Equatable, Sendable {
        case todoist
        case table
    }

    public struct Result: Equatable, Sendable {
        public var format: Format
        public var tasks: [ImportedTask]
        /// Rows without a title, which were left out.
        public var skippedRows: Int
    }

    public let now: Date
    public let calendar: Calendar

    public init(now: Date, calendar: Calendar) {
        self.now = now
        self.calendar = calendar
    }

    /// - Throws: ``ProjectsError/importUnreadable`` for data that is not CSV, and
    ///   ``ProjectsError/importMissingTitleColumn`` when no column holds a title.
    public func parse(_ data: Data) throws -> Result {
        let rows = try CSVReader.rows(from: data)
        guard let header = rows.first else { throw ProjectsError.importMissingTitleColumn }
        let names = header.map(Self.key)
        let body = Array(rows.dropFirst())
        if names.contains("type"), names.contains("content") {
            return todoist(body, header: names)
        }
        return try table(body, header: names)
    }

    // MARK: Todoist

    private func todoist(_ rows: [[String]], header: [String]) -> Result {
        let column = Columns(header)
        var tasks: [ImportedTask] = []
        var skipped = 0
        for row in rows {
            let type = Self.key(column.value("type", in: row))
            let content = column.value("content", in: row).trimmingCharacters(in: .whitespacesAndNewlines)
            switch type {
            case "task":
                let indent = Int(column.value("indent", in: row)) ?? 1
                let (title, labels) = Self.splitTodoistLabels(content)
                guard !title.isEmpty else {
                    skipped += 1
                    continue
                }
                if indent > 1, !tasks.isEmpty {
                    tasks[tasks.count - 1].subtaskTitles.append(title)
                    continue
                }
                tasks.append(ImportedTask(
                    title: title,
                    details: column.value("description", in: row),
                    priority: Self.todoistPriority(column.value("priority", in: row)),
                    dueDate: date(from: column.value("date", in: row)),
                    labelNames: labels,
                    personNames: Self.list(column.value("responsible", in: row))
                ))
            case "note" where !tasks.isEmpty && !content.isEmpty:
                tasks[tasks.count - 1].comments.append(content)
            default:
                continue // sections, metadata and empty rows
            }
        }
        return Result(format: .todoist, tasks: tasks, skippedRows: skipped)
    }

    /// "Buy milk @errands @home" → ("Buy milk", ["errands", "home"]).
    static func splitTodoistLabels(_ content: String) -> (String, [String]) {
        var labels: [String] = []
        var words: [String] = []
        for word in content.split(whereSeparator: \.isWhitespace) {
            if word.hasPrefix("@"), word.count > 1 {
                labels.append(String(word.dropFirst()))
            } else {
                words.append(String(word))
            }
        }
        return (words.joined(separator: " "), labels)
    }

    /// Todoist: 1 is the highest priority (p1), 4 the default.
    private static func todoistPriority(_ value: String) -> TaskPriority {
        switch Int(value.trimmingCharacters(in: .whitespaces)) {
        case 1: .urgent
        case 2: .high
        case 3: .medium
        default: .low
        }
    }

    // MARK: Tables

    /// Header names, in lowercase, that each field is read from (English, German, and the names
    /// other apps use).
    enum ColumnNames {
        static let title = ["title", "titel", "name", "task", "aufgabe", "content", "subject", "betreff"]
        static let details = ["notes", "notizen", "description", "beschreibung", "details", "body"]
        static let priority = ["priority", "priorität", "prioritaet"]
        static let dueDate = ["due date", "due", "fälligkeitsdatum", "fällig", "faellig", "deadline", "date", "datum"]
        static let labels = ["labels", "label", "tags", "tag", "schlagwörter"]
        static let people = ["people", "beteiligte", "assignee", "responsible", "verantwortlich"]
        static let status = ["status"]
        static let completed = ["completed", "done", "erledigt", "completed at", "erledigt am", "is completed"]
        static let subtasks = ["subtasks", "unteraufgaben", "checklist"]
    }

    private func table(_ rows: [[String]], header: [String]) throws -> Result {
        let column = Columns(header)
        guard let titleIndex = column.index(of: ColumnNames.title) else {
            throw ProjectsError.importMissingTitleColumn
        }
        var tasks: [ImportedTask] = []
        var skipped = 0
        for row in rows {
            let title = titleIndex < row.count ? row[titleIndex].trimmingCharacters(in: .whitespacesAndNewlines) : ""
            guard !title.isEmpty else {
                skipped += 1
                continue
            }
            let status = column.value(of: ColumnNames.status, in: row)
            let completed = column.value(of: ColumnNames.completed, in: row)
            tasks.append(ImportedTask(
                title: title,
                details: column.value(of: ColumnNames.details, in: row),
                priority: Self.priority(column.value(of: ColumnNames.priority, in: row)),
                dueDate: date(from: column.value(of: ColumnNames.dueDate, in: row)),
                isCompleted: Self.isDone(status: status, completed: completed),
                labelNames: Self.list(column.value(of: ColumnNames.labels, in: row)),
                personNames: Self.list(column.value(of: ColumnNames.people, in: row)),
                // The export of Projects writes a count ("1/3"), not titles; only text is taken.
                subtaskTitles: Self.list(column.value(of: ColumnNames.subtasks, in: row)).filter { $0.wholeMatch(of: #/\d+/\d+/#) == nil }
            ))
        }
        return Result(format: .table, tasks: tasks, skippedRows: skipped)
    }

    private static let priorityWords: [String: TaskPriority] = [
        "urgent": .urgent, "dringend": .urgent, "1": .urgent, "!1": .urgent,
        "high": .high, "hoch": .high, "2": .high, "!2": .high,
        "medium": .medium, "mittel": .medium, "normal": .medium, "3": .medium, "!3": .medium,
        "low": .low, "niedrig": .low, "4": .low, "!4": .low, "none": .low, "keine": .low,
    ]

    static func priority(_ value: String) -> TaskPriority {
        priorityWords[key(value)] ?? .medium
    }

    private static let doneWords: Set<String> = ["done", "erledigt", "completed", "abgeschlossen", "true", "yes", "ja", "x", "1"]

    /// Done when the status says so, or a "completed" column holds a yes or a date.
    static func isDone(status: String, completed: String) -> Bool {
        if doneWords.contains(key(status)) { return true }
        let completed = key(completed)
        return doneWords.contains(completed) || completed.first?.isNumber == true && completed.count > 1
    }

    // MARK: Values

    func date(from value: String) -> Date? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let date = try? Date(trimmed, strategy: .iso8601) { return date }
        if let day = try? Date(trimmed, strategy: Date.ISO8601FormatStyle().year().month().day()) {
            return DueDateDefaults.endOfWorkday(on: calendar.startOfDay(for: day), calendar: calendar)
        }
        return QuickAddParser(now: now, calendar: calendar).parse(trimmed).dueDate
    }

    /// "a, b; c" → ["a", "b", "c"].
    static func list(_ value: String) -> [String] {
        value.split(whereSeparator: { $0 == "," || $0 == ";" })
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    static func key(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// Finds fields by header name.
    private struct Columns {
        let header: [String]

        init(_ header: [String]) {
            self.header = header
        }

        func index(of names: [String]) -> Int? {
            for name in names {
                if let index = header.firstIndex(of: name) { return index }
            }
            return nil
        }

        func value(_ name: String, in row: [String]) -> String {
            value(of: [name], in: row)
        }

        func value(of names: [String], in row: [String]) -> String {
            guard let index = index(of: names), index < row.count else { return "" }
            return row[index]
        }
    }
}
