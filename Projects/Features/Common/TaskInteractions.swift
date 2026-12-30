import SwiftUI
import ProjectsData
import ProjectsDesignSystem
#if os(iOS)
import UIKit
#endif

// Platform conventions for task rows and cards: how a task opens, hover feedback for pointers,
// swipe actions on iPhone and iPad, and pull to refresh.

/// Opens a task: on iPhone and iPad by pushing its detail page, on the Mac in the inspector
/// next to the list, so the list stays visible (``AppRouter/inspectedTaskID``).
struct TaskLink<Label: View>: View {
    @Environment(AppDependencies.self) private var dependencies
    let taskID: UUID
    @ViewBuilder var label: Label

    var body: some View {
        #if os(macOS)
        Button {
            dependencies.router.inspect(taskID)
        } label: {
            label
        }
        #else
        NavigationLink(value: Route.task(taskID)) {
            label
        }
        #endif
    }
}

extension View {
    /// A light highlight while the pointer is over the view: a trackpad or mouse on iPad, and the Mac.
    func pointerHighlight(cornerRadius: CGFloat = TFRadius.small) -> some View {
        modifier(PointerHighlight(cornerRadius: cornerRadius))
    }

    /// Pull to refresh on iPhone and iPad: merges changes from the widget and other devices and
    /// computes the time-dependent lists again (``AppLifecycle/refreshPlatformState()``).
    func pullToRefresh() -> some View {
        modifier(PullToRefresh())
    }

    /// Swipe right to complete and swipe left to delete, like Mail and Reminders. The rows of this
    /// app live in cards instead of a `List`, so they cannot use `swipeActions`. Both actions are
    /// also in the context menu and the VoiceOver actions of the row. No effect on the Mac.
    func taskSwipeActions(_ task: TaskItem, isEnabled: Bool = true) -> some View {
        #if os(iOS)
        modifier(TaskSwipeActions(task: task, isEnabled: isEnabled))
        #else
        self
        #endif
    }
}

private struct PointerHighlight: ViewModifier {
    let cornerRadius: CGFloat
    #if os(macOS)
    @State private var isHovered = false
    #endif

    func body(content: Content) -> some View {
        #if os(macOS)
        // An overlay, so it also shows on opaque cards; it never takes clicks.
        content
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius)
                    .fill(TFColor.accent.opacity(isHovered ? 0.06 : 0))
                    .padding(.horizontal, -TFSpacing.xSmall)
                    .allowsHitTesting(false)
            }
            .onHover { isHovered = $0 }
            .animation(.easeOut(duration: 0.12), value: isHovered)
        #else
        content
            .contentShape(.hoverEffect, .rect(cornerRadius: cornerRadius))
            .hoverEffect(.highlight)
        #endif
    }
}

#if os(macOS)
extension View {
    /// Edit ▸ Paste while this view has focus: copied tasks and lines of text become tasks in
    /// `column` (`nil`: the project's first "To Do" column).
    func taskPasteDestination(project: Project, column: BoardColumn?) -> some View {
        modifier(TaskPasteDestination(project: project, column: column))
    }
}

private struct TaskPasteDestination: ViewModifier {
    @Environment(AppDependencies.self) private var dependencies
    let project: Project
    let column: BoardColumn?

    func body(content: Content) -> some View {
        content.pasteDestination(for: PastedTasks.self) { items in
            let paster = TaskPaster(tasks: dependencies.tasks)
            let created = dependencies.errors.attempt { try paster.paste(items, into: project, column: column) } ?? []
            if !created.isEmpty {
                dependencies.toasts.show(String(localized: "\(created.count) tasks pasted", comment: "Toast after pasting tasks"))
            }
        }
    }
}
#endif

private struct PullToRefresh: ViewModifier {
    @Environment(AppDependencies.self) private var dependencies

    func body(content: Content) -> some View {
        #if os(iOS)
        content.refreshable {
            await dependencies.lifecycle.refreshPlatformState()
        }
        #else
        content
        #endif
    }
}

#if os(iOS)
private struct TaskSwipeActions: ViewModifier {
    @Environment(AppDependencies.self) private var dependencies
    @Environment(\.undoManager) private var undoManager
    let task: TaskItem
    let isEnabled: Bool

    @State private var offset: CGFloat = 0
    @State private var width: CGFloat = 320

    /// Releasing the row beyond this distance runs the action.
    private var threshold: CGFloat { min(120, width * 0.35) }
    private var isPastThreshold: Bool { abs(offset) >= threshold }

    func body(content: Content) -> some View {
        content
            .background(TFColor.surface.opacity(offset == 0 ? 0 : 1))
            .offset(x: offset)
            .background { actionBackground }
            .clipShape(.rect(cornerRadius: TFRadius.small))
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .gesture(HorizontalPan(isEnabled: isEnabled, onChanged: track, onEnded: finish))
            .sensoryFeedback(.impact(weight: .medium), trigger: isPastThreshold) { _, isPast in isPast }
            .accessibilityAction(named: Text("Delete")) {
                dependencies.deletion.delete([task], undoManager: undoManager)
            }
    }

    @ViewBuilder
    private var actionBackground: some View {
        if offset > 0 {
            swipeLabel(
                task.isCompleted ? "arrow.uturn.backward.circle" : "checkmark.circle",
                tint: task.isCompleted ? TFColor.accent : TFColor.success,
                alignment: .leading
            )
        } else if offset < 0 {
            swipeLabel("trash", tint: TFColor.danger, alignment: .trailing)
        }
    }

    private func swipeLabel(_ systemImage: String, tint: Color, alignment: Alignment) -> some View {
        tint.opacity(isPastThreshold ? 1 : 0.75)
            .overlay(alignment: alignment) {
                Image(systemName: systemImage)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.white)
                    .scaleEffect(isPastThreshold ? 1.15 : 1)
                    .padding(.horizontal, TFSpacing.large)
            }
            .animation(.snappy(duration: 0.15), value: isPastThreshold)
            .accessibilityHidden(true)
    }

    private func track(_ translation: CGFloat) {
        // A blocked task cannot be completed, so the row only gives a little.
        let canComplete = task.isCompleted || !task.isBlocked
        offset = translation > 0 && !canComplete ? min(translation, 24) : translation
    }

    private func finish(_ translation: CGFloat, velocity: CGFloat) {
        let flicked = abs(velocity) > 900 && abs(translation) > threshold / 2
        let runs = (isPastThreshold || flicked) && translation * velocity >= 0
        if runs, translation > 0 {
            withAnimation(.snappy) { offset = 0 }
            dependencies.errors.perform {
                try dependencies.tasks.toggleCompletion(task)
            }
        } else if runs, translation < 0 {
            withAnimation(.snappy(duration: 0.2)) { offset = -width }
            dependencies.deletion.delete([task], undoManager: undoManager)
        } else {
            withAnimation(.snappy) { offset = 0 }
        }
    }
}

/// A pan that only starts for horizontal movement, so vertical scrolling of the page, taps and
/// the long press of the context menu keep working.
private struct HorizontalPan: UIGestureRecognizerRepresentable {
    let isEnabled: Bool
    let onChanged: (CGFloat) -> Void
    let onEnded: (_ translation: CGFloat, _ velocity: CGFloat) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator {
        Coordinator()
    }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let recognizer = UIPanGestureRecognizer()
        recognizer.delegate = context.coordinator
        recognizer.isEnabled = isEnabled
        return recognizer
    }

    func updateUIGestureRecognizer(_ recognizer: UIPanGestureRecognizer, context: Context) {
        recognizer.isEnabled = isEnabled
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        let translation = recognizer.translation(in: recognizer.view).x
        switch recognizer.state {
        case .began, .changed:
            onChanged(translation)
        case .ended:
            onEnded(translation, recognizer.velocity(in: recognizer.view).x)
        case .cancelled, .failed:
            onEnded(0, 0)
        default:
            break
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return false }
            let velocity = pan.velocity(in: pan.view)
            return abs(velocity.x) > abs(velocity.y) * 1.5
        }
    }
}
#endif
