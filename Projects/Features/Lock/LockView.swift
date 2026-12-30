import SwiftUI
import ProjectsDesignSystem

/// Hides the app while it is locked or shown in the app switcher.
struct LockView: View {
    let lock: AppLock

    var body: some View {
        VStack(spacing: TFSpacing.large) {
            Image(systemName: "lock.fill")
                .font(.largeTitle)
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
            if lock.isLocked {
                Text("Projects is locked")
                    .font(.headline)
                Button("Unlock") {
                    Task { await lock.unlock() }
                }
                .buttonStyle(.glassProminent)
                .disabled(lock.isAuthenticating)
                .accessibilityIdentifier("lock.unlock")
            }
        }
        .padding(TFSpacing.large)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(TFColor.background)
        .tint(TFColor.accent)
        .accessibilityAddTraits(.isModal)
    }
}

extension View {
    /// Covers a window or sheet with ``LockView`` while the app is locked. Every window needs it;
    /// sheets need it on the Mac, where they are windows of their own (on iOS ``AppLockWindows``
    /// covers them).
    func lockCover() -> some View {
        modifier(LockCover())
    }
}

private struct LockCover: ViewModifier {
    @Environment(AppDependencies.self) private var dependencies

    func body(content: Content) -> some View {
        let lock = dependencies.appLock
        content
            .disabled(lock.coversContent)
            .accessibilityHidden(lock.coversContent)
            .overlay {
                if lock.coversContent {
                    LockView(lock: lock)
                        .ignoresSafeArea()
                }
            }
    }
}
