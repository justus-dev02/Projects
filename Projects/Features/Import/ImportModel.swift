import Foundation
import Observation
import ProjectsCore
import ProjectsData

/// The import flow: read tasks from a CSV file (Projects, Todoist or any table) or from Apple
/// Reminders, show what was found, and create the tasks in one project.
@Observable
final class ImportModel {
    enum Source: String, CaseIterable, Identifiable {
        case file
        case reminders

        var id: Self { self }
    }

    var source = Source.file {
        didSet {
            if source != oldValue { clearFoundTasks() }
        }
    }

    /// The project the tasks go to.
    var projectID: UUID?
    var createsMissingLabels = true
    var includesCompletedReminders = false
    var selectedListIDs = Set<String>()

    /// Tasks read from the source, waiting to be imported.
    private(set) var foundTasks: [ImportedTask] = []
    /// Where the found tasks come from, e.g. "Todoist export".
    private(set) var foundDescription: String?
    private(set) var skippedRows = 0
    private(set) var reminderLists: [ReminderList] = []
    private(set) var isWorking = false
    private(set) var projects: [Project] = []

    @ObservationIgnored private let backgroundWork: BackgroundWork
    @ObservationIgnored private let remindersClient: any RemindersClient
    @ObservationIgnored private let errors: ErrorCenter
    @ObservationIgnored private let toasts: ToastCenter
    @ObservationIgnored private let now: () -> Date

    init(
        backgroundWork: BackgroundWork,
        projects: any ProjectEditing,
        reminders: any RemindersClient,
        errors: ErrorCenter,
        toasts: ToastCenter,
        now: @escaping () -> Date = { .now }
    ) {
        self.backgroundWork = backgroundWork
        remindersClient = reminders
        self.errors = errors
        self.toasts = toasts
        self.now = now
        self.projects = errors.attempt { try projects.activeProjects() } ?? []
        projectID = self.projects.first?.id
    }

    var canImport: Bool {
        !foundTasks.isEmpty && projectID != nil && !isWorking
    }

    // MARK: Reading

    /// Reads a CSV file chosen in a file importer.
    func readFile(at url: URL) async {
        isWorking = true
        defer { isWorking = false }
        let parser = TaskImportParser(now: now(), calendar: .current)
        let result = await errors.attempt {
            try await Task.detached {
                let accessing = url.startAccessingSecurityScopedResource()
                defer { if accessing { url.stopAccessingSecurityScopedResource() } }
                return try parser.parse(Data(contentsOf: url))
            }.value
        }
        guard let result else { return }
        foundTasks = result.tasks
        skippedRows = result.skippedRows
        foundDescription = switch result.format {
        case .todoist: String(localized: "Todoist export", comment: "Import source")
        case .table: url.lastPathComponent
        }
    }

    /// Asks for access to Reminders and loads its lists.
    func loadReminderLists() async {
        isWorking = true
        defer { isWorking = false }
        let client = remindersClient
        guard let granted = await errors.attempt({ try await client.requestAccess() }) else { return }
        guard granted else {
            errors.present(ProjectsError.remindersAccessDenied)
            return
        }
        reminderLists = client.lists()
        if selectedListIDs.isEmpty, let first = reminderLists.first {
            selectedListIDs = [first.id]
        }
    }

    func readReminders() async {
        isWorking = true
        defer { isWorking = false }
        foundTasks = await remindersClient.reminders(inLists: selectedListIDs, includeCompleted: includesCompletedReminders)
        skippedRows = 0
        let names = reminderLists.filter { selectedListIDs.contains($0.id) }.map(\.title)
        foundDescription = names.formatted(.list(type: .and))
    }

    // MARK: Importing

    /// Creates the found tasks in the chosen project.
    /// - Returns: `true` when the import succeeded.
    @discardableResult
    func runImport() async -> Bool {
        guard canImport, let projectID else { return false }
        isWorking = true
        defer { isWorking = false }
        let summary = await backgroundWork.importTasks(foundTasks, intoProjectWithID: projectID, createMissingLabels: createsMissingLabels)
        guard let summary else { return false }
        let projectName = projects.first { $0.id == projectID }?.name ?? ""
        toasts.show(String(localized: "\(summary.importedTasks) tasks imported into \(projectName)", comment: "Toast after an import"))
        clearFoundTasks()
        return true
    }

    private func clearFoundTasks() {
        foundTasks = []
        foundDescription = nil
        skippedRows = 0
    }
}
