import SwiftData
import SwiftUI
import Testing
import ProjectsCore
import ProjectsData
@testable import Projects

#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Mounts a SwiftUI view in a real (off-screen) window with the app's environment, so tests can
/// read what it shows and operate it the way VoiceOver would.
///
/// The accessibility tree is the source of truth for assertions: it contains exactly what a user
/// who cannot see the screen perceives (labels, values, buttons), and its actions run the same
/// closures as a tap or click.
@MainActor
final class ViewHost {
    struct Node {
        let label: String
        let value: String
        let role: String
        let identifier: String
        fileprivate let object: AnyObject
    }

    let dependencies: AppDependencies
    private let size: CGSize
    #if os(macOS)
    private let window: NSWindow
    private let controller: NSHostingController<AnyView>
    #else
    private let window: UIWindow
    private let controller: UIHostingController<AnyView>
    #endif

    /// - Parameters:
    ///   - dependencies: The stack the view runs against; a seeded in-memory stack by default.
    ///   - dark: Renders in the dark appearance.
    ///   - largeText: Renders with the largest accessibility text size.
    init(
        _ content: some View,
        dependencies: AppDependencies = AppDependencies.makeInMemory(seed: true),
        size: CGSize = CGSize(width: 1_100, height: 900),
        dark: Bool = false,
        largeText: Bool = false
    ) {
        self.dependencies = dependencies
        self.size = size
        let root = AnyView(
            content
                .environment(dependencies)
                .modelContainer(dependencies.container)
                .environment(\.colorScheme, dark ? .dark : .light)
                .environment(\.dynamicTypeSize, largeText ? .accessibility3 : .large)
        )
        #if os(macOS)
        controller = NSHostingController(rootView: root)
        window = NSWindow(
            contentRect: CGRect(origin: .zero, size: size),
            styleMask: [.titled, .resizable],
            backing: .buffered,
            defer: false
        )
        window.contentViewController = controller
        window.setContentSize(size)
        // SwiftUI builds its accessibility tree only for assistive clients; these switches make
        // the process behave as if one (VoiceOver, Voice Control) were connected.
        NSApp?.accessibilitySetValue(true as NSNumber, forAttribute: NSAccessibility.Attribute(rawValue: "AXEnhancedUserInterface"))
        NSApp?.accessibilitySetValue(true as NSNumber, forAttribute: NSAccessibility.Attribute(rawValue: "AXManualAccessibility"))
        window.orderBack(nil)
        #else
        controller = UIHostingController(rootView: root)
        window = UIWindow(frame: CGRect(origin: .zero, size: size))
        window.rootViewController = controller
        window.isHidden = false
        #endif
        layout()
    }

    deinit {
        #if os(macOS)
        MainActor.assumeIsolated { window.orderOut(nil) }
        #endif
    }

    // MARK: Time

    /// Lets the run loop work: queries load, animations settle, tasks finish.
    func settle(_ seconds: Double = 0.25) async {
        layout()
        // Queries load within a few run loop turns; the nominal time is an upper bound that
        // keeps the whole suite fast.
        let deadline = Date().addingTimeInterval(seconds * 0.4)
        while Date() < deadline {
            Self.spinRunLoop(0.02)
            await Task.yield()
        }
        layout()
    }

    nonisolated private static func spinRunLoop(_ seconds: Double) {
        RunLoop.current.run(until: Date().addingTimeInterval(seconds))
    }

    private func layout() {
        #if os(macOS)
        controller.view.frame = CGRect(origin: .zero, size: size)
        controller.view.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        #else
        controller.view.frame = CGRect(origin: .zero, size: size)
        controller.view.setNeedsLayout()
        controller.view.layoutIfNeeded()
        #endif
    }

    /// Settles until the condition holds, at most about `timeout` seconds. For content the system
    /// loads lazily, on machines of any speed.
    func settle(until condition: () -> Bool, timeout: Double = 10) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() {
            guard Date() < deadline else { return false }
            await settle(0.25)
        }
        return true
    }

    #if os(macOS)
    /// The rows of the first `List`, which is a table view on the Mac. Off-screen, they may not be
    /// drawn (seen on CI), so tests count them instead of comparing pictures.
    var listRowCount: Int? {
        func table(in view: NSView) -> NSTableView? {
            view as? NSTableView ?? view.subviews.lazy.compactMap(table(in:)).first
        }
        return table(in: controller.view)?.numberOfRows
    }
    #endif

    // MARK: Pixels

    /// The rendered pixels, or `nil` when the platform cannot draw the hierarchy.
    func pixels() -> Data? {
        layout()
        #if os(macOS)
        let view = controller.view
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
        view.cacheDisplay(in: view.bounds, to: rep)
        return rep.bitmapData.map { Data(bytes: $0, count: rep.bytesPerRow * rep.pixelsHigh) }
        #else
        let renderer = UIGraphicsImageRenderer(bounds: controller.view.bounds)
        let image = renderer.image { _ in
            controller.view.drawHierarchy(in: controller.view.bounds, afterScreenUpdates: true)
        }
        return image.pngData()
        #endif
    }

    /// `true` when something other than a single flat color was drawn.
    var drewContent: Bool {
        guard let data = pixels(), data.count > 16 else { return false }
        var seen = Set<UInt8>()
        for byte in data {
            seen.insert(byte)
            if seen.count > 2 { return true }
        }
        return false
    }

    // MARK: Reading

    /// Every accessibility element currently shown.
    var nodes: [Node] {
        var result: [Node] = []
        #if os(macOS)
        collect(from: controller.view, into: &result, depth: 0)
        #else
        collect(from: controller.view, into: &result, depth: 0)
        #endif
        return result
    }

    /// All labels and values as plain text, for `contains` assertions.
    var texts: [String] {
        nodes.flatMap { [$0.label, $0.value] }.filter { !$0.isEmpty }
    }

    func shows(_ text: String) -> Bool {
        texts.contains { $0.localizedCaseInsensitiveContains(text) }
    }

    func node(labelContaining text: String) -> Node? {
        nodes.first { $0.label.localizedCaseInsensitiveContains(text) }
    }

    func node(identifier: String) -> Node? {
        nodes.first { $0.identifier == identifier }
    }

    // MARK: Operating

    /// Presses the first element whose label contains `text`, like a tap, click or VoiceOver
    /// double tap. Returns `false` when there is no such element or it refused the action.
    @discardableResult
    func press(_ text: String) -> Bool {
        guard let node = node(labelContaining: text) else { return false }
        return activate(node)
    }

    @discardableResult
    func press(identifier: String) -> Bool {
        guard let node = node(identifier: identifier) else { return false }
        return activate(node)
    }

    @discardableResult
    func activate(_ node: Node) -> Bool {
        #if os(macOS)
        if let control = node.object as? NSControl {
            control.performClick(nil)
            return true
        }
        return (node.object as? any NSAccessibilityProtocol)?.accessibilityPerformPress() ?? false
        #else
        guard let object = node.object as? NSObject else { return false }
        return object.accessibilityActivate()
        #endif
    }

    // MARK: Traversal

    #if os(macOS)
    private func collect(from object: Any, into result: inout [Node], depth: Int) {
        guard depth < 60, let element = object as? NSObject, let access = object as? any NSAccessibilityProtocol else { return }
        let label = access.accessibilityLabel() ?? access.accessibilityTitle() ?? ""
        let value = (access.accessibilityValue() as? String) ?? ""
        let identifier = access.accessibilityIdentifier() ?? ""
        let role = access.accessibilityRole()?.rawValue ?? ""
        if !label.isEmpty || !value.isEmpty || !identifier.isEmpty {
            result.append(Node(label: label, value: value, role: role, identifier: identifier, object: element))
        }
        let children = access.accessibilityChildren()
        for child in children ?? [] {
            collect(from: child, into: &result, depth: depth + 1)
        }
        if let view = element as? NSView, children == nil {
            for subview in view.subviews {
                collect(from: subview, into: &result, depth: depth + 1)
            }
        }
    }
    #else
    private func collect(from object: Any, into result: inout [Node], depth: Int) {
        guard depth < 60, let element = object as? NSObject else { return }
        let label = element.accessibilityLabel ?? ""
        let value = element.accessibilityValue ?? ""
        let identifier = (element as? UIAccessibilityIdentification)?.accessibilityIdentifier ?? ""
        let role = element.accessibilityTraits.contains(.button) ? "button" : ""
        if !label.isEmpty || !value.isEmpty || !identifier.isEmpty {
            result.append(Node(label: label, value: value, role: role, identifier: identifier, object: element))
        }
        if let elements = element.accessibilityElements, !elements.isEmpty {
            for child in elements { collect(from: child, into: &result, depth: depth + 1) }
        } else if element.accessibilityElementCount() > 0, element.accessibilityElementCount() != NSNotFound {
            for index in 0..<element.accessibilityElementCount() {
                if let child = element.accessibilityElement(at: index) {
                    collect(from: child, into: &result, depth: depth + 1)
                }
            }
        }
        if let view = element as? UIView {
            for subview in view.subviews { collect(from: subview, into: &result, depth: depth + 1) }
        }
    }
    #endif
}

/// A seeded stack plus handles to its first project, task and workspace.
@MainActor
struct SeededApp {
    let dependencies: AppDependencies
    let workspace: Workspace
    let project: Project
    let task: TaskItem

    init() throws {
        dependencies = AppDependencies.makeInMemory(seed: true)
        let context = dependencies.container.mainContext
        let workspaces = try context.fetch(FetchDescriptor<Workspace>(sortBy: [SortDescriptor(\Workspace.createdAt)]))
        workspace = try #require(workspaces.first)
        project = try #require((workspace.projects ?? []).min { $0.name < $1.name })
        task = try #require(project.sortedColumns.flatMap(\.sortedTasks).first)
    }
}
