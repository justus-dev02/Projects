# Architecture

## Goals

1. **Correct data.** Invariants (a task's status matches its board column, deleting a comment never deletes anything else) are enforced in one place and covered by tests.
2. **Testable logic without a simulator.** Business rules live in a Swift package and run with `swift test` in seconds.
3. **Idiomatic SwiftUI.** Views read with `@Query` and stay reactive. Values no `@Query` can keep current (dashboard counts, everything that compares with "now") are recomputed on one explicit signal, `RefreshSignal`, which fires on every data change *and* when time makes them stale (midnight, clock or time zone change, the next task becoming overdue). There is no other cache.
4. **One app for iPhone, iPad and Mac** with platform conventions (tab bar vs. sidebar, menus and shortcuts on macOS).

## Modules

```mermaid
graph TD
    App[Projects app target] --> Data[ProjectsData]
    App --> DS[ProjectsDesignSystem]
    App --> Core[ProjectsCore]
    Widget[ProjectsWidgets extension] --> Data
    Widget --> DS
    Shared[Shared folder: intents, store access] -.compiled into.-> App
    Shared -.compiled into.-> Widget
    Data --> Core
    DS --> Core
```

| Module | Contains | Depends on | Isolation |
|---|---|---|---|
| `ProjectsCore` | Enums (`TaskStatus`, `TaskPriority` …), `TaskFilter`, `RecurrenceRule`, `DependencyGraph`, `CalendarGrid`, `TimelineLayout`, `TaskStatistics`, `DeepLink`, `BackupDocument`, `BackupArchive`, `CSVWriter`, `CSVReader`, `TaskImportParser`, `QuickAddParser`, `SavedFilterDefinition`, `TrashPolicy`, `ProjectsError` | Foundation | nonisolated, `Sendable` value types |
| `ProjectsData` | SwiftData schema (`SchemaV1`–`SchemaV3`), migration plan, `PersistenceController`, services and their role protocols (`TaskEditing`, `TaskWorkflow` …), task placement and people rules, `TaskQueries`/`ProjectQueries` (archive scope), trash, saved filters, import, quick add, backup, sample data (debug builds only, for tests) | Core, SwiftData | nonisolated (`BackgroundStore` is a model actor) |
| `ProjectsDesignSystem` | Color/spacing tokens, badges, chips, progress, pickers, `FlowLayout` | Core, SwiftUI | `MainActor` |
| App (`Projects/`) | Composition root, router, features, platform integrations, App Intents | all modules | `MainActor` |
| `Shared/` | Store access for extensions, `TaskEntity`, `ToggleTaskCompletionIntent` | Data | – |
| `ProjectsWidgets` | "Today" widget | Data, DS | `MainActor` |

## Data flow

```
View ──@Query──────────────▶ SwiftData (reads, reactive)
View ──dependencies.tasks──▶ any TaskServicing (TaskService) ──▶ ModelContext.save()
                                     │
                                     └─▶ TaskChangeObserving
                                           └─▶ PlatformTaskObserver
                                                 ├─ ReminderScheduler (local notifications)
                                                 ├─ SpotlightIndexer
                                                 ├─ WidgetRefresher
                                                 └─ RefreshSignal.dataDidChange() (statistics)
```

- **Reading**: list screens build `FetchDescriptor`s through `TaskQueries`, so filtering (labels included, as a subquery), sorting and paging run in SQLite and every page holds exactly the requested number of matching tasks. Detail screens take an identifier and resolve it with `@Query`, which makes deep links work and shows "not found" if something was deleted on another device.
- **Writing**: services are the only code that mutates models. They validate input (`Validation`), maintain invariants, record `ActivityEntry`s, save, roll back on failure and report a `ProjectsError`. A task's status and column change only through `TaskItem+Placement.swift` ([ADR 0007](adr/0007-task-status-and-column.md)); new tasks are built in one place (`TaskService.insertTask`), restored ones in another (`TaskItem.insert(from:…)`).
- **Errors**: every service error is a `ProjectsError` with a localized description and recovery suggestion. Views call `dependencies.errors.perform { … }`; the root view shows one alert. Unexpected errors are logged with `os.Logger` and shown generically.

## Composition root

`AppDependencies` builds every service and coordinator once, wires them and is injected with `.environment(_:)`; views never construct services. It has no behaviour of its own:

| Type | Responsibility |
|---|---|
| `StoreLoader` | Opens the store: App Group store with iCloud if enabled and available, local fallback, in-memory store plus `StoreIssue` (recovery screen) as last resort |
| `AppLifecycle` | Launch and "became active": repair, merge, reminders, widgets, Spotlight |
| `ExternalChangeMerger` | Merges changes of the widget, the background store and iCloud, then repairs and notifies the platform integrations |
| `BackgroundWork` | Backups, imports, CSV and attachments on `BackgroundStore` |
| `AppLock` | Optional lock: when to hide and unlock the app. `AppLockWindows` (iOS) and `.lockCover()` show it ([ADR 0011](adr/0011-privacy-and-encryption.md)) |
| `TaskDeletion` | Delete with undo (toast and window undo manager) |
| `NotificationActionHandler` | "Mark as Done", "Remind Me in 1 Hour" and taps on reminders |
| `RefreshSignal` | When derived values are stale: data changes and passing time (midnight, clock change, next due date). Views use its `key` as `task(id:)` trigger and its `key.now` in queries |

Services are stored as protocols, declared in `ProjectsData` as small roles: `TaskEditing`, `TaskWorkflow`, `TaskBulkEditing`, `TaskDeleting`, `TaskContentEditing`, `TaskCollaborating` for tasks, `ProjectEditing`, `BoardEditing`, `CustomFieldEditing` for projects. `TaskServicing` and `ProjectServicing` are their compositions and are what `AppDependencies` stores. Every other consumer names only its roles – `TaskDeletion` takes `any TaskDeleting`, `NotificationActionHandler` `any TaskWorkflow`, App Intents (`IntentContext`) `any TaskEditing & TaskWorkflow` – so a fake implements a handful of methods, not forty (`FakeTaskService`). `AppDependencies.makeInMemory(seed:)` with fake notification and search clients covers the wiring end to end.

## Feature models

Screens with rules of their own have an `@Observable` model next to the view
(`Features/Tasks/TaskListModel.swift`, `TaskDetailModel.swift`). The model holds input state
(filter, paging, selection, text fields being edited) and the decisions a view should not make
(which tasks may block this one, how a number is parsed, which tasks a bulk action reaches). The
view keeps reading model objects and `@Query` results directly, so it stays reactive; it calls the
model for every change.

`AppDependencies+Features.swift` builds the models and hands each one only the service roles it
uses (`TaskListModel`: `TaskLookup & TaskBulkEditing` and `TaskDeletion`; `TaskDetailModel`:
workflow, content, collaboration). Views create their model once with
`State(wrappedValue:)`. Models are tested in `ProjectsTests` against an in-memory stack.

Simple screens that only forward single calls (editors, managers) call the services directly; a
model is added when a screen gains logic worth testing.

## Navigation

`AppRouter` owns the selected section, one `[Route]` path per section and the global sheet. Routes contain identifiers only. `DeepLink` (`projects://task/<id>`) is used by widgets, notifications, Spotlight, App Intents and "Share Link", and handled in one place.

## Persistence

See [ADR 0002](adr/0002-persistence-and-sync.md): CloudKit-compatible schema (defaults everywhere, optional relationships with explicit inverses, no unique constraints), parent-to-child cascades only, `VersionedSchema` + `SchemaMigrationPlan`, App Group store shared with the widget.

## Threads, processes and consistency

See [ADR 0006](adr/0006-concurrency-processes-and-identity.md).

- **Main context** (author `app`): views and the services in `AppDependencies`.
- **`BackgroundStore`** (a `ModelActor`, author `app.background`): backups, imports, CSV,
  attachments. Returns the affected task IDs for reminders, Spotlight and widgets.
- **Widget extension** (author `widget`): reads the store and completes tasks through an intent, then
  posts `StoreChangeSignal`.
- **`ExternalChangeReader`** brings changes of other authors into the main context (launch, becoming
  active, signal); **`ConsistencyService`** then restores the board invariants. It never changes a
  status, only where a task lies ([ADR 0007](adr/0007-task-status-and-column.md)).
- **Sort keys** are sparse (`SparseOrder`), so a move writes one task.

## Testing strategy

| Layer | Tool | What is tested |
|---|---|---|
| Core | Swift Testing, parameterized | Rules and edge cases (month-end recurrence, Monday/Sunday week start, cycle detection, CSV escaping, deep link parsing) |
| Data | Swift Testing, in-memory store, fixed clock & calendar | Every delete rule, board/status invariants and an idempotent repair, recurrence, undo, backup round-trip, store predicate == reference filter including labels (property-style), full pages with label filters, performance with 10k tasks |
| Design system | Snapshot tests (`ImageRenderer`, no dependency), unit tests | Components in light/dark, hex parsing, WCAG contrast |
| App | Swift Testing with fakes | Coordinators against a fake `TaskServicing` (notification actions, delete with undo), router, reminders, Spotlight, error presentation; wiring with an in-memory stack |
| UI | XCUITest via test plan in English and German | Create, complete, delete + undo, workspace → project → board, dashboard; launch time metric |
