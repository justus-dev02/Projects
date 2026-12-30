import Foundation
import SwiftData
import Testing
import ProjectsCore
import ProjectsData
@testable import Projects

@MainActor
@Suite("TaskDetailModel actions")
struct TaskDetailModelActionTests {
    private func makeFixture() throws -> (RichFixture, TaskDetailModel) {
        let fixture = try RichFixture()
        return (fixture, fixture.dependencies.makeTaskDetailModel(for: fixture.richTask))
    }

    @Test("Status follows the chosen column; choosing the current one does nothing")
    func status() throws {
        let (fixture, model) = try makeFixture()
        let review = try #require(fixture.project.sortedColumns.first { $0.status == .review })
        model.setStatus(review)
        #expect(fixture.richTask.status == .review)
        #expect(model.currentStatusColumn?.id == review.id)
        let activity = fixture.richTask.sortedActivity.count
        model.setStatus(review)
        #expect(fixture.richTask.sortedActivity.count == activity, "No second move for the same column")
    }

    @Test("A blocked task cannot take a started status and the error is shown")
    func blockedStatus() throws {
        let fixture = try RichFixture()
        let model = fixture.dependencies.makeTaskDetailModel(for: fixture.blockedTask)
        let inProgress = try #require(fixture.project.sortedColumns.first { $0.status == .inProgress })
        #expect(!model.canChoose(inProgress))
        model.setStatus(inProgress)
        #expect(fixture.blockedTask.status == .todo)
        #expect(fixture.dependencies.errors.current != nil)
    }

    @Test("Priority and labels change the task")
    func priorityAndLabels() throws {
        let (fixture, model) = try makeFixture()
        model.setPriority(.low)
        #expect(fixture.richTask.priority == .low)
        let label = try #require(fixture.workspace.sortedLabels.dropFirst().first)
        model.toggleLabel(label)
        #expect(fixture.richTask.sortedLabels.contains { $0.id == label.id })
        model.toggleLabel(label)
        #expect(!fixture.richTask.sortedLabels.contains { $0.id == label.id })
    }

    @Test("Subtasks: add, toggle, move within bounds, delete")
    func subtasks() throws {
        let (fixture, model) = try makeFixture()
        #expect(!model.canAddSubtask)
        model.addSubtask()
        #expect(fixture.richTask.subtaskCount == 2, "Blank input adds nothing")

        model.newSubtaskTitle = "Third"
        #expect(model.canAddSubtask)
        model.addSubtask()
        #expect(fixture.richTask.sortedSubtasks.map(\.title) == ["Sub one", "Sub two", "Third"])

        let sub = try #require(fixture.richTask.sortedSubtasks.last)
        let done = sub.isCompleted
        model.toggleSubtask(sub)
        #expect(sub.isCompleted != done)

        #expect(!model.canMoveSubtask(at: 0, .upward))
        #expect(model.canMoveSubtask(at: 0, .downward))
        #expect(!model.canMoveSubtask(at: 2, .downward))
        model.moveSubtask(at: 2, .upward)
        #expect(fixture.richTask.sortedSubtasks.map(\.title) == ["Sub one", "Third", "Sub two"])
        model.moveSubtask(at: 0, .upward)
        #expect(fixture.richTask.sortedSubtasks.map(\.title) == ["Sub one", "Third", "Sub two"], "Moving past the end is ignored")

        model.deleteSubtask(sub)
        #expect(fixture.richTask.subtaskCount == 2)
    }

    @Test("Blockers: candidates exclude cycles, add and remove")
    func blockers() throws {
        let fixture = try RichFixture()
        let model = fixture.dependencies.makeTaskDetailModel(for: fixture.richTask)
        // `blockedTask` waits for `richTask`, so it cannot also block it.
        #expect(!model.blockerCandidates.contains { $0.id == fixture.blockedTask.id })
        #expect(!model.blockerCandidates.contains { $0.id == fixture.richTask.id })
        let candidate = try #require(model.blockerCandidates.first)
        model.addBlocker(candidate)
        #expect((fixture.richTask.blockedBy ?? []).contains { $0.id == candidate.id })
        model.removeBlocker(candidate)
        #expect(!(fixture.richTask.blockedBy ?? []).contains { $0.id == candidate.id })
        model.addBlocker(fixture.blockedTask)
        #expect(fixture.dependencies.errors.current != nil, "A cycle is rejected")
    }

    @Test("People and questions")
    func peopleAndQuestions() throws {
        let (fixture, model) = try makeFixture()
        #expect(model.addPerson(named: "Linus"))
        #expect(fixture.richTask.personNames.contains("Linus"))
        model.removePerson(named: "Linus")
        #expect(!fixture.richTask.personNames.contains("Linus"))
        #expect(!model.addPerson(named: String(repeating: "x", count: 500)))
        fixture.dependencies.errors.current = nil

        #expect(!model.canAddQuestion)
        model.addQuestion()
        let before = fixture.richTask.sortedQuestions.count
        model.newQuestion = "Why?"
        #expect(model.canAddQuestion)
        model.addQuestion()
        #expect(fixture.richTask.sortedQuestions.count == before + 1)
        #expect(model.newQuestion.isEmpty)
        let question = try #require(fixture.richTask.sortedQuestions.last)
        model.toggleQuestion(question)
        #expect(question.isAnswered)
        model.deleteQuestion(question)
        #expect(fixture.richTask.sortedQuestions.count == before)
    }

    @Test("Comments: send, edit, cancel and delete")
    func comments() throws {
        let (fixture, model) = try makeFixture()
        #expect(!model.canSendComment)
        model.sendComment()
        #expect(fixture.richTask.sortedComments.count == 1)
        model.newComment = "Second"
        model.sendComment()
        #expect(model.newComment.isEmpty)
        let comment = try #require(fixture.richTask.sortedComments.last)

        model.beginEditing(comment)
        #expect(model.edit?.text == "Second")
        model.edit?.text = "Edited"
        model.saveEdit()
        #expect(comment.text == "Edited")
        #expect(model.edit == nil)

        model.beginEditing(comment)
        model.cancelEdit()
        #expect(model.edit == nil)
        model.saveEdit()
        #expect(comment.text == "Edited", "Saving without an edit does nothing")

        let question = try #require(fixture.richTask.sortedQuestions.first)
        model.beginEditing(question)
        model.edit?.text = "Rephrased?"
        model.saveEdit()
        #expect(question.text == "Rephrased?")

        model.deleteComment(comment)
        #expect(fixture.richTask.sortedComments.count == 1)
    }

    @Test("Comments from another device are recognised and marked read")
    func foreignComments() throws {
        let (fixture, model) = try makeFixture()
        let own = try #require(fixture.richTask.sortedComments.first)
        #expect(!model.isFromAnotherDevice(own))
        own.authorDeviceID = "someone-else"
        #expect(model.isFromAnotherDevice(own))
        model.markCommentsRead()
        #expect(fixture.dependencies.errors.current == nil)
    }

    @Test("Custom fields store values, skip unchanged ones and parse localized numbers")
    func customFields() throws {
        let (fixture, model) = try makeFixture()
        let number = fixture.customField
        #expect(model.storedValue(of: number) == "4.5")
        model.setCustomField("4.5", for: number)
        model.setCustomField("9", for: number)
        #expect(model.storedValue(of: number) == "9.0")

        model.setCustomNumber("1,5", for: number, locale: Locale(identifier: "de_DE"))
        #expect(model.storedValue(of: number) == "1.5")
        model.setCustomNumber("2.25", for: number, locale: Locale(identifier: "en_US"))
        #expect(model.storedValue(of: number) == "2.25")
        model.setCustomNumber("  ", for: number)
        #expect(model.storedValue(of: number) == "")

        model.setCustomNumber("abc", for: number, locale: Locale(identifier: "en_US"))
        #expect(fixture.dependencies.errors.current != nil)
    }

    @Test("Attachments are added from files and deleted")
    func attachments() async throws {
        let (fixture, model) = try makeFixture()
        let context = fixture.dependencies.container.mainContext
        let url = FileManager.default.temporaryDirectory.appending(path: "attachment-\(UUID().uuidString).txt")
        try Data("hello".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let before = try context.fetchCount(FetchDescriptor<TaskAttachment>())
        await model.addAttachments(from: [url])
        // The file is stored by the background store; a fetch reads it like a view's query does.
        #expect(await eventually { (try? context.fetchCount(FetchDescriptor<TaskAttachment>())) == before + 1 })
        let stored = try context.fetch(FetchDescriptor<TaskAttachment>())
        let attachment = try #require(stored.first { $0.fileName == url.lastPathComponent })
        #expect(attachment.data == Data("hello".utf8))
        model.deleteAttachment(attachment)
        #expect(try context.fetchCount(FetchDescriptor<TaskAttachment>()) == before)

        await model.addAttachments(from: [URL(filePath: "/nonexistent/missing.txt")])
        #expect(fixture.dependencies.errors.current != nil, "An unreadable file is reported")
        model.present(ProjectsError.corruptBackup)
        #expect(fixture.dependencies.errors.current != nil)
    }
}
