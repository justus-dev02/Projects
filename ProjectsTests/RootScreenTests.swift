import SwiftUI
import Testing
import ProjectsCore
import ProjectsData
@testable import Projects

/// The window content: every section, every sheet, errors, toasts and the recovery screen.
@MainActor
@Suite("Root and utility screens", .serialized)
struct RootScreenTests {
    private func mount<Content: View>(_ content: Content, _ dependencies: AppDependencies, size: CGSize = CGSize(width: 1_100, height: 900)) -> ViewHost {
        ViewHost(NavigationStack { content.routeDestinations() }, dependencies: dependencies, size: size)
    }

    // MARK: Settings, onboarding, recovery, diagnostics

    @Test("Settings, diagnostics, onboarding and the recovery screen")
    func utilityScreens() async throws {
        let fixture = try RichFixture()
        let settings = mount(SettingsView(), fixture.dependencies, size: CGSize(width: 520, height: 1_400))
        await settings.settle(0.4)
        #expect(settings.drewContent)
        let diagnostics = mount(DiagnosticsView(), fixture.dependencies)
        await diagnostics.settle(0.3)
        #expect(diagnostics.drewContent)
        let onboarding = mount(OnboardingView(onFinish: {}), fixture.dependencies, size: CGSize(width: 500, height: 800))
        await onboarding.settle(0.3)
        #expect(onboarding.drewContent)
        let recovery = mount(StoreRecoveryView(issue: .couldNotOpen(storeURL: URL(filePath: "/tmp/default.store"))), fixture.dependencies)
        await recovery.settle(0.3)
        #expect(recovery.drewContent)
        let notFound = mount(NotFoundView(title: "Task Not Found"), fixture.dependencies)
        await notFound.settle(0.2)
        #expect(notFound.drewContent)
    }

    // MARK: Root

    @Test("The root view shows every section", arguments: AppRouter.Section.allCases)
    func rootSections(section: AppRouter.Section) async throws {
        UserDefaults.standard.set(true, forKey: "hasCompletedOnboarding")
        defer { UserDefaults.standard.removeObject(forKey: "hasCompletedOnboarding") }
        let fixture = try RichFixture()
        fixture.dependencies.router.show(section)
        let host = ViewHost(RootView(), dependencies: fixture.dependencies)
        await host.settle(0.6)
        #expect(host.drewContent)
    }

    @Test("The root view presents every sheet, errors and toasts", arguments: 0..<11)
    func rootSheets(index: Int) async throws {
        UserDefaults.standard.set(true, forKey: "hasCompletedOnboarding")
        defer { UserDefaults.standard.removeObject(forKey: "hasCompletedOnboarding") }
        let fixture = try RichFixture()
        let sheets: [AppSheet] = [
            .newTask(projectID: nil), .quickAdd(projectID: fixture.project.id), .editTask(fixture.richTask.id),
            .newWorkspace, .editProject(fixture.secondProject.id), .editWorkspace(fixture.workspace.id), .newProject(workspaceID: nil),
            .editProject(fixture.project.id), .newTemplate(workspaceID: nil), .editTemplate(fixture.template.id),
            .newTask(projectID: fixture.project.id),
        ]
        let host = ViewHost(RootView(), dependencies: fixture.dependencies)
        await host.settle(0.4)
        fixture.dependencies.router.present(sheets[index])
        await host.settle(0.6)
        #expect(fixture.dependencies.router.sheet == sheets[index])
        fixture.dependencies.errors.present(ProjectsError.dependencyCycle)
        fixture.dependencies.toasts.show("Saved", actionTitle: "Undo") {}
        await host.settle(0.3)
        #expect(fixture.dependencies.errors.current != nil)
        #expect(host.drewContent)
    }

    @Test("The root view shows the recovery screen when the store could not be opened")
    func rootRecovery() async throws {
        let dependencies = try AppDependencies.makeInMemoryWithIssue()
        let host = ViewHost(RootView(), dependencies: dependencies)
        await host.settle(0.4)
        #expect(host.drewContent)
    }
}
