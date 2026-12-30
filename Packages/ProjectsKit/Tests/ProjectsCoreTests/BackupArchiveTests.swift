import Foundation
import Testing
@testable import ProjectsCore

@Suite("Encrypted backup files")
struct BackupArchiveTests {
    private let content = Data("{\"secret\": \"Zahnarzt\"}".utf8)

    @Test func roundTripWithTheRealKeyDerivation() throws {
        let archive = try BackupArchive.seal(content, password: "correct horse")
        #expect(BackupArchive.isEncrypted(archive))
        #expect(archive.range(of: Data("Zahnarzt".utf8)) == nil)
        #expect(try BackupArchive.open(archive, password: "correct horse") == content)
    }

    @Test func wrongPasswordIsRejected() throws {
        let archive = try BackupArchive.seal(content, password: "right", rounds: 10)
        #expect(throws: ProjectsError.wrongBackupPassword) { try BackupArchive.open(archive, password: "wrong") }
        #expect(throws: ProjectsError.wrongBackupPassword) { try BackupArchive.open(archive, password: "") }
    }

    @Test("Any changed byte is detected", arguments: [13, 30, -1])
    func manipulation(offset: Int) throws {
        var archive = try BackupArchive.seal(content, password: "right", rounds: 10)
        let index = offset < 0 ? archive.count + offset : offset
        archive[index] ^= 0xFF
        #expect(throws: ProjectsError.wrongBackupPassword) { try BackupArchive.open(archive, password: "right") }
    }

    @Test func foreignAndTruncatedFilesAreCorrupt() throws {
        let archive = try BackupArchive.seal(content, password: "right", rounds: 10)
        #expect(!BackupArchive.isEncrypted(content))
        #expect(throws: ProjectsError.corruptBackup) { try BackupArchive.open(content, password: "right") }
        #expect(throws: ProjectsError.corruptBackup) { try BackupArchive.open(archive.prefix(BackupArchive.headerSize), password: "right") }
    }

    @Test("A file that demands an absurd key derivation is refused at once")
    func hugeRoundCount() throws {
        var archive = try BackupArchive.seal(content, password: "right", rounds: 10)
        archive.replaceSubrange(8..<12, with: [0xFF, 0xFF, 0xFF, 0xFF])
        #expect(throws: ProjectsError.corruptBackup) { try BackupArchive.open(archive, password: "right") }
    }

    @Test("Composed and decomposed umlauts are the same password")
    func unicodeNormalization() throws {
        let archive = try BackupArchive.seal(content, password: "\u{FC}ber", rounds: 10)
        #expect(try BackupArchive.open(archive, password: "u\u{308}ber") == content)
    }

    @Test("Every archive has its own salt")
    func saltIsRandom() throws {
        let first = try BackupArchive.seal(content, password: "a", rounds: 1)
        let second = try BackupArchive.seal(content, password: "a", rounds: 1)
        #expect(first.prefix(BackupArchive.headerSize) != second.prefix(BackupArchive.headerSize))
    }

    @Test("File names lose their folders", arguments: [
        ("report.pdf", "report.pdf"), ("../../Library/x.plist", "x.plist"), ("a\\b.txt", "b.txt"),
        ("..", "file"), ("", "file"), ("/", "file"),
    ])
    func safeFileNames(name: String, expected: String) {
        #expect(AttachmentPolicy.safeFileName(name) == expected)
    }
}
