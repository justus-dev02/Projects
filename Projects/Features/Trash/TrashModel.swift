import Foundation
import Observation
import ProjectsCore
import ProjectsData

/// The actions of the trash screen. The list itself is an `@Query` of ``TrashedTask``.
@Observable
final class TrashModel {
    /// The entry whose project is gone and that waits for the user to choose another project.
    var entryNeedingProject: TrashedTask?

    @ObservationIgnored private let trash: any TrashServicing
    @ObservationIgnored private let projects: any ProjectEditing
    @ObservationIgnored private let errors: ErrorCenter
    @ObservationIgnored private let toasts: ToastCenter

    init(trash: any TrashServicing, projects: any ProjectEditing, errors: ErrorCenter, toasts: ToastCenter) {
        self.trash = trash
        self.projects = projects
        self.errors = errors
        self.toasts = toasts
    }

    /// `true` when the entry's project still exists, so it can go back without asking.
    func canRestoreInPlace(_ entry: TrashedTask) -> Bool {
        (try? projects.project(id: entry.projectID)) != nil
    }

    /// Projects a task can be restored into when its own project is gone.
    func restoreTargets() -> [Project] {
        errors.attempt { try projects.activeProjects() } ?? []
    }

    /// Restores into the original project, or asks for another one when it is gone.
    func restore(_ entry: TrashedTask) {
        guard canRestoreInPlace(entry) else {
            entryNeedingProject = entry
            return
        }
        let title = entry.title
        if errors.perform({ try trash.restore([entry]) }) {
            toasts.show(String(localized: "“\(title)” restored", comment: "Toast after restoring a task from the trash"))
        }
    }

    func restore(_ entry: TrashedTask, into project: Project) {
        entryNeedingProject = nil
        let title = entry.title
        if errors.perform({ try trash.restore([entry], into: project) }) {
            toasts.show(String(localized: "“\(title)” restored", comment: "Toast after restoring a task from the trash"))
        }
    }

    func deletePermanently(_ entry: TrashedTask) {
        errors.perform { try trash.deletePermanently([entry]) }
    }

    func empty() {
        errors.perform { try trash.empty() }
    }

    /// Whole days until the entry is removed automatically.
    func daysRemaining(_ entry: TrashedTask, now: Date, calendar: Calendar = .current) -> Int {
        TrashPolicy.daysRemaining(deletedAt: entry.deletedAt, now: now, calendar: calendar)
    }
}
