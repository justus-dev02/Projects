import Foundation
import OSLog
import SwiftData
import ProjectsData

/// Why the regular store could not be used. The UI shows a recovery screen in that case.
enum StoreIssue: Equatable {
    case couldNotOpen(storeURL: URL)
}

/// Opens the store the app works with.
///
/// In this order: the App Group store with iCloud (when the build supports it and the user has
/// not turned it off), the same store without iCloud, and as a last resort an in-memory store
/// together with a ``StoreIssue``, so the app can still show the recovery screen.
enum StoreLoader {
    struct LoadedStore {
        let container: ModelContainer
        /// `nil` for in-memory stores.
        let storeURL: URL?
        let issue: StoreIssue?
        let syncState: SyncMonitor.State
    }

    private static let logger = Logger(subsystem: SharedConfiguration.logSubsystem, category: "store")

    static func loadForLaunch() -> LoadedStore {
        let defaults = SharedConfiguration.sharedDefaults
        defaults.register(defaults: [SharedConfiguration.DefaultsKey.iCloudSyncEnabled: true])
        let wantsSync = SharedConfiguration.isCloudSyncAvailable
            && defaults.bool(forKey: SharedConfiguration.DefaultsKey.iCloudSyncEnabled)
        let storeURL = PersistenceController.defaultStoreURL(appGroupIdentifier: SharedConfiguration.appGroupIdentifier)

        if wantsSync, let cloudContainer = SharedConfiguration.iCloudContainerIdentifier {
            do {
                let container = try PersistenceController.makeContainer(PersistenceConfiguration(
                    storage: .file(storeURL),
                    sync: .iCloud(containerIdentifier: cloudContainer)
                ))
                return LoadedStore(container: container, storeURL: storeURL, issue: nil, syncState: .idle(lastSync: nil))
            } catch {
                logger.error("Opening the store with iCloud failed, falling back to local storage")
                if let container = try? PersistenceController.makeContainer(PersistenceConfiguration(storage: .file(storeURL))) {
                    return LoadedStore(container: container, storeURL: storeURL, issue: nil, syncState: .unavailable)
                }
            }
        } else if let container = try? PersistenceController.makeContainer(PersistenceConfiguration(storage: .file(storeURL))) {
            return LoadedStore(container: container, storeURL: storeURL, issue: nil, syncState: .disabled)
        }

        // Keep the app usable enough to show the recovery screen.
        logger.fault("The local store could not be opened")
        return LoadedStore(
            container: makeInMemoryContainer(),
            storeURL: storeURL,
            issue: .couldNotOpen(storeURL: storeURL),
            syncState: .disabled
        )
    }

    /// An isolated in-memory store for UI tests, unit tests and previews.
    static func loadInMemory() -> LoadedStore {
        LoadedStore(container: makeInMemoryContainer(), storeURL: nil, issue: nil, syncState: .disabled)
    }

    private static func makeInMemoryContainer() -> ModelContainer {
        guard let container = try? PersistenceController.makeContainer(.inMemory) else {
            fatalError("An in-memory store could not be created")
        }
        return container
    }
}
