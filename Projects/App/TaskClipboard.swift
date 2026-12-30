import CoreTransferable
import Foundation
import ProjectsCore
import ProjectsData

/// A task on the pasteboard (Edit ▸ Copy on the Mac): its link, so pasting into a project creates
/// a copy, and its title, so pasting into another app gives readable text.
struct CopiedTask: Transferable {
    let link: URL
    let title: String

    init(_ task: TaskItem) {
        link = task.deepLink.url
        title = task.title
    }

    static var transferRepresentation: some TransferRepresentation {
        ProxyRepresentation(exporting: \.link)
        ProxyRepresentation(exporting: \.title)
    }
}

/// What Edit ▸ Paste accepts in a project: tasks copied in this app, or text from anywhere,
/// one task per line.
enum PastedTasks: Transferable, Equatable {
    case task(UUID)
    case text(String)

    static var transferRepresentation: some TransferRepresentation {
        ProxyRepresentation(importing: { (url: URL) in
            PastedTasks(url: url)
        })
        ProxyRepresentation(importing: { (text: String) in
            PastedTasks.text(text)
        })
    }

    /// A task link copied in this app, or any other URL as text.
    init(url: URL) {
        if case .task(let id) = DeepLink(url: url) {
            self = .task(id)
        } else {
            self = .text(url.absoluteString)
        }
    }

    /// Task titles in pasted text: one per non-empty line, without list markers such as "- " or "[ ] ".
    static func titles(in text: String) -> [String] {
        let markers = ["- [ ] ", "- [x] ", "[ ] ", "[x] ", "- ", "* ", "• ", "– "]
        return text.split(whereSeparator: \.isNewline).compactMap { line in
            var title = line.trimmingCharacters(in: .whitespaces)
            if let marker = markers.first(where: { title.lowercased().hasPrefix($0) }) {
                title = String(title.dropFirst(marker.count)).trimmingCharacters(in: .whitespaces)
            }
            return title.isEmpty ? nil : title
        }
    }
}

/// Creates the pasted tasks in a project.
struct TaskPaster {
    /// More lines than this are cut off, so a large text pasted by mistake stays harmless.
    static let maxTasks = 100

    let tasks: any TaskEditing & TaskContentEditing

    /// - Parameter column: Where the tasks go; `nil` is the project's first "To Do" column.
    /// - Returns: The created tasks, in the pasted order.
    @discardableResult
    func paste(_ items: [PastedTasks], into project: Project, column: BoardColumn?) throws -> [TaskItem] {
        var created: [TaskItem] = []
        for item in items where created.count < Self.maxTasks {
            switch item {
            case .task(let id):
                guard let original = try tasks.task(id: id) else { continue }
                created.append(try copy(original, into: project, column: column))
            case .text(let text):
                for title in PastedTasks.titles(in: text).prefix(Self.maxTasks - created.count) {
                    created.append(try tasks.create(TaskDraft(title: String(title.prefix(200))), in: project, column: column))
                }
            }
        }
        return created
    }

    /// A copy with the same content and subtasks. Labels belong to a workspace, so they are only
    /// kept inside the same workspace.
    private func copy(_ original: TaskItem, into project: Project, column: BoardColumn?) throws -> TaskItem {
        var draft = TaskDraft(task: original)
        if original.project?.workspace?.id != project.workspace?.id {
            draft.labelIDs = []
        }
        let copy = try tasks.create(draft, in: project, column: column)
        for subtask in original.sortedSubtasks {
            let added = try tasks.addSubtask(to: copy, title: subtask.title)
            if subtask.isCompleted {
                try tasks.toggleSubtask(added)
            }
        }
        return copy
    }
}
