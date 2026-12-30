import SwiftData
import SwiftUI
import Testing
import ProjectsCore
import ProjectsData
@testable import Projects

/// Every screen is mounted in a real window against a real in-memory store and rendered in the
/// states a user can reach: empty, populated, archived, blocked, overdue, dark mode and the
/// largest accessibility text size. A screen must draw something, must not trap on any data
/// shape, and must show different content for different data.
@MainActor
@Suite("Screens", .serialized)
struct ViewRenderingTests {
    private func mount<Content: View>(
        _ content: Content,
        _ dependencies: AppDependencies,
        dark: Bool = false,
        largeText: Bool = false,
        size: CGSize = CGSize(width: 1_100, height: 900)
    ) -> ViewHost {
        ViewHost(
            NavigationStack { content.routeDestinations() },
            dependencies: dependencies,
            size: size,
            dark: dark,
            largeText: largeText
        )
    }

    private func setViewMode(_ mode: ProjectViewMode) {
        UserDefaults.standard.set(mode.rawValue, forKey: "project.viewMode")
    }

    private func emptyDependencies() -> AppDependencies {
        AppDependencies.makeInMemory(seed: false)
    }

    // MARK: Project views

    @Test("Every project view draws the populated project", arguments: ProjectViewMode.allCases)
    func projectViews(mode: ProjectViewMode) async throws {
        let fixture = try RichFixture()
        setViewMode(mode)
        defer { UserDefaults.standard.removeObject(forKey: "project.viewMode") }
        let host = mount(ProjectDetailView(projectID: fixture.project.id), fixture.dependencies)
        await host.settle(0.5)
        #expect(host.drewContent)
    }

    @Test("Project views also render the empty project and the project with custom statuses", arguments: ProjectViewMode.allCases)
    func projectViewsEmptyAndCustomColumns(mode: ProjectViewMode) async throws {
        let dependencies = emptyDependencies()
        let workspace = try dependencies.workspaces.create(name: "W")
        let project = try dependencies.projects.create(ProjectDraft(name: "Empty"), in: workspace)
        _ = try dependencies.projects.addColumn(to: project, name: "Waiting", status: .todo)
        _ = try dependencies.projects.addColumn(to: project, name: "QA", status: .review)
        setViewMode(mode)
        defer { UserDefaults.standard.removeObject(forKey: "project.viewMode") }
        let host = mount(ProjectDetailView(projectID: project.id), dependencies)
        await host.settle(0.4)
        #expect(host.drewContent)
        #expect(host.pixels() != nil)
    }

    @Test("A missing project shows the not-found screen")
    func missingProject() async throws {
        let host = mount(ProjectDetailView(projectID: UUID()), emptyDependencies())
        await host.settle()
        #expect(host.drewContent)
    }

    @Test("Project views in dark mode and with the largest text", arguments: [ProjectViewMode.board, .list, .table, .calendar, .timeline])
    func projectViewsAppearance(mode: ProjectViewMode) async throws {
        let fixture = try RichFixture()
        setViewMode(mode)
        defer { UserDefaults.standard.removeObject(forKey: "project.viewMode") }
        let dark = mount(ProjectDetailView(projectID: fixture.project.id), fixture.dependencies, dark: true)
        await dark.settle(0.4)
        let large = mount(ProjectDetailView(projectID: fixture.project.id), fixture.dependencies, largeText: true, size: CGSize(width: 390, height: 844))
        await large.settle(0.4)
        #expect(dark.drewContent)
        #expect(large.drewContent)
    }

    @Test("Different data produces a different picture")
    func dataChangesThePicture() async throws {
        let fixture = try RichFixture()
        setViewMode(.board)
        defer { UserDefaults.standard.removeObject(forKey: "project.viewMode") }
        let populated = mount(ProjectDetailView(projectID: fixture.project.id), fixture.dependencies)
        await populated.settle(0.4)
        let other = mount(ProjectDetailView(projectID: fixture.secondProject.id), fixture.dependencies)
        await other.settle(0.4)
        #expect(populated.pixels() != other.pixels())
    }

    // MARK: Tasks

    @Test("The task list renders every filter, sort and selection state")
    func taskList() async throws {
        let fixture = try RichFixture()
        let model = fixture.dependencies.makeTaskListModel()
        let host = mount(AllTasksView(model: model), fixture.dependencies)
        await host.settle(0.4)
        #expect(host.drewContent)

        for quick in QuickFilter.allCases {
            model.toggle(quick)
            await host.settle(0.15)
            model.toggle(quick)
        }
        for sort in TaskSortOption.allCases {
            model.sort = sort
            await host.settle(0.15)
        }
        model.filter = TaskFilter(searchText: "Rich", statuses: [.todo], priorities: [.urgent], due: .next7Days, includeCompleted: false)
        await host.settle(0.2)
        model.filter = TaskFilter(searchText: "nothing matches this")
        await host.settle(0.2)
        #expect(host.drewContent)

        model.filter = .all
        model.toggleSelecting()
        model.toggleSelection(of: fixture.richTask.id)
        model.toggleSelection(of: fixture.doneTask.id)
        await host.settle(0.2)
        #expect(host.drewContent)
        model.apply(fixture.savedFilter)
        await host.settle(0.2)
        #expect(model.appliedSavedFilterID == fixture.savedFilter.id)
    }

    @Test("The task list of an empty store")
    func taskListEmpty() async throws {
        let dependencies = emptyDependencies()
        let host = mount(AllTasksView(model: dependencies.makeTaskListModel()), dependencies, dark: true)
        await host.settle(0.3)
        #expect(host.drewContent)
    }

    @Test("The Mac task table and the bulk bar render with a selection")
    func tableAndBulkBar() async throws {
        let fixture = try RichFixture()
        let model = fixture.dependencies.makeTaskListModel()
        let tasks = [fixture.richTask, fixture.blockedTask, fixture.overdueTask, fixture.doneTask]
        model.toggleSelecting()
        model.toggleSelection(of: fixture.richTask.id)
        let bar = mount(BulkActionBar(model: model), fixture.dependencies)
        await bar.settle(0.2)
        #expect(bar.drewContent)
        #if os(macOS)
        let table = mount(MacTaskTable(tasks: tasks, model: model), fixture.dependencies)
        await table.settle(0.3)
        #expect(table.drewContent)
        #else
        #expect(tasks.count == 4)
        #endif
    }

    @Test("The filter sheet shows every criterion")
    func filterSheet() async throws {
        let fixture = try RichFixture()
        var filter = TaskFilter(
            statuses: [.todo, .review],
            priorities: [.high],
            labelIDs: [fixture.workspace.sortedLabels[0].id],
            due: .overdue,
            includeCompleted: false
        )
        let binding = Binding(get: { filter }, set: { filter = $0 })
        let host = mount(TaskFilterSheet(filter: binding), fixture.dependencies)
        await host.settle(0.3)
        #expect(host.drewContent)
        let dark = mount(TaskFilterSheet(filter: .constant(.all)), fixture.dependencies, dark: true)
        await dark.settle(0.3)
        #expect(dark.pixels() != host.pixels())
    }

    @Test("Saved filters can be managed")
    func savedFilters() async throws {
        let fixture = try RichFixture()
        let model = fixture.dependencies.makeTaskListModel()
        let saved = try fixture.dependencies.savedFilters.savedFilters()
        let host = mount(SavedFiltersManagerView(model: model, savedFilters: saved), fixture.dependencies)
        await host.settle(0.3)
        #expect(host.drewContent)
        let empty = mount(SavedFiltersManagerView(model: model, savedFilters: []), fixture.dependencies)
        await empty.settle(0.3)
        #if os(macOS)
        #expect(!saved.isEmpty)
        #expect(await host.settle(until: { host.listRowCount == saved.count }))
        #expect(await empty.settle(until: { empty.listRowCount == 0 }))
        #else
        #expect(await empty.settle(until: { empty.pixels() != host.pixels() }))
        #endif
    }

    // MARK: Task detail and editor

    @Test("The task detail renders every kind of task", arguments: ["rich", "blocked", "overdue", "done"])
    func taskDetail(kind: String) async throws {
        let fixture = try RichFixture()
        let task = switch kind {
        case "rich": fixture.richTask
        case "blocked": fixture.blockedTask
        case "overdue": fixture.overdueTask
        default: fixture.doneTask
        }
        let host = mount(TaskDetailView(taskID: task.id), fixture.dependencies, size: CGSize(width: 700, height: 1_600))
        await host.settle(0.5)
        #expect(host.drewContent)
        let dark = mount(TaskDetailView(taskID: task.id), fixture.dependencies, dark: true, largeText: true, size: CGSize(width: 390, height: 2_400))
        await dark.settle(0.4)
        #expect(dark.drewContent)
    }

    @Test("A missing task shows the not-found screen")
    func missingTask() async throws {
        let host = mount(TaskDetailView(taskID: UUID()), emptyDependencies())
        await host.settle()
        #expect(host.drewContent)
    }

    @Test("Every detail section renders with a fully equipped task and with a bare one")
    func detailSections() async throws {
        let fixture = try RichFixture()
        let bare = try fixture.dependencies.tasks.create(TaskDraft(title: "Bare"), in: fixture.secondProject)
        for task in [fixture.richTask, bare, fixture.blockedTask] {
            let model = fixture.dependencies.makeTaskDetailModel(for: task)
            let host = mount(
                ScrollView {
                    VStack {
                        TaskLabelsSection(model: model)
                        SubtasksSection(model: model)
                        DependenciesSection(model: model)
                        TaskPeopleSection(model: model)
                        QuestionsSection(model: model)
                        CustomFieldsSection(model: model)
                        CommentsSection(model: model)
                        ActivitySection(task: task)
                        AttachmentsSection(model: model)
                    }
                },
                fixture.dependencies,
                size: CGSize(width: 700, height: 2_400)
            )
            await host.settle(0.4)
            #expect(host.drewContent)
        }
    }

    @Test("The task editor in every mode", arguments: ["create", "createInProject", "edit"])
    func taskEditor(kind: String) async throws {
        let fixture = try RichFixture()
        let mode: TaskEditorView.Mode = switch kind {
        case "create": .create(projectID: nil)
        case "createInProject": .create(projectID: fixture.project.id)
        default: .edit(fixture.richTask.id)
        }
        let host = mount(TaskEditorView(mode: mode), fixture.dependencies, size: CGSize(width: 700, height: 1_200))
        await host.settle(0.4)
        #expect(host.drewContent)
        let missing = mount(TaskEditorView(mode: .edit(UUID())), fixture.dependencies)
        await missing.settle(0.2)
        #expect(missing.drewContent)
    }

    @Test("Task rows, badges and cards")
    func taskPieces() async throws {
        let fixture = try RichFixture()
        for task in [fixture.richTask, fixture.blockedTask, fixture.overdueTask, fixture.doneTask] {
            let host = mount(
                VStack(alignment: .leading) {
                    TaskColumnsHeader()
                    TaskRow(task: task)
                    TaskRow(task: task, showsProject: false)
                    BoardCard(task: task).frame(width: 280)
                    HStack {
                        CommentDot(task: task)
                        BlockedBadge(task: task)
                        BlockedBadge(task: task, showsText: false)
                        CompletionButton(task: task)
                        TaskContextMenu(task: task)
                    }
                },
                fixture.dependencies
            )
            await host.settle(0.25)
            #expect(host.drewContent)
        }
        let badges = mount(
            VStack {
                PeopleBadge(names: ["Ada", "Grace", "Linus", "Margaret", "Dennis"])
                PeopleBadge(names: ["Ada"], showsNames: true)
                PeopleBadge(names: [])
                PersonAvatar(name: "Ada Lovelace", size: 40)
                PersonAvatar(name: "", size: 40)
                QuestionsBadge(openCount: 0)
                QuestionsBadge(openCount: 3)
                PeopleEditorSection(names: ["Ada"], onAdd: { _ in true }, onRemove: { _ in })
            },
            fixture.dependencies
        )
        await badges.settle(0.25)
        #expect(badges.drewContent)
    }

    // MARK: Workspaces, projects, labels, fields

    @Test("The workspace list, detail and editor")
    func workspaces() async throws {
        let fixture = try RichFixture()
        let list = mount(WorkspaceListView(), fixture.dependencies)
        await list.settle(0.4)
        #expect(list.drewContent)
        let detail = mount(WorkspaceDetailView(workspaceID: fixture.workspace.id), fixture.dependencies)
        await detail.settle(0.4)
        #expect(detail.drewContent)
        let missing = mount(WorkspaceDetailView(workspaceID: UUID()), fixture.dependencies)
        await missing.settle(0.2)
        #expect(missing.drewContent)
        for id in [nil, fixture.workspace.id] as [UUID?] {
            let editor = mount(WorkspaceEditorView(workspaceID: id), fixture.dependencies)
            await editor.settle(0.3)
            #expect(editor.drewContent)
        }
        let empty = mount(WorkspaceListView(), emptyDependencies())
        await empty.settle(0.3)
        #expect(empty.pixels() != list.pixels())
    }

    @Test("The project editor, column editor, label manager and custom fields")
    func projectManagement() async throws {
        let fixture = try RichFixture()
        for mode in [ProjectEditorView.Mode.create(workspaceID: nil), .create(workspaceID: fixture.workspace.id), .edit(fixture.project.id)] {
            let host = mount(ProjectEditorView(mode: mode), fixture.dependencies)
            await host.settle(0.3)
            #expect(host.drewContent)
        }
        let column = try #require(fixture.project.sortedColumns.first)
        for target in [ColumnEditorView.Target.new(fixture.project), .edit(column)] {
            let host = mount(ColumnEditorView(target: target), fixture.dependencies)
            await host.settle(0.3)
            #expect(host.drewContent)
        }
        let labels = mount(LabelManagerView(workspaceID: fixture.workspace.id), fixture.dependencies)
        await labels.settle(0.3)
        #expect(labels.drewContent)
        let fields = mount(CustomFieldsManagerView(projectID: fixture.project.id), fixture.dependencies)
        await fields.settle(0.3)
        #expect(fields.drewContent)
        let noFields = mount(CustomFieldsManagerView(projectID: fixture.secondProject.id), fixture.dependencies)
        await noFields.settle(0.3)
        #expect(noFields.pixels() != fields.pixels())
    }

    // MARK: Dashboard, templates, trash, import, quick add

    @Test("The dashboard with data, without data and in dark mode")
    func dashboard() async throws {
        let fixture = try RichFixture()
        let populated = mount(DashboardView(), fixture.dependencies)
        await populated.settle(0.5)
        #expect(populated.drewContent)
        let empty = mount(DashboardView(), emptyDependencies())
        await empty.settle(0.4)
        #expect(empty.drewContent)
        #expect(empty.pixels() != populated.pixels())
        let dark = mount(DashboardView(), fixture.dependencies, dark: true, largeText: true, size: CGSize(width: 390, height: 1_800))
        await dark.settle(0.4)
        #expect(dark.drewContent)
        let card = mount(ProjectProgressCard(project: fixture.project, now: fixture.dependencies.environment.now()), fixture.dependencies)
        await card.settle(0.2)
        #expect(card.drewContent)
    }

    @Test("Templates and the template editor")
    func templates() async throws {
        let fixture = try RichFixture()
        let gallery = mount(TemplatesView(), fixture.dependencies)
        await gallery.settle(0.4)
        #expect(gallery.drewContent)
        for mode in [TemplateEditorView.Mode.create(workspaceID: nil), .create(workspaceID: fixture.workspace.id), .edit(fixture.template.id)] {
            let editor = mount(TemplateEditorView(mode: mode), fixture.dependencies)
            await editor.settle(0.3)
            #expect(editor.drewContent)
        }
        let empty = mount(TemplatesView(), emptyDependencies())
        await empty.settle(0.3)
        #expect(empty.drewContent)
    }

    @Test("The trash with entries and when empty")
    func trash() async throws {
        let fixture = try RichFixture()
        let full = mount(TrashView(model: fixture.dependencies.makeTrashModel()), fixture.dependencies)
        await full.settle(0.4)
        #expect(full.drewContent)
        let dependencies = emptyDependencies()
        let empty = mount(TrashView(model: dependencies.makeTrashModel()), dependencies)
        await empty.settle(0.3)
        #expect(empty.pixels() != full.pixels())
    }

    @Test("Quick add shows a plan for typed text")
    func quickAdd() async throws {
        let fixture = try RichFixture()
        let model = fixture.dependencies.makeQuickAddModel(projectID: fixture.project.id)
        let host = mount(QuickAddView(model: model), fixture.dependencies, size: CGSize(width: 600, height: 500))
        await host.settle(0.3)
        let before = host.pixels()
        model.text = "Send offer tomorrow 9am !high #bug @Ada"
        await host.settle(0.3)
        #expect(model.canAdd)
        #expect(host.pixels() != before)
        #if os(macOS)
        let menuBar = mount(MenuBarQuickAddView(), fixture.dependencies, size: CGSize(width: 400, height: 400))
        await menuBar.settle(0.3)
        #expect(menuBar.drewContent)
        #endif
    }

    @Test("The import screen offers both sources")
    func importScreen() async throws {
        let fixture = try RichFixture()
        let dependencies = fixture.dependencies
        // A stand-in for Apple Reminders: the real client would raise a system permission dialog.
        let model = ImportModel(
            backgroundWork: dependencies.backgroundWork,
            projects: dependencies.projects,
            reminders: StubRemindersClient(),
            errors: dependencies.errors,
            toasts: dependencies.toasts
        )
        let host = mount(ImportView(model: model), fixture.dependencies, size: CGSize(width: 700, height: 900))
        await host.settle(0.3)
        #expect(host.drewContent)
        let file = host.pixels()
        model.source = .reminders
        await host.settle(0.3)
        #expect(host.pixels() != file)
    }
}

extension AppDependencies {
    /// A stack that reports a store problem, so the root view takes its recovery branch.
    @MainActor
    static func makeInMemoryWithIssue() throws -> AppDependencies {
        let url = URL(filePath: "/tmp/none.store")
        let store = StoreLoader.LoadedStore(
            container: try PersistenceController.makeContainer(.inMemory),
            storeURL: url,
            issue: .couldNotOpen(storeURL: url),
            syncState: .disabled
        )
        return AppDependencies(store: store, notificationCenter: InertNotificationCenter(), searchIndex: InertSearchIndex(), appLock: AppLock())
    }
}

/// Apple Reminders without EventKit, so no test raises a permission dialog.
final class StubRemindersClient: RemindersClient {
    func requestAccess() async throws -> Bool { true }
    func lists() -> [ReminderList] { [ReminderList(id: "list", title: "Inbox")] }
    func reminders(inLists ids: Set<String>, includeCompleted: Bool) async -> [ImportedTask] { [ImportedTask(title: "Buy milk")] }
}
