import CommonCrypto
import CryptoKit
import Foundation

/// A backup encrypted with a password.
///
/// Layout: magic (8 bytes) · PBKDF2 rounds (4, big endian) · salt (16) · AES-GCM box (nonce,
/// ciphertext, tag). The key is derived with PBKDF2-HMAC-SHA256; the header is authenticated
/// together with the content. Without the password the content cannot be recovered.
public enum BackupArchive {
    public static let fileExtension = "projectsbackup"
    /// The shortest password accepted when a backup is created.
    public static let minimumPasswordLength = 8
    public static let headerSize = 28

    private static let magic = Data("PRJBKUP1".utf8)
    private static let saltSize = 16
    /// OWASP's recommendation for PBKDF2-HMAC-SHA256.
    static let defaultRounds: UInt32 = 600_000
    /// A manipulated file must not keep the app busy forever.
    static let acceptedRounds: ClosedRange<UInt32> = 1...10_000_000

    public static func isEncrypted(_ data: Data) -> Bool {
        data.starts(with: magic)
    }

    public static func seal(_ content: Data, password: String) throws -> Data {
        try seal(content, password: password, rounds: defaultRounds)
    }

    static func seal(_ content: Data, password: String, rounds: UInt32) throws -> Data {
        let salt = SymmetricKey(size: .init(bitCount: saltSize * 8)).withUnsafeBytes { Data($0) }
        let header = magic + withUnsafeBytes(of: rounds.bigEndian) { Data($0) } + salt
        let key = try deriveKey(password: password, salt: salt, rounds: rounds)
        guard let box = try AES.GCM.seal(content, using: key, authenticating: header).combined else {
            throw ProjectsError.persistenceFailed
        }
        return header + box
    }

    /// - Throws: ``ProjectsError/corruptBackup`` for a file that is no archive and
    ///   ``ProjectsError/wrongBackupPassword`` when the password does not open it.
    public static func open(_ archive: Data, password: String) throws -> Data {
        guard isEncrypted(archive), archive.count > headerSize else { throw ProjectsError.corruptBackup }
        let header = Data(archive.prefix(headerSize))
        let rounds = header.dropFirst(magic.count).prefix(4).reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
        guard acceptedRounds.contains(rounds) else { throw ProjectsError.corruptBackup }
        let key = try deriveKey(password: password, salt: Data(header.suffix(saltSize)), rounds: rounds)
        do {
            let box = try AES.GCM.SealedBox(combined: Data(archive.dropFirst(headerSize)))
            return try AES.GCM.open(box, using: key, authenticating: header)
        } catch {
            throw ProjectsError.wrongBackupPassword
        }
    }

    private static func deriveKey(password: String, salt: Data, rounds: UInt32) throws -> SymmetricKey {
        // The same password can be typed as different Unicode sequences ("ü" on Mac and iPhone).
        let secret = Array(password.precomposedStringWithCanonicalMapping.utf8CString)
        var key = [UInt8](repeating: 0, count: kCCKeySizeAES256)
        let status = CCKeyDerivationPBKDF(
            CCPBKDFAlgorithm(kCCPBKDF2), secret, secret.count - 1,
            Array(salt), salt.count,
            CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), rounds,
            &key, key.count
        )
        guard status == kCCSuccess else { throw ProjectsError.persistenceFailed }
        return SymmetricKey(data: key)
    }
}
