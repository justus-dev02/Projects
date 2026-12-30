#if DEBUG
import CoreData
import Foundation
import ProjectsData
import SwiftData

/// Creates the complete CloudKit schema in the development environment.
///
/// CloudKit creates fields only when a record with a value for them is saved, so a schema that
/// grew out of trying the app lacks every field that was never used, and production would reject
/// it later. Core Data can create all record types and fields at once. It uses an empty temporary
/// store; the user's data is neither read nor uploaded.
///
/// Start a debug build signed with iCloud with `-initialize-cloudkit-schema` (or
/// `-validate-cloudkit-schema`, which uploads nothing), then deploy the schema in the CloudKit
/// Console (docs/RELEASE.md).
enum CloudSchemaInitializer {
    private struct Failure: Error { let reason: String }

    /// Runs when requested by a launch argument and then ends the process.
    static func runIfRequested() {
        let arguments = ProcessInfo.processInfo.arguments
        let validatesOnly = arguments.contains("-validate-cloudkit-schema")
        guard validatesOnly || arguments.contains("-initialize-cloudkit-schema") else { return }
        do {
            try run(options: validatesOnly ? [.dryRun] : [])
            report("CloudKit schema: OK")
            exit(EXIT_SUCCESS)
        } catch {
            report("CloudKit schema: FAILED \(error)")
            exit(EXIT_FAILURE)
        }
    }

    private static func run(options: NSPersistentCloudKitContainerSchemaInitializationOptions) throws {
        guard SharedConfiguration.isCloudSyncAvailable, let identifier = SharedConfiguration.iCloudContainerIdentifier else {
            throw Failure(reason: "This build has no iCloud entitlement (PROJECTS_CLOUD_SYNC)")
        }
        guard let model = NSManagedObjectModel.makeManagedObjectModel(for: CurrentSchema.models) else {
            throw Failure(reason: "The schema has no Core Data model")
        }
        let directory = URL.temporaryDirectory.appending(path: "CloudSchema-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let description = NSPersistentStoreDescription(url: directory.appending(path: "Schema.store"))
        description.cloudKitContainerOptions = NSPersistentCloudKitContainerOptions(containerIdentifier: identifier)
        description.shouldAddStoreAsynchronously = false
        let container = NSPersistentCloudKitContainer(name: "Schema", managedObjectModel: model)
        container.persistentStoreDescriptions = [description]
        var loadError: (any Error)?
        container.loadPersistentStores { _, error in loadError = error }
        if let loadError { throw loadError }
        try container.initializeCloudKitSchema(options: options)
    }

    private static func report(_ message: String) {
        FileHandle.standardError.write(Data((message + "\n").utf8))
    }
}
#endif
