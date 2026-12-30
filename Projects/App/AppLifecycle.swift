import Foundation
import OSLog
import SwiftData
import ProjectsData

/// Keeps platform state in line with the database: at launch, and whenever the app becomes active
/// (another device or the widget may have changed data in the meantime, and time has passed).
final class AppLifecycle {
    private static let logger = Logger(subsystem: SharedConfiguration.logSubsystem, category: "lifecycle")

    private let context: ModelContext
    private let isStoreAvailable: Bool
    private let reminders: ReminderScheduler
    private let spotlight: SpotlightIndexer
    private let widgets: WidgetRefresher
    private let diagnostics: DiagnosticsStore
    private let merger: ExternalChangeMerger
    private let trash: any TrashServicing
    private let refresh: RefreshSignal

    init(
        context: ModelContext,
        isStoreAvailable: Bool,
        reminders: ReminderScheduler,
        spotlight: SpotlightIndexer,
        widgets: WidgetRefresher,
        diagnostics: DiagnosticsStore,
        merger: ExternalChangeMerger,
        trash: any TrashServicing,
        refresh: RefreshSignal
    ) {
        self.context = context
        self.isStoreAvailable = isStoreAvailable
        self.reminders = reminders
        self.spotlight = spotlight
        self.widgets = widgets
        self.diagnostics = diagnostics
        self.merger = merger
        self.trash = trash
        self.refresh = refresh
    }

    func onLaunch() async {
        reminders.registerCategories()
        diagnostics.start()
        AttachmentPreviewFiles().removeAll()
        merger.repairConsistency()
        purgeExpiredTrash()
        merger.startObservingSignals()
        refresh.start()
        await refreshPlatformState()
        guard !LaunchOptions.usesInMemoryStore else { return }
        await spotlight.reindexAll(context: context)
    }

    /// Removes trash entries past ``TrashPolicy/retentionDays``.
    private func purgeExpiredTrash() {
        guard isStoreAvailable else { return }
        do {
            try trash.purgeExpired()
        } catch {
            Self.logger.error("Purging the trash failed")
        }
    }

    /// Merges external changes and rebuilds reminders and widgets from the database.
    func refreshPlatformState() async {
        guard isStoreAvailable else { return }
        merger.mergeChanges()
        await reminders.refreshAuthorizationStatus()
        await reminders.reconcile(context: context)
        widgets.setNeedsReload()
        refresh.dataDidChange()
    }
}
