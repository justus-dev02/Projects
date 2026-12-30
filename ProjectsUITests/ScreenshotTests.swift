import XCTest

// These flows use the tab bar of iPhone and iPad and swipe gestures; the Mac has its own tests
// (MacProjectsUITests).
#if os(iOS)
/// Walks through the main screens and attaches a screenshot of each one to the test report.
/// Used for visual review and App Store screenshots in every language of the test plan.
///
/// Skipped unless the environment variable `PROJECTS_SCREENSHOTS=1` is set, e.g.:
/// `TEST_RUNNER_PROJECTS_SCREENSHOTS=1 xcodebuild test -only-testing:ProjectsUITests/ScreenshotTests …`
final class ScreenshotTests: XCTestCase {
    override func setUpWithError() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["PROJECTS_SCREENSHOTS"] == "1", "Screenshots are only taken on request")
        continueAfterFailure = true
    }

    @MainActor
    func testCaptureMainScreens() {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-seed-demo-data"]
        app.launch()

        capture("01-Today", app)

        tab(1, in: app).tap()
        capture("02-Tasks", app)

        app.descendants(matching: .any)["task.row"].firstMatch.tap()
        capture("03-TaskDetail", app)
        app.swipeUp()
        capture("04-TaskDetail-More", app)

        tab(2, in: app).tap()
        capture("05-Workspaces", app)
        app.buttons["workspace.row"].firstMatch.tap()
        capture("06-Workspace", app)
        app.buttons["project.row"].firstMatch.tap()
        capture("07-Board", app)

        let modes = app.segmentedControls["project.viewMode"].buttons
        if modes.count == 5 {
            modes.element(boundBy: 1).tap()
            capture("08-List", app)
            modes.element(boundBy: 2).tap()
            capture("08b-Table", app)
            modes.element(boundBy: 3).tap()
            capture("09-Calendar", app)
            modes.element(boundBy: 4).tap()
            capture("10-Timeline", app)
            modes.element(boundBy: 0).tap()
        }

        tab(3, in: app).tap()
        capture("11-Templates", app)

        tab(4, in: app).tap()
        capture("12-Settings", app)

        // A fresh start shows the list again; the way back differs between iPhone and iPad.
        app.launch()
        tab(1, in: app).tap()
        app.buttons["tasks.new"].firstMatch.tap()
        capture("13-NewTask", app)
    }

    /// The symbols of the tabs, in order. They identify the tab buttons in the iPhone tab bar and
    /// in the floating tab bar at the top of the iPad, independent of the language.
    private static let tabSymbols = ["sun.max", "checklist", "folder", "square.on.square", "gearshape"]

    @MainActor
    private func tab(_ index: Int, in app: XCUIApplication) -> XCUIElement {
        if app.tabBars.firstMatch.exists {
            return app.tabBars.buttons.element(boundBy: index)
        }
        return app.buttons.matching(identifier: Self.tabSymbols[index]).firstMatch
    }

    @MainActor
    private func capture(_ name: String, _ app: XCUIApplication) {
        sleep(1)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
#endif

#if os(macOS)
import AppKit

/// The Mac App Store screenshots. Only the app's window is captured, never the desktop;
/// `scripts/screenshots.sh` puts it on a plain background in a size the App Store accepts.
final class MacScreenshotTests: XCTestCase {
    override func setUpWithError() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["PROJECTS_SCREENSHOTS"] == "1", "Screenshots are only taken on request")
        continueAfterFailure = false
    }

    @MainActor
    func testCaptureMainScreens() {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-seed-demo-data", "-large-window", "-appearance", "light"]
        app.launch()
        app.activate()
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 10))
        capture("01-Today", app)

        app.typeKey("2", modifierFlags: .command)
        let table = app.outlines["tasks.list"].firstMatch
        XCTAssertTrue(table.waitForExistence(timeout: 5))
        table.outlineRows.element(boundBy: 0).staticTexts.element(boundBy: 0).click()
        app.typeKey(.return, modifierFlags: [])
        XCTAssertTrue(app.buttons["taskDetail.edit"].waitForExistence(timeout: 5))
        capture("02-Tasks", app)
        app.typeKey("i", modifierFlags: [.command, .control])

        app.typeKey("3", modifierFlags: .command)
        app.buttons["workspace.row"].firstMatch.click()
        app.buttons["project.row"].firstMatch.click()
        capture("03-Board", app)

        app.typeKey("4", modifierFlags: .command)
        capture("04-Templates", app)
    }

    private var isInFront: Bool {
        NSWorkspace.shared.frontmostApplication?.bundleURL?.lastPathComponent == "Projects.app"
    }

    /// Keeps the run loop going, which `NSWorkspace` needs to notice that another app came to the front.
    private func wait(_ seconds: TimeInterval) {
        RunLoop.current.run(until: Date().addingTimeInterval(seconds))
    }

    @MainActor
    private func capture(_ name: String, _ app: XCUIApplication) {
        // The picture is a part of the screen: with another app in front it would show that app.
        for _ in 0..<10 where !isInFront {
            app.activate()
            wait(1)
        }
        wait(2)
        let wasInFront = isInFront
        let screenshot = app.windows.firstMatch.screenshot()
        wait(0.2)
        guard wasInFront, isInFront else {
            XCTFail("Another app is in front; do not use the Mac while the screenshots are taken")
            return
        }
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
#endif
