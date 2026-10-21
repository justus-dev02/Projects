import Foundation
import OSLog
import SwiftData
import ProjectsData

/// Brings changes that did not go through the main context into the UI: writes of the widget
/// extension and of ``BackgroundStore``, and iCloud merges.
///
/// After merging it restores the board invariants (``ConsistencyService``) and tells the platform
/// integrations which tasks changed, so reminders, Spotlight and widgets follow.
final class ExternalChangeMerger {
    private let context: ModelContext
    private let reader: ExternalChangeReader
    private let consistency: ConsistencyService
    private let observer: any TaskChangeObserving
    /// `false` while the app runs on the fallback store of the recovery screen: its history must
    /// not move the position that belongs to the real store.
    private let isEnabled: Bool
    private var signalObservation: StoreChangeSignal.Observation?

    private static let logger = Logger(subsystem: SharedConfiguration.logSubsystem, category: "sync")

    init(
        context: ModelContext,
        consistency: ConsistencyService,
        observer: any TaskChangeObserving,
        tokenStore: HistoryTokenStore,
        isEnabled: Bool
    ) {
        self.context = context
        self.consistency = consistency
        self.observer = observer
        self.isEnabled = isEnabled
        reader = ExternalChangeReader(context: context, tokenStore: tokenStore)
    }

    /// Merges whenever the widget extension signals that it wrote to the store.
    func startObservingSignals() {
        signalObservation = StoreChangeSignal.observe { [weak self] in
            Task { @MainActor in self?.mergeChanges() }
        }
    }

    /// Loads changes of other writers, repairs the board if they left it inconsistent and
    /// updates reminders, Spotlight and widgets for the changed tasks.
    func mergeChanges() {
        guard isEnabled else { return }
        do {
            let changes = try reader.mergeChanges()
            guard !changes.isEmpty else { return }
            Self.logger.info("Merged \(changes.transactionCount) external transactions")
            repairConsistency()
            let identifiers = changes.taskIDs
            let changed = try context.fetch(FetchDescriptor<TaskItem>(
                predicate: #Predicate { identifiers.contains($0.id) }
            ))
            observer.tasksDidChange(changed)
        } catch {
            Self.logger.error("Merging external changes failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Restores board invariants that iCloud merges or other processes may have broken.
    func repairConsistency() {
        do {
            try consistency.repair()
        } catch {
            Self.logger.error("Repairing the board failed: \(error.localizedDescription, privacy: .public)")
        }
    }
}
