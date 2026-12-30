import CoreSpotlight
import Foundation
import Observation
import OSLog
import SwiftData
import SwiftUI
import ProjectsCore
import ProjectsData
import UserNotifications

/// The composition root. Builds every service and coordinator exactly once, wires them together
/// and hands them to the view hierarchy through the environment. It contains no behaviour of its
/// own: opening the store is ``StoreLoader``'s job, launch and activation ``AppLifecycle``'s,
/// external changes ``ExternalChangeMerger``'s, heavy work ``BackgroundWork``'s, deleting with
/// undo ``TaskDeletion``'s and notification buttons ``NotificationActionHandler``'s.
///
/// Services are stored as protocols, so app code depends on their interface only.
@Observable
final class AppDependencies {
    let container: ModelContainer
    let storeURL: URL?
    let storeIssue: StoreIssue?
    let environment: ServiceEnvironment

    let workspaces: any WorkspaceServicing
    let projects: any ProjectServicing
    let tasks: any TaskServicing
    let templates: any TemplateServicing
    let dashboard: any DashboardServicing
    let trash: any TrashServicing
    let savedFilters: any SavedFilterServicing
    #if DEBUG
    /// Fills in-memory stores for tests and UI tests. Not part of release builds: the app starts empty.
    let seeder: DemoDataSeeder
    #endif

    let reminders: ReminderScheduler
    let spotlight: SpotlightIndexer
    let widgets: WidgetRefresher
    let sync: SyncMonitor
    let diagnostics: DiagnosticsStore

    let lifecycle: AppLifecycle
    let backgroundWork: BackgroundWork
    let deletion: TaskDeletion
    let notificationActions: NotificationActionHandler

    let appLock: AppLock
    let router = AppRouter()
    let errors = ErrorCenter()
    let toasts = ToastCenter()

    /// When derived values (statistics, "Today", "Overdue") have to be recomputed.
    let refresh: RefreshSignal

    private static let logger = Logger(subsystem: SharedConfiguration.logSubsystem, category: "app")

    // MARK: Construction

    /// Internal rather than private so tests can build a stack around a store with a problem.
    init(
        store: StoreLoader.LoadedStore,
        notificationCenter: NotificationCenterClient,
        searchIndex: SearchIndexClient,
        appLock: AppLock,
        now: @escaping @Sendable () -> Date = { .now }
    ) {
        self.appLock = appLock
        container = store.container
        storeURL = store.storeURL
        storeIssue = store.issue
        let context = store.container.mainContext
        // The history records the author, so changes from the widget can be told apart.
        context.author = StoreAuthor.app

        reminders = ReminderScheduler(center: notificationCenter, now: now)
        spotlight = SpotlightIndexer(index: searchIndex)
        widgets = WidgetRefresher()
        sync = SyncMonitor(initialState: store.syncState)
        diagnostics = DiagnosticsStore()
        // The signal only reads, so its dashboard service needs no observer; the observer in turn
        // reports every data change to the signal.
        let timeline = DashboardService(environment: ServiceEnvironment(context: context, now: now))
        let refresh = RefreshSignal(clock: now, nextChange: timeline.nextChange(after:))
        self.refresh = refresh
        let observer = PlatformTaskObserver(reminders: reminders, spotlight: spotlight, widgets: widgets, onChange: refresh.dataDidChange)

        environment = ServiceEnvironment(
            context: context,
            now: now,
            observer: observer,
            installation: SharedConfiguration.installation
        )
        let taskService = TaskService(environment: environment)
        workspaces = WorkspaceService(environment: environment)
        projects = ProjectService(environment: environment)
        tasks = taskService
        templates = TemplateService(environment: environment, taskService: taskService)
        dashboard = DashboardService(environment: environment)
        let trashService = TrashService(environment: environment)
        trash = trashService
        savedFilters = SavedFilterService(environment: environment)
        #if DEBUG
        seeder = DemoDataSeeder(environment: environment)
        #endif

        let merger = ExternalChangeMerger(
            context: context,
            consistency: ConsistencyService(environment: environment),
            observer: observer,
            // An in-memory store must not move the position of the real store.
            tokenStore: store.storeURL == nil ? .forInMemoryStore() : HistoryTokenStore(defaults: .standard),
            isEnabled: store.issue == nil
        )
        lifecycle = AppLifecycle(
            context: context,
            isStoreAvailable: store.issue == nil,
            reminders: reminders,
            spotlight: spotlight,
            widgets: widgets,
            diagnostics: diagnostics,
            merger: merger,
            trash: trashService,
            refresh: refresh
        )
        backgroundWork = BackgroundWork(
            store: BackgroundStore(container: store.container, installation: environment.installation),
            errors: errors,
            merger: merger,
            observer: observer,
            refresh: refresh
        )
        deletion = TaskDeletion(tasks: taskService, errors: errors, toasts: toasts)
        notificationActions = NotificationActionHandler(tasks: taskService, errors: errors, router: router)
    }

    /// Builds the dependencies of the running app. Called once by `ProjectsApp`.
    static func makeForLaunch() -> AppDependencies {
        if LaunchOptions.usesInMemoryStore {
            return makeInMemory(seed: LaunchOptions.seedDemoData)
        }
        return AppDependencies(
            store: StoreLoader.loadForLaunch(),
            notificationCenter: SystemNotificationCenter(),
            searchIndex: CSSearchableIndex.default(),
            appLock: AppLock()
        )
    }

    /// An isolated in-memory stack for UI tests, unit tests and previews.
    static func makeInMemory(
        seed: Bool,
        notificationCenter: NotificationCenterClient = InertNotificationCenter(),
        searchIndex: SearchIndexClient = InertSearchIndex(),
        appLock: AppLock? = nil
    ) -> AppDependencies {
        let dependencies = AppDependencies(
            store: StoreLoader.loadInMemory(),
            notificationCenter: notificationCenter,
            searchIndex: searchIndex,
            // Never the user's setting: a locked app would block every test.
            appLock: appLock ?? AppLock(defaults: UserDefaults(suiteName: "in-memory-app-lock-\(UUID().uuidString)") ?? .standard)
        )
        #if DEBUG
        if seed {
            do {
                try dependencies.seeder.seed()
            } catch {
                logger.error("Seeding sample data failed")
            }
        }
        #endif
        return dependencies
    }
}

/// A notification center that does nothing. Used where no real notifications may appear.
final class InertNotificationCenter: NotificationCenterClient {
    func authorizationStatus() async -> UNAuthorizationStatus { .denied }
    func requestAuthorization() async throws -> Bool { false }
    func add(_ request: UNNotificationRequest) async throws {}
    func removePendingRequests(withIdentifiers identifiers: [String]) {}
    func pendingRequestIdentifiers() async -> [String] { [] }
    func setCategories(_ categories: Set<UNNotificationCategory>) {}
}

/// A search index that does nothing.
final class InertSearchIndex: SearchIndexClient {
    func indexSearchableItems(_ items: [CSSearchableItem]) async throws {}
    func deleteSearchableItems(withIdentifiers identifiers: [String]) async throws {}
    func deleteAllSearchableItems() async throws {}
}
