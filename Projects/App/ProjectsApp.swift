import AppIntents
import SwiftData
import SwiftUI
import UserNotifications

/// The composition root of the process: creates the dependencies once and hands them to the views
/// (environment), App Intents (`AppDependencyManager`) and notification handling (delegate).
@main
struct ProjectsApp: App {
    #if os(iOS)
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    #else
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    #endif

    /// The main window, so the menu bar item can open it again after it was closed.
    static let mainWindowID = "main"

    private let dependencies: AppDependencies
    /// Kept alive here because the notification center holds its delegate weakly.
    private let notificationResponder: NotificationResponder
    #if os(iOS)
    private let lockWindows: AppLockWindows
    #endif

    init() {
        #if DEBUG
        CloudSchemaInitializer.runIfRequested()
        #endif
        let dependencies = AppDependencies.makeForLaunch()
        self.dependencies = dependencies
        notificationResponder = NotificationResponder(actions: dependencies.notificationActions)
        // Set before launch finishes, so a tap on a notification that launches the app is delivered.
        UNUserNotificationCenter.current().delegate = notificationResponder

        #if os(iOS)
        lockWindows = AppLockWindows(lock: dependencies.appLock)
        #endif
        dependencies.appLock.startObserving()

        let router = dependencies.router
        let context = IntentContext(
            environment: dependencies.environment,
            tasks: dependencies.tasks,
            projects: dependencies.projects,
            dashboard: dependencies.dashboard
        ) { link in
            router.handle(link)
        }
        AppDependencyManager.shared.add(dependency: context)
    }

    var body: some Scene {
        WindowGroup(id: Self.mainWindowID) {
            RootView()
                .environment(dependencies)
                .modelContainer(dependencies.container)
                #if os(macOS)
                .frame(minWidth: LaunchOptions.usesLargeWindow ? 1_280 : 900, minHeight: LaunchOptions.usesLargeWindow ? 760 : 600)
                #endif
        }
        .commands {
            AppCommands(router: dependencies.router, lock: dependencies.appLock)
        }

        #if os(macOS)
        // Always inserted: `isInserted:` bound to `@AppStorage` rebuilds the main menu in an endless
        // loop while the app is active. Users hide it in System Settings › Menu Bar.
        MenuBarExtra("Quick Add", systemImage: "checklist") {
            MenuBarQuickAddView()
                .lockCover()
                .environment(dependencies)
                .modelContainer(dependencies.container)
        }
        .menuBarExtraStyle(.window)

        Settings {
            NavigationStack {
                SettingsView()
            }
            .frame(width: 520, height: 640)
            .lockCover()
            .environment(dependencies)
            .modelContainer(dependencies.container)
        }
        #endif
    }
}
