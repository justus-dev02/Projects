#if os(iOS)
import SwiftUI
import UIKit

/// Shows ``LockView`` in a window above everything else in each scene, so it also covers sheets,
/// alerts and previews. Unsaved input below it is kept.
final class AppLockWindows {
    private let lock: AppLock
    private var windows: [UIWindow] = []
    private var observer: (any NSObjectProtocol)?

    init(lock: AppLock) {
        self.lock = lock
        lock.onCoverChange = { [weak self] _ in self?.update() }
        observer = NotificationCenter.default.addObserver(forName: UIScene.willConnectNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.update() }
        }
    }

    func update() {
        guard lock.coversContent else {
            windows.forEach { $0.isHidden = true }
            windows = []
            return
        }
        // Closes the keyboard, which has a window above this one.
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        let covered = windows.compactMap(\.windowScene)
        for scene in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) where !covered.contains(scene) {
            let window = UIWindow(windowScene: scene)
            window.windowLevel = .alert + 1
            window.rootViewController = UIHostingController(rootView: LockView(lock: lock))
            window.isHidden = false
            windows.append(window)
        }
    }
}
#endif
