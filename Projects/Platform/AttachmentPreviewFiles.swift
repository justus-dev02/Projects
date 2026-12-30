import Foundation
import OSLog
import ProjectsCore
import ProjectsData

/// The temporary files Quick Look needs to show an attachment. They are deleted when the preview
/// closes and, in case the app was ended before, at the next launch.
struct AttachmentPreviewFiles {
    private static let logger = Logger(subsystem: SharedConfiguration.logSubsystem, category: "attachments")

    var directory = URL.temporaryDirectory.appending(path: "AttachmentPreviews", directoryHint: .isDirectory)

    /// Writes the attachment to a folder of its own. `nil` while its content is not downloaded yet.
    func write(_ attachment: TaskAttachment) throws -> URL? {
        guard let data = attachment.data else { return nil }
        let folder = directory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: AttachmentPolicy.safeFileName(attachment.fileName), directoryHint: .notDirectory)
        #if os(iOS)
        try data.write(to: url, options: [.atomic, .completeFileProtection])
        #else
        try data.write(to: url, options: .atomic)
        #endif
        return url
    }

    /// Deletes a file created by ``write(_:)`` together with its folder.
    func remove(_ url: URL) {
        delete(url.deletingLastPathComponent())
    }

    func removeAll() {
        delete(directory)
    }

    private func delete(_ url: URL) {
        guard FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) else { return }
        do {
            try FileManager.default.removeItem(at: url)
        } catch {
            Self.logger.error("Deleting a preview file failed")
        }
    }
}
