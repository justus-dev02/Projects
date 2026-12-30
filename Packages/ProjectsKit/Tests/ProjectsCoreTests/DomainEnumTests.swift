import Foundation
import Testing
@testable import ProjectsCore

@Suite("Domain enums")
struct DomainEnumTests {
    // MARK: Stable persisted values

    @Test("Persisted raw values never change")
    func rawValuesAreStable() {
        #expect(TaskPriority.allCases.map(\.rawValue) == [0, 1, 2, 3])
        #expect(TaskStatus.allCases.map(\.rawValue) == ["todo", "inProgress", "review", "done"])
        #expect(ProjectStatus.allCases.map(\.rawValue) == ["active", "onHold", "completed"])
        #expect(CustomFieldType.allCases.map(\.rawValue) == ["text", "number", "date", "checkbox", "choice", "url"])
        #expect(TemplateCategory.allCases.count == 7)
        #expect(ActivityKind.allCases.count == 11)
    }

    @Test("Unknown raw values do not decode")
    func unknownRawValues() {
        #expect(TaskPriority(rawValue: 9) == nil)
        #expect(TaskPriority(rawValue: -1) == nil)
        #expect(TaskStatus(rawValue: "archived") == nil)
        #expect(ProjectStatus(rawValue: "") == nil)
        #expect(CustomFieldType(rawValue: "TEXT") == nil)
        #expect(TemplateCategory(rawValue: "other") == nil)
    }

    @Test("Every enum survives a JSON round trip")
    func codableRoundTrips() throws {
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()
        for value in TaskPriority.allCases {
            #expect(try decoder.decode(TaskPriority.self, from: encoder.encode(value)) == value)
        }
        for value in ProjectStatus.allCases {
            #expect(try decoder.decode(ProjectStatus.self, from: encoder.encode(value)) == value)
        }
        for value in TemplateCategory.allCases {
            #expect(try decoder.decode(TemplateCategory.self, from: encoder.encode(value)) == value)
        }
        for value in CustomFieldType.allCases {
            #expect(try decoder.decode(CustomFieldType.self, from: encoder.encode(value)) == value)
        }
        for value in ActivityKind.allCases {
            #expect(try decoder.decode(ActivityKind.self, from: encoder.encode(value)) == value)
        }
        #expect(throws: DecodingError.self) {
            try decoder.decode(TaskPriority.self, from: Data("7".utf8))
        }
    }

    // MARK: Presentation

    @Test("Titles and symbols are present and distinct", arguments: [
        ("priority", TaskPriority.allCases.map(\.title), TaskPriority.allCases.map(\.symbolName)),
        ("status", TaskStatus.allCases.map(\.title), TaskStatus.allCases.map(\.symbolName)),
        ("project status", ProjectStatus.allCases.map(\.title), ProjectStatus.allCases.map(\.symbolName)),
        ("field type", CustomFieldType.allCases.map(\.title), CustomFieldType.allCases.map(\.symbolName)),
        ("category", TemplateCategory.allCases.map(\.title), TemplateCategory.allCases.map(\.symbolName)),
        ("activity", ActivityKind.allCases.map(\.symbolName), ActivityKind.allCases.map(\.symbolName)),
    ])
    func presentation(name: String, titles: [String], symbols: [String]) {
        #expect(titles.allSatisfy { !$0.isEmpty }, "\(name) has an empty title")
        #expect(Set(titles).count == titles.count, "\(name) titles must differ, or VoiceOver users cannot tell them apart")
        #expect(symbols.allSatisfy { !$0.isEmpty })
        #expect(Set(symbols).count == symbols.count, "\(name) symbols must differ")
    }

    @Test("Identifiers equal the raw value")
    func identifiers() {
        #expect(TaskPriority.high.id == 2)
        #expect(TaskStatus.review.id == "review")
        #expect(ProjectStatus.onHold.id == "onHold")
        #expect(CustomFieldType.url.id == "url")
        #expect(TemplateCategory.bug.id == "bug")
        #expect(RecurrenceRule.Frequency.monthly.id == "monthly")
        #expect(DueFilter.today.id == "today")
        #expect(TaskSortOption.title.id == "title")
    }

    // MARK: Behaviour

    @Test("Priorities order from low to urgent")
    func priorityOrdering() {
        #expect(TaskPriority.low < .medium)
        #expect(TaskPriority.medium < .high)
        #expect(TaskPriority.high < .urgent)
        #expect(!(TaskPriority.urgent < .low))
        #expect(TaskPriority.allCases.sorted(by: >) == [.urgent, .high, .medium, .low])
        #expect(TaskPriority.allCases.max() == .urgent)
    }

    @Test("Only done counts as completed")
    func completion() {
        #expect(TaskStatus.allCases.filter(\.isCompleted) == [.done])
    }

    @Test("Only the choice type needs options")
    func optionsRequirement() {
        #expect(CustomFieldType.allCases.filter(\.requiresOptions) == [.choice])
    }

    // MARK: Activity messages

    @Test("Activity messages use the stored detail")
    func activityMessages() {
        let status = ActivityKind.statusChanged.message(detail: TaskStatus.review.rawValue)
        #expect(status.contains(TaskStatus.review.title))
        let priority = ActivityKind.priorityChanged.message(detail: "3")
        #expect(priority.contains(TaskPriority.urgent.title))
        #expect(ActivityKind.moved.message(detail: "Doing").contains("Doing"))
        #expect(ActivityKind.attachmentAdded.message(detail: "plan.pdf").contains("plan.pdf"))
        let date = CustomFieldCodec.encode(date: Date(timeIntervalSince1970: 1_800_000_000))
        let set = ActivityKind.dueDateChanged.message(detail: date)
        let removed = ActivityKind.dueDateChanged.message(detail: nil)
        #expect(set != removed)
    }

    @Test("Damaged or missing details fall back to a dash instead of failing")
    func activityFallbacks() {
        #expect(ActivityKind.statusChanged.message(detail: "garbage").contains("–"))
        #expect(ActivityKind.statusChanged.message(detail: nil).contains("–"))
        #expect(ActivityKind.priorityChanged.message(detail: "abc").contains("–"))
        #expect(ActivityKind.priorityChanged.message(detail: "99").contains("–"))
        #expect(ActivityKind.moved.message(detail: nil).contains("–"))
        #expect(ActivityKind.attachmentAdded.message(detail: nil).contains("–"))
        #expect(ActivityKind.dueDateChanged.message(detail: "not a date") == ActivityKind.dueDateChanged.message(detail: nil))
    }

    @Test("Every kind has a message without detail", arguments: ActivityKind.allCases)
    func everyKindHasAMessage(kind: ActivityKind) {
        #expect(!kind.message(detail: nil).isEmpty)
    }

    // MARK: Colors

    @Test("The palette has distinct, well-formed, named colors")
    func palette() {
        let all = ColorPalette.all
        #expect(all.count == 10)
        #expect(Set(all.map(\.hex)).count == all.count)
        #expect(Set(all.map(\.name)).count == all.count)
        for color in all {
            #expect(color.hex.count == 7 && color.hex.hasPrefix("#"), "\(color.hex) is not #RRGGBB")
            #expect(color.hex.dropFirst().allSatisfy { $0.isHexDigit })
            #expect(color.id == color.hex)
            #expect(!color.name.isEmpty)
        }
    }

    @Test("Color names resolve case-insensitively and fall back to the hex string")
    func paletteNames() {
        #expect(ColorPalette.name(for: ColorPalette.red) == ColorPalette.all.first { $0.hex == ColorPalette.red }?.name)
        #expect(ColorPalette.name(for: ColorPalette.red.lowercased()) == ColorPalette.name(for: ColorPalette.red))
        #expect(ColorPalette.name(for: "#123456") == "#123456")
        #expect(ColorPalette.name(for: "") == "")
    }

    @Test("Symbols are unique")
    func symbols() {
        #expect(Set(ColorPalette.symbols).count == ColorPalette.symbols.count)
        #expect(ColorPalette.symbols.allSatisfy { !$0.isEmpty })
    }
}

@Suite("Filter presentation and ranges")
struct FilterPresentationTests {
    let calendar = TestCalendars.germany
    var now: Date { calendar.date(2026, 3, 14, 15) }

    @Test("Date ranges are half-open and anchored at the start of today")
    func ranges() throws {
        #expect(DueFilter.any.dateRange(now: now, calendar: calendar) == nil)
        #expect(DueFilter.noDueDate.dateRange(now: now, calendar: calendar) == nil)

        let today = try #require(DueFilter.today.dateRange(now: now, calendar: calendar))
        #expect(today.lowerBound == calendar.date(2026, 3, 14, 0))
        #expect(today.upperBound == calendar.date(2026, 3, 15, 0))
        #expect(today.contains(calendar.date(2026, 3, 14, 23, 59)))
        #expect(!today.contains(calendar.date(2026, 3, 15, 0)), "Midnight belongs to tomorrow")

        let week = try #require(DueFilter.next7Days.dateRange(now: now, calendar: calendar))
        #expect(week.upperBound == calendar.date(2026, 3, 21, 0))
        #expect(week.contains(calendar.date(2026, 3, 20, 23)))
        #expect(!week.contains(calendar.date(2026, 3, 21, 0)))

        let overdue = try #require(DueFilter.overdue.dateRange(now: now, calendar: calendar))
        #expect(overdue.contains(calendar.date(2026, 3, 14, 14)))
        #expect(!overdue.contains(now), "Due right now is not overdue yet")
    }

    @Test("Ranges across a daylight saving change still span whole calendar days")
    func daylightSaving() throws {
        let now = calendar.date(2026, 3, 28, 10)
        let range = try #require(DueFilter.next7Days.dateRange(now: now, calendar: calendar))
        #expect(range.upperBound == calendar.date(2026, 4, 4, 0))
    }

    @Test("Titles are distinct")
    func titles() {
        #expect(Set(DueFilter.allCases.map(\.title)).count == DueFilter.allCases.count)
        #expect(Set(TaskSortOption.allCases.map(\.title)).count == TaskSortOption.allCases.count)
        #expect(Set(RecurrenceRule.Frequency.allCases.map(\.title)).count == 4)
    }

    @Test("Search also finds related texts such as comments")
    func relatedSearchTexts() {
        struct Searchable: TaskFilterable {
            var title = "Plain"
            var details = ""
            var status = TaskStatus.todo
            var priority = TaskPriority.medium
            var dueDate: Date?
            var labelIDs = Set<UUID>()
            var relatedSearchTexts = ["Comment from Grace"]
        }
        let filter = TaskFilter(searchText: "grace")
        #expect(filter.matches(Searchable(), now: now, calendar: calendar))
        #expect(!TaskFilter(searchText: "ada").matches(Searchable(), now: now, calendar: calendar))
        // The default implementation contributes nothing.
        #expect(FakeTask(title: "x").relatedSearchTexts.isEmpty)
    }

    @Test("A completed task is never overdue, an open one is")
    func overdueExcludesCompleted() {
        let past = calendar.date(2026, 3, 1)
        let filter = TaskFilter(due: .overdue)
        #expect(filter.matches(FakeTask(title: "open", dueDate: past), now: now, calendar: calendar))
        #expect(!filter.matches(FakeTask(title: "done", status: .done, dueDate: past), now: now, calendar: calendar))
        #expect(!filter.matches(FakeTask(title: "undated"), now: now, calendar: calendar))
    }

    @Test("Criteria count each active group once")
    func criteriaCount() {
        let filter = TaskFilter(statuses: [.todo, .done], priorities: [.low], labelIDs: [UUID()], due: .today, includeCompleted: false)
        #expect(filter.activeCriteriaCount == 5)
        #expect(!filter.isDefault)
        #expect(TaskFilter(searchText: "x").isDefault)
    }
}

@Suite("Errors")
struct ProjectsErrorTests {
    static let all: [ProjectsError] = [
        .emptyField(.taskTitle), .fieldTooLong(.comment, maxLength: 10), .notFound(.workspace),
        .cannotDeleteLastColumn, .selfDependency, .dependencyCycle, .dependencyAcrossProjects,
        .taskBlocked(taskTitle: "Ship", blockerTitles: ["Build", "Test"]),
        .invalidCustomFieldValue(fieldName: "Stage"), .requiredCustomFieldMissing(fieldName: "Stage"),
        .customFieldNeedsOptions, .attachmentTooLarge(maxBytes: 5_000_000), .restoreTargetMissing(taskTitle: "Old"),
        .unsupportedBackupVersion(9), .importUnreadable, .importMissingTitleColumn, .remindersAccessDenied,
        .corruptBackup, .wrongBackupPassword, .deviceAuthenticationUnavailable, .persistenceFailed, .storeUnavailable,
    ]

    @Test("Every error explains itself", arguments: all)
    func descriptions(error: ProjectsError) {
        #expect(error.errorDescription?.isEmpty == false)
    }

    @Test("Errors the user can act on carry a recovery suggestion")
    func recovery() {
        let withSuggestion: [ProjectsError] = [
            .persistenceFailed, .taskBlocked(taskTitle: "a", blockerTitles: ["b"]), .unsupportedBackupVersion(2),
            .importUnreadable, .importMissingTitleColumn, .remindersAccessDenied, .restoreTargetMissing(taskTitle: "a"),
            .storeUnavailable,
        ]
        for error in withSuggestion {
            #expect(error.recoverySuggestion?.isEmpty == false, "\(error) should say what to do")
        }
        #expect(ProjectsError.dependencyCycle.recoverySuggestion == nil)
    }

    @Test("Messages mention what they are about")
    func messagesNameTheSubject() {
        #expect(ProjectsError.taskBlocked(taskTitle: "Ship", blockerTitles: ["Build", "Test"]).errorDescription?.contains("Ship") == true)
        #expect(ProjectsError.taskBlocked(taskTitle: "Ship", blockerTitles: ["Build", "Test"]).errorDescription?.contains("Build") == true)
        #expect(ProjectsError.invalidCustomFieldValue(fieldName: "Stage").errorDescription?.contains("Stage") == true)
        #expect(ProjectsError.fieldTooLong(.comment, maxLength: 10).errorDescription?.contains("10") == true)
        #expect(ProjectsError.unsupportedBackupVersion(9).errorDescription?.contains("9") == true)
        #expect(ProjectsError.emptyField(.projectName).errorDescription != ProjectsError.emptyField(.taskTitle).errorDescription)
    }

    @Test("Field and entity names are distinct and non-empty")
    func fieldNames() {
        let fields: [ProjectsError.Field] = [
            .workspaceName, .workspaceDescription, .projectName, .projectDescription, .taskTitle, .taskNotes, .columnName,
            .labelName, .templateName, .filterName, .customFieldName, .subtaskTitle, .comment, .personName, .question,
        ]
        #expect(Set(fields.map(\.title)).count == fields.count)
        let entities: [ProjectsError.Entity] = [.workspace, .project, .task, .column, .template]
        #expect(Set(entities.map(\.title)).count == entities.count)
        #expect(ProjectsError.persistenceFailed == .persistenceFailed)
        #expect(ProjectsError.fieldTooLong(.comment, maxLength: 1) != .fieldTooLong(.comment, maxLength: 2))
    }
}

@Suite("Trash policy and recurrence edges")
struct PolicyEdgeTests {
    let calendar = TestCalendars.germany

    @Test("Entries expire after 30 days")
    func expiry() {
        let deleted = calendar.date(2026, 3, 1, 10)
        #expect(TrashPolicy.expiryDate(deletedAt: deleted, calendar: calendar) == calendar.date(2026, 3, 31, 10))
        #expect(TrashPolicy.expiryCutoff(now: calendar.date(2026, 3, 31, 10), calendar: calendar) == deleted)
    }

    @Test("Days remaining count whole days and never go negative", arguments: [
        (0, 30), (1, 29), (29, 1), (30, 0), (31, 0), (400, 0),
    ])
    func daysRemaining(elapsed: Int, expected: Int) {
        let deleted = calendar.date(2026, 3, 1, 22)
        let now = calendar.date(byAdding: .day, value: elapsed, to: deleted) ?? deleted
        #expect(TrashPolicy.daysRemaining(deletedAt: deleted, now: now, calendar: calendar) == expected)
    }

    @Test("A recurrence that ends exactly on the next date still produces it")
    func endDateIsInclusive() {
        let start = calendar.date(2026, 3, 1)
        let rule = RecurrenceRule(frequency: .daily, endDate: calendar.date(2026, 3, 2))
        #expect(rule.nextOccurrence(after: start, calendar: calendar) == calendar.date(2026, 3, 2))
        #expect(rule.nextOccurrence(after: calendar.date(2026, 3, 2), calendar: calendar) == nil)
    }

    @Test("Leap years and year ends")
    func calendarEdges() {
        let yearly = RecurrenceRule(frequency: .yearly)
        #expect(yearly.nextOccurrence(after: calendar.date(2024, 2, 29), calendar: calendar) == calendar.date(2025, 2, 28))
        let monthly = RecurrenceRule(frequency: .monthly)
        #expect(monthly.nextOccurrence(after: calendar.date(2026, 12, 31), calendar: calendar) == calendar.date(2027, 1, 31))
    }

    @Test("Each frequency describes its interval")
    func descriptions() {
        for frequency in RecurrenceRule.Frequency.allCases {
            let text = RecurrenceRule(frequency: frequency, interval: 3).localizedDescription
            #expect(text.contains("3"), "\(frequency): \(text)")
        }
    }
}
