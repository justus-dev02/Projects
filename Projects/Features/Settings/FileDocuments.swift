import SwiftUI
import ProjectsCore
import UniformTypeIdentifiers

extension UTType {
    /// An encrypted backup, declared in the Info.plist.
    nonisolated static let projectsBackup = UTType(filenameExtension: BackupArchive.fileExtension) ?? .data
}

/// A file waiting to be saved by the user.
struct PendingExport {
    let document: ExportDocument
    let type: UTType
    let name: String
}

/// A file produced in memory and saved through `fileExporter`.
struct ExportDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.json, .commaSeparatedText, .projectsBackup]

    let data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
