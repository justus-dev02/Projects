import SwiftData
import SwiftUI
import ProjectsCore
import ProjectsData
import ProjectsDesignSystem

/// Every task across all projects, with search, filters, sorting, paging and bulk actions.
/// The state and rules are ``TaskListModel``'s; this view lays them out.
struct AllTasksView: View {
    @Environment(AppDependencies.self) private var dependencies
    @Query(sort: [SortDescriptor(\SavedFilter.order), SortDescriptor(\SavedFilter.createdAt)])
    private var savedFilters: [SavedFilter]
    @State private var model: TaskListModel
    @State private var showsFilters = false
    @State private var showsSavedFilterManager = false
    @State private var asksFilterName = false
    @State private var filterName = ""
    @FocusState private var isSearchFocused: Bool

    init(model: @autoclosure @escaping () -> TaskListModel) {
        _model = State(wrappedValue: model())
    }

    var body: some View {
        @Bindable var model = model
        TaskListContent(
            model: model,
            descriptor: model.descriptor(now: dependencies.refresh.key.now, calendar: .current),
            listName: model.matchingSavedFilter(among: savedFilters)?.name
        )
        .navigationTitle("Tasks")
        .searchable(text: $model.filter.searchText, placement: searchPlacement, prompt: Text("Search tasks"))
        .searchFocused($isSearchFocused)
        .onChange(of: dependencies.router.searchFocusRequest) { isSearchFocused = true }
        .toolbar { toolbar }
        .safeAreaInset(edge: .bottom) {
            if !model.selection.isEmpty {
                BulkActionBar(model: model)
            }
        }
        .sheet(isPresented: $showsFilters) {
            TaskFilterSheet(filter: $model.filter)
                .lockCover()
        }
        .sheet(isPresented: $showsSavedFilterManager) {
            SavedFiltersManagerView(model: model, savedFilters: savedFilters)
                .lockCover()
        }
        .alert("Save Filter", isPresented: $asksFilterName) {
            TextField("Filter name", text: $filterName)
            Button("Cancel", role: .cancel) {}
            Button("Save") { model.saveCurrentFilter(named: filterName) }
        } message: {
            Text("Saves the current filters, search and sort order as a list.")
        }
    }

    /// Below the title on iPhone and iPad. In the iPad's toolbar, the search button would push "New
    /// Task" into the overflow menu when the tab titles are long (German).
    private var searchPlacement: SearchFieldPlacement {
        #if os(iOS)
        .navigationBarDrawer(displayMode: .automatic)
        #else
        .automatic
        #endif
    }

    /// Everything beyond "New Task" and "Filter", so the iPhone toolbar keeps three buttons:
    /// Quick Add, saved filters ("smart lists"), the sort order and the trash.
    private var moreMenu: some View {
        Menu {
            Button {
                dependencies.router.present(.quickAdd(projectID: nil))
            } label: {
                Label("Quick Add", systemImage: "text.badge.plus")
            }
            .accessibilityIdentifier("tasks.quickAdd")
            Section("Saved Filters") {
                ForEach(savedFilters) { saved in
                    Button {
                        model.apply(saved)
                    } label: {
                        if saved.id == model.matchingSavedFilter(among: savedFilters)?.id {
                            Label(saved.name, systemImage: "checkmark")
                        } else {
                            Label(saved.name, systemImage: saved.symbolName)
                        }
                    }
                    .disabled(saved.savedDefinition == nil)
                }
                Button {
                    filterName = ""
                    asksFilterName = true
                } label: {
                    Label("Save Current Filter…", systemImage: "plus")
                }
                .disabled(model.matchingSavedFilter(among: savedFilters) != nil)
                if let modified = model.modifiedSavedFilter(among: savedFilters) {
                    Button {
                        model.updateSavedFilter(modified)
                    } label: {
                        Label("Update “\(modified.name)”", systemImage: "arrow.triangle.2.circlepath")
                    }
                }
                if !savedFilters.isEmpty {
                    Button {
                        showsSavedFilterManager = true
                    } label: {
                        Label("Manage Saved Filters…", systemImage: "slider.horizontal.3")
                    }
                }
            }
            Section {
                Picker(selection: $model.sort) {
                    ForEach(TaskSortOption.allCases) { option in
                        Text(option.title).tag(option)
                    }
                } label: {
                    Label("Sort by", systemImage: "arrow.up.arrow.down")
                }
                .pickerStyle(.menu)
            }
            Divider()
            Button {
                dependencies.router.push(.trash)
            } label: {
                Label("Trash", systemImage: "trash")
            }
            .accessibilityIdentifier("tasks.trash")
        } label: {
            Label("More", systemImage: "ellipsis.circle")
        }
        .accessibilityIdentifier("tasks.more")
    }

    private var selectButton: some View {
        Button(model.isSelecting ? "Done" : "Select") {
            model.toggleSelecting()
        }
        .accessibilityIdentifier("tasks.select")
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            Button {
                dependencies.router.present(.newTask(projectID: nil))
            } label: {
                Label("New Task", systemImage: "plus")
            }
            .accessibilityIdentifier("tasks.new")
        }
        ToolbarItem {
            Button {
                showsFilters = true
            } label: {
                Label(
                    model.filter.activeCriteriaCount == 0 ? "Filter" : "Filter (\(model.filter.activeCriteriaCount))",
                    systemImage: model.filter.activeCriteriaCount == 0
                        ? "line.3.horizontal.decrease.circle"
                        : "line.3.horizontal.decrease.circle.fill"
                )
            }
            .accessibilityIdentifier("tasks.filter")
        }
        ToolbarItem {
            moreMenu
        }
        #if os(iOS)
        // The Mac table selects with ⌘- and ⇧-click, so the button is iOS only.
        ToolbarItem(placement: .topBarLeading) {
            selectButton
        }
        #endif
    }
}

/// The page with the tasks. A separate view so the `@Query` is rebuilt whenever the descriptor
/// changes (filter, sort, page size or the reference time, ``RefreshSignal/Key/now``).
///
/// Laid out like "Today": a header sentence, statistic tiles that double as quick filters, and
/// the tasks in a card. Wide pages show the tasks in aligned columns.
private struct TaskListContent: View {
    @Environment(AppDependencies.self) private var dependencies
    @Query private var tasks: [TaskItem]
    @State private var isWide = false
    @State private var summary = DashboardSummary.empty
    @Bindable var model: TaskListModel
    /// The name of the saved filter the list matches, shown as the small line of the header.
    let listName: String?

    init(model: TaskListModel, descriptor: FetchDescriptor<TaskItem>, listName: String?) {
        self.model = model
        self.listName = listName
        _tasks = Query(descriptor)
    }

    /// The store applies every filter criterion, so the page holds exactly the requested number
    /// of matching tasks and the extra one tells reliably whether another page exists.
    private var page: TaskListModel.Page {
        model.page(of: tasks)
    }

    var body: some View {
        #if os(macOS)
        macBody(page)
        #else
        pageBody(page)
        #endif
    }

    /// iPhone and iPad: the card page like "Today".
    private func pageBody(_ page: TaskListModel.Page) -> some View {
        PageScrollView(maxWidth: 1100) {
            PageHeader(eyebrow: eyebrow, title: headline)
            quickFilters
            if page.tasks.isEmpty {
                emptyState
                    .frame(maxWidth: .infinity, minHeight: 280)
            } else {
                taskCard(page)
            }
        }
        .pullToRefresh()
        .accessibilityIdentifier("tasks.list")
        .task(id: dependencies.refresh.key) {
            reloadSummary()
        }
    }

    private func reloadSummary() {
        summary = dependencies.errors.attempt { try dependencies.dashboard.summary() } ?? .empty
    }

    #if os(macOS)
    /// The Mac: a native table below the header. Arrow keys move the selection, ⌘- and ⇧-click
    /// select several tasks (the bulk action bar appears), Return or a double click opens a task,
    /// and the Delete key deletes the selection with undo.
    private func macBody(_ page: TaskListModel.Page) -> some View {
        VStack(alignment: .leading, spacing: TFSpacing.large) {
            PageHeader(eyebrow: eyebrow, title: headline)
            quickFilters
            if page.tasks.isEmpty {
                emptyState
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                MacTaskTable(tasks: page.tasks, model: model)
                    .tfCard(padding: 0)
                if page.hasMore {
                    Button("Load More") { model.loadMore() }
                        .frame(maxWidth: .infinity)
                        .accessibilityIdentifier("tasks.loadMore")
                }
            }
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(TFColor.background)
        .accessibilityIdentifier("tasks.list")
        .task(id: dependencies.refresh.key) {
            reloadSummary()
        }
    }
    #endif

    // MARK: Header

    private var eyebrow: Text {
        if let listName {
            return Text(listName)
        }
        let count = model.filter.refinementCount
        return count == 0 ? Text("All projects") : Text("\(count) filters active")
    }

    private var headline: Text {
        summary.openTasks == 0 ? Text("You're all caught up.") : Text("\(summary.openTasks) open tasks")
    }

    /// Tiles with live numbers. Tapping one filters the list; tapping it again clears the filter.
    private var quickFilters: some View {
        StatTileGrid {
            quickFilterTile(.open, title: "Open", value: summary.openTasks, systemImage: "circle", tint: TFColor.accent)
            quickFilterTile(.dueToday, title: "Due today", value: summary.dueToday, systemImage: "sun.max", tint: .orange)
            quickFilterTile(.overdue, title: "Overdue", value: summary.overdue, systemImage: "exclamationmark.circle", tint: TFColor.danger)
            quickFilterTile(.inProgress, title: "In Progress", value: summary.inProgress, systemImage: "circle.lefthalf.filled", tint: .blue)
        }
    }

    private func quickFilterTile(
        _ quickFilter: QuickFilter,
        title: LocalizedStringKey,
        value: Int,
        systemImage: String,
        tint: Color
    ) -> some View {
        FilterStatTile(
            title: title, value: value, systemImage: systemImage, tint: tint,
            isSelected: model.isActive(quickFilter)
        ) {
            model.toggle(quickFilter)
        }
    }

    // MARK: Tasks

    private func taskCard(_ page: TaskListModel.Page) -> some View {
        CardSection(
            title: Text("\(page.tasks.count) tasks"),
            subtitle: Text("Sort order: \(model.sort.title)")
        ) {
            if isWide {
                TaskColumnsHeader()
                    .padding(.leading, model.isSelecting ? TaskColumn.completionButton + TFSpacing.medium : 0)
                    .padding(.bottom, TFSpacing.small)
                Divider()
            }
            LazyCardRows(data: page.tasks) { task in
                row(for: task)
            }
            if page.hasMore {
                CardDivider()
                Button("Load More") { model.loadMore() }
                    .buttonStyle(.borderless)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, TFSpacing.small)
                    .accessibilityIdentifier("tasks.loadMore")
            }
        }
        // Measured on the card, so the columns appear exactly when the card is wide enough.
        .adaptiveTaskRows($isWide)
    }

    @ViewBuilder
    private func row(for task: TaskItem) -> some View {
        Group {
            if model.isSelecting {
                let isSelected = model.selection.contains(task.id)
                Button {
                    model.toggleSelection(of: task.id)
                } label: {
                    HStack(spacing: TFSpacing.medium) {
                        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                            .font(.title3)
                            .foregroundStyle(isSelected ? TFColor.accent : .secondary)
                            .frame(width: TaskColumn.completionButton)
                            .accessibilityHidden(true)
                        TaskRow(task: task)
                    }
                }
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            } else {
                NavigationLink(value: Route.task(task.id)) {
                    TaskRow(task: task)
                }
            }
        }
        .buttonStyle(.plain)
        .pointerHighlight()
        .taskSwipeActions(task, isEnabled: !model.isSelecting)
        .contextMenu {
            TaskContextMenu(task: task)
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        if !model.filter.trimmedSearchText.isEmpty {
            ContentUnavailableView.search(text: model.filter.trimmedSearchText)
        } else if !model.filter.isDefault {
            ContentUnavailableView("No Matching Tasks", systemImage: "line.3.horizontal.decrease.circle", description: Text("Change or reset the filters."))
        } else {
            ContentUnavailableView("No Open Tasks", systemImage: "checkmark.circle", description: Text("Tasks from all projects appear here."))
        }
    }
}
