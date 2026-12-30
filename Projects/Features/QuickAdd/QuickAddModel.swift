import Foundation
import Observation
import ProjectsCore
import ProjectsData

/// The Quick Add field: one line of text becomes a task (``QuickAddParser``). The plan is read
/// again on every keystroke, so the sheet shows what will be created before it is.
@Observable
final class QuickAddModel {
    /// Where the project chosen last is remembered.
    static let projectKey = "quickAdd.projectID"

    var text = "" {
        didSet { updatePlan() }
    }

    /// The project for texts without `@project`.
    var defaultProjectID: UUID? {
        didSet {
            defaults.set(defaultProjectID?.uuidString, forKey: Self.projectKey)
            updatePlan()
        }
    }

    private(set) var plan: QuickAddPlan?
    private(set) var projects: [Project] = []

    @ObservationIgnored private let tasks: any TaskQuickAdding
    @ObservationIgnored private let projectService: any ProjectEditing
    @ObservationIgnored private let errors: ErrorCenter
    @ObservationIgnored private let toasts: ToastCenter
    @ObservationIgnored private let defaults: UserDefaults

    init(
        tasks: any TaskQuickAdding,
        projects: any ProjectEditing,
        errors: ErrorCenter,
        toasts: ToastCenter,
        defaults: UserDefaults = .standard,
        preferredProjectID: UUID? = nil
    ) {
        self.tasks = tasks
        projectService = projects
        self.errors = errors
        self.toasts = toasts
        self.defaults = defaults
        self.projects = errors.attempt { try projects.activeProjects() } ?? []
        let remembered = defaults.string(forKey: Self.projectKey).flatMap(UUID.init(uuidString:))
        let candidates = [preferredProjectID, remembered].compactMap(\.self)
        defaultProjectID = candidates.first { id in self.projects.contains { $0.id == id } } ?? self.projects.first?.id
        updatePlan()
    }

    var canAdd: Bool { plan?.canAdd ?? false }

    /// Creates the task, confirms it in a toast and clears the field for the next one.
    /// - Returns: `true` when a task was created.
    @discardableResult
    func add() -> Bool {
        guard let plan, plan.canAdd else { return false }
        guard let task = errors.attempt({ try tasks.quickAdd(plan) }) else { return false }
        let title = task.title
        let projectName = task.project?.name ?? ""
        toasts.show(String(localized: "“\(title)” added to \(projectName)", comment: "Toast after Quick Add"))
        text = ""
        return true
    }

    private func updatePlan() {
        let project = projects.first { $0.id == defaultProjectID }
        plan = try? tasks.quickAddPlan(for: text, defaultProject: project)
    }
}
