import Foundation
import SwiftUI
import Testing
import ProjectsCore
import ProjectsData
@testable import Projects

@Suite("App lock")
struct AppLockTests {
    private final class FakeAuthenticator: DeviceAuthenticating {
        var isAvailable = true
        var succeeds = true
        private(set) var prompts = 0

        func authenticate(reason: String) async -> Bool {
            prompts += 1
            return succeeds
        }
    }

    private let authenticator = FakeAuthenticator()
    private let defaults: UserDefaults

    init() throws {
        defaults = try #require(UserDefaults(suiteName: "AppLockTests-\(UUID().uuidString)"))
    }

    private func makeLock(enabled: Bool) -> AppLock {
        defaults.set(enabled, forKey: AppLock.storageKey)
        return AppLock(authenticator: authenticator, defaults: defaults)
    }

    @Test func isOffByDefaultAndNeverCovers() async {
        let lock = AppLock(authenticator: authenticator, defaults: defaults)
        lock.willResignActive()
        lock.lock()
        await lock.didBecomeActive()
        #expect(!lock.coversContent)
        #expect(authenticator.prompts == 0)
    }

    @Test func locksAtLaunchAndUnlocks() async {
        let lock = makeLock(enabled: true)
        #expect(lock.isLocked)
        await lock.didBecomeActive()
        #expect(!lock.coversContent)
    }

    @Test("A cancelled prompt keeps the app locked and does not come back by itself")
    func cancelledPrompt() async {
        let lock = makeLock(enabled: true)
        authenticator.succeeds = false
        await lock.didBecomeActive()
        await lock.didBecomeActive()
        #expect(lock.isLocked)
        #expect(authenticator.prompts == 1)

        authenticator.succeeds = true
        await lock.unlock()
        #expect(!lock.isLocked)
    }

    @Test("Inactive only hides, background locks")
    func inactiveAndBackground() async {
        let lock = makeLock(enabled: true)
        await lock.unlock()
        var changes: [Bool] = []
        lock.onCoverChange = { changes.append($0) }

        lock.willResignActive()
        #expect(lock.coversContent && !lock.isLocked)
        await lock.didBecomeActive()
        #expect(!lock.coversContent)
        #expect(authenticator.prompts == 1, "Returning from the inactive state needs no prompt")

        lock.willResignActive()
        lock.lock()
        await lock.didBecomeActive()
        #expect(!lock.coversContent)
        #expect(authenticator.prompts == 2)
        #expect(changes == [true, false, true, false])
    }

    @Test("Changing the setting needs a confirmation and a passcode")
    func changingTheSetting() async throws {
        let lock = makeLock(enabled: false)
        authenticator.succeeds = false
        try await lock.setEnabled(true)
        #expect(!lock.isEnabled)

        authenticator.succeeds = true
        try await lock.setEnabled(true)
        #expect(lock.isEnabled && !lock.isLocked)
        #expect(defaults.bool(forKey: AppLock.storageKey))

        authenticator.isAvailable = false
        await #expect(throws: ProjectsError.deviceAuthenticationUnavailable) { try await lock.setEnabled(false) }
    }

    @Test("Removing the passcode does not lock the user out")
    func removedPasscode() async {
        let lock = makeLock(enabled: true)
        authenticator.isAvailable = false
        await lock.unlock()
        #expect(!lock.isLocked)
    }

    @Test("While locked, the picture does not depend on the content below")
    func coverHidesContent() async throws {
        func picture(_ text: String, enabled: Bool) async throws -> Data {
            let dependencies = AppDependencies.makeInMemory(seed: false, appLock: makeLock(enabled: enabled))
            let content = Text(verbatim: text).font(.largeTitle)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .lockCover()
            let host = ViewHost(content, dependencies: dependencies, size: CGSize(width: 400, height: 400))
            await host.settle(0.6)
            #expect(host.drewContent)
            return try #require(host.pixels())
        }
        #expect(try await picture("Secret task", enabled: false) != picture("Other", enabled: false))
        #expect(try await picture("Secret task", enabled: true) == picture("Other", enabled: true))
    }
}

@Suite("Attachment previews and backup options")
struct PrivacyFilesTests {
    @Test func previewFilesAreRemoved() throws {
        let fixture = try RichFixture()
        let attachment = try #require(fixture.richTask.sortedAttachments.first)
        let directory = URL.temporaryDirectory.appending(path: "PreviewTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: directory) }
        let files = AttachmentPreviewFiles(directory: directory)
        func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) }

        let first = try #require(try files.write(attachment))
        #expect(try Data(contentsOf: first) == attachment.data)
        files.remove(first)
        #expect(!exists(first.deletingLastPathComponent()))

        attachment.fileName = "../../escape.txt"
        let second = try #require(try files.write(attachment))
        #expect(second.standardizedFileURL.path().hasPrefix(directory.standardizedFileURL.path()))
        files.removeAll()
        #expect(!exists(directory))
        files.removeAll()
    }

    @Test func backupPasswordRules() {
        func options(_ password: String, _ confirmation: String, encrypted: Bool = true) -> BackupOptions {
            BackupOptions(includesAttachments: true, isEncrypted: encrypted, password: password, confirmation: confirmation)
        }
        #expect(options("long enough", "long enough").isValid)
        #expect(!options("short", "short").isValid)
        #expect(!options("long enough", "").isValid)
        #expect(options("long enough", "other").hasMismatch)
        #expect(options("", "", encrypted: false).isValid)
        #expect(options("ignored", "", encrypted: false).effectivePassword == nil)
    }

    @Test func backupExportScreenDraws() async {
        let host = ViewHost(BackupExportView(), size: CGSize(width: 520, height: 700))
        await host.settle(0.4)
        #expect(host.drewContent)
    }
}
