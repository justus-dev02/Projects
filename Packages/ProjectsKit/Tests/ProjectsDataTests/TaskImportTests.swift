import Foundation
import SwiftData
import Testing
import ProjectsCore
@testable import ProjectsData

@Suite("Task import")
struct TaskImportTests {
    @Test("Imported tasks get their fields, labels, subtasks and comments")
    func importsEverything() throws {
        let stack = try TestStack()
        let (workspace, project) = try stack.makeProject()
        let existing = try stack.workspaces.createLabel(in: workspace, name: "Kunde", colorHex: "#000000")
        let tasks = [
            ImportedTask(
                title: "Angebot", details: "Notiz", priority: .urgent, dueDate: stack.date(dayOffset: 2),
                labelNames: ["kunde", "Neu"], personNames: ["Anna"], subtaskTitles: ["Entwurf"], comments: ["Bitte bis Freitag"]
            ),
            ImportedTask(title: "Erledigt", isCompleted: true),
            ImportedTask(title: "   "),
        ]

        let summary = try stack.tasks.importTasks(tasks, into: project)

        #expect(summary == TaskImportSummary(importedTasks: 2, createdLabels: 1))
        let offer = try #require(project.taskList.first { $0.title == "Angebot" })
        #expect(offer.priority == .urgent)
        #expect(offer.details == "Notiz")
        #expect(offer.dueDate == stack.date(dayOffset: 2))
        #expect(offer.labelIDs.contains(existing.id), "Existing labels are matched ignoring case")
        #expect(offer.sortedLabels.map(\.name).sorted() == ["Kunde", "Neu"])
        #expect(offer.personNames == ["Anna"])
        #expect(offer.sortedSubtasks.map(\.title) == ["Entwurf"])
        #expect(offer.sortedComments.map(\.text) == ["Bitte bis Freitag"])
        let done = try #require(project.taskList.first { $0.title == "Erledigt" })
        #expect(done.isCompleted && done.column?.status == .done)
        #expect(stack.observer.changedIDs.count == 2)
    }

    @Test("Too long values are shortened instead of stopping the import")
    func longValues() throws {
        let stack = try TestStack()
        let (_, project) = try stack.makeProject()
        let summary = try stack.tasks.importTasks([ImportedTask(title: String(repeating: "x", count: 500))], into: project)
        #expect(summary.shortenedTasks == 1)
        #expect(project.taskList.first?.title.count == TaskService.maxTitleLength)
    }

    @Test("Without creating labels, unknown label names are ignored")
    func noNewLabels() throws {
        let stack = try TestStack()
        let (workspace, project) = try stack.makeProject()
        let before = workspace.sortedLabels.count
        try stack.tasks.importTasks([ImportedTask(title: "T", labelNames: ["Unbekannt"])], into: project, createMissingLabels: false)
        #expect(workspace.sortedLabels.count == before)
    }

    @Test("A Todoist file goes all the way into a project")
    func endToEnd() throws {
        let stack = try TestStack()
        let (_, project) = try stack.makeProject()
        let csv = "TYPE,CONTENT,DESCRIPTION,PRIORITY,INDENT,DATE\ntask,Report @work,,1,1,\ntask,Numbers,,4,2,\n"
        let parsed = try TaskImportParser(now: stack.now, calendar: stack.calendar).parse(Data(csv.utf8))

        try stack.tasks.importTasks(parsed.tasks, into: project)

        let report = try #require(project.taskList.first)
        #expect(report.title == "Report")
        #expect(report.sortedSubtasks.map(\.title) == ["Numbers"])
        #expect(report.sortedLabels.map(\.name) == ["work"])
    }
}
