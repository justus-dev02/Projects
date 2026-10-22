import Foundation
import ProjectsCore
import ProjectsData

/// Runs heavy work (backups, imports, CSV, attachments) on ``BackgroundStore``, off the main
/// thread, and brings its results into the UI.
final class BackgroundWork {
    private let store: BackgroundStore
    private let errors: ErrorCenter
    private let merger: ExternalChangeMerger
    private let observer: any TaskChangeObserving
    private let refresh: RefreshSignal

    init(
        store: BackgroundStore,
        errors: ErrorCenter,
        merger: ExternalChangeMerger,
        observer: any TaskChangeObserving,
        refresh: RefreshSignal
    ) {
        self.store = store
        self.errors = errors
        self.merger = merger
        self.observer = observer
        self.refresh = refresh
    }

    func exportBackup() async -> Data? {
        let store = store
        return await errors.attempt { try await store.exportJSON() }
    }

    func exportCSV() async -> Data? {
        let store = store
        return await errors.attempt { try await store.exportCSV() }
    }

    func importBackup(from url: URL, mode: BackupService.ImportMode) async -> BackupService.ImportSummary? {
        let store = store
        guard let (summary, result) = await errors.attempt({ try await store.importJSON(from: url, mode: mode) }) else {
            return nil
        }
        apply(result)
        return summary
    }

    /// Creates imported tasks in a project on the background store.
    func importTasks(_ tasks: [ImportedTask], intoProjectWithID projectID: UUID, createMissingLabels: Bool) async -> TaskImportSummary? {
        let store = store
        guard let (summary, result) = await errors.attempt({
            try await store.importTasks(tasks, intoProjectWithID: projectID, createMissingLabels: createMissingLabels)
        }) else {
            return nil
        }
        apply(result)
        return summary
    }

    func addAttachment(toTaskWithID taskID: UUID, from url: URL) async {
        let store = store
        guard let result = await errors.attempt({ try await store.addAttachment(toTaskWithID: taskID, from: url) }) else {
            return
        }
        apply(result)
    }

    /// Brings the saves of the background store into the UI and updates the platform integrations.
    private func apply(_ result: BackgroundStore.Result) {
        merger.mergeChanges()
        if !result.deletedTaskIDs.isEmpty {
            observer.tasksWereDeleted(result.deletedTaskIDs)
        }
        refresh.dataDidChange()
    }
}
