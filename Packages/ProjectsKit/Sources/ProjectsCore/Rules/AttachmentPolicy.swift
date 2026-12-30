import Foundation

/// Limits for files attached to tasks. Attachments are synced through iCloud, so they are kept
/// reasonably small.
public enum AttachmentPolicy {
    public static let maxBytes = 25 * 1024 * 1024

    /// The name without any folders, so it is safe to use when the file is written to disk.
    public static func safeFileName(_ name: String) -> String {
        let last = name.split(whereSeparator: { "/\\:\0".contains($0) }).last.map(String.init) ?? ""
        return last.isEmpty || last == "." || last == ".." ? "file" : last
    }

    public static func validate(byteCount: Int) throws {
        guard byteCount <= maxBytes else {
            throw ProjectsError.attachmentTooLarge(maxBytes: maxBytes)
        }
    }
}
