import SwiftData

/// The ordered list of schema versions and the stages between them.
///
/// Adding a version:
/// 1. Copy the latest schema to a new `SchemaVn` and change the copy (never a released version).
/// 2. Point the typealiases in `CurrentSchema.swift` to the new version.
/// 3. Append the new version to `schemas` and a `MigrationStage` to `stages`.
///    Only lightweight stages are allowed while iCloud sync is enabled, because CloudKit
///    cannot replay custom migration code on other devices.
/// 4. Add a test that opens a store of the previous version with the new plan (see `MigrationTests`).
public enum ProjectsMigrationPlan: SchemaMigrationPlan {
    public static var schemas: [any VersionedSchema.Type] {
        [SchemaV1.self, SchemaV2.self, SchemaV3.self]
    }

    public static var stages: [MigrationStage] {
        [migrateV1toV2, migrateV2toV3]
    }

    /// Adds involved people, questions and the unread state of comments. Every new attribute has
    /// a default value, so existing data needs no custom code.
    static var migrateV1toV2: MigrationStage {
        MigrationStage.lightweight(fromVersion: SchemaV1.self, toVersion: SchemaV2.self)
    }

    /// Adds people as records, the trash and saved filters. Every new attribute and relationship
    /// is optional or has a default. Existing names of involved people stay in the old array
    /// attribute; `ConsistencyService` moves them into records on every device, because a custom
    /// stage could not run on devices that receive the data through iCloud.
    static var migrateV2toV3: MigrationStage {
        MigrationStage.lightweight(fromVersion: SchemaV2.self, toVersion: SchemaV3.self)
    }
}
