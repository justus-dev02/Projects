import SwiftUI

/// Menu bar commands (macOS, iPadOS with keyboard) and their keyboard shortcuts.
struct AppCommands: Commands {
    let router: AppRouter
    let lock: AppLock

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Group {
                Button("New Task") {
                    router.present(.newTask(projectID: nil))
                }
                .keyboardShortcut("n")

                Button("Quick Add") {
                    router.present(.quickAdd(projectID: nil))
                }
                .keyboardShortcut("n", modifiers: [.command, .control])

                Button("New Project") {
                    router.present(.newProject(workspaceID: nil))
                }
                .keyboardShortcut("n", modifiers: [.command, .shift])

                Button("New Workspace") {
                    router.present(.newWorkspace)
                }
                .keyboardShortcut("n", modifiers: [.command, .option])
            }
            .disabled(lock.isLocked)
        }

        CommandGroup(after: .textEditing) {
            Group {
                Button("Find Tasks") {
                    router.requestSearchFocus()
                }
                .keyboardShortcut("f")
            }
            .disabled(lock.isLocked)
        }

        CommandMenu("Go") {
            Group {
                Button("Today") { router.show(.today) }
                    .keyboardShortcut("1")
                Button("Tasks") { router.show(.tasks) }
                    .keyboardShortcut("2")
                Button("Projects") { router.show(.projects) }
                    .keyboardShortcut("3")
                Button("Templates") { router.show(.templates) }
                    .keyboardShortcut("4")
            }
            .disabled(lock.isLocked)
        }

        SidebarCommands()
        ToolbarCommands()
        #if os(macOS)
        // Not `InspectorCommands`: with an inspector in every tab it rebuilds the main menu in an
        // endless loop (100 % CPU on macOS 26).
        CommandGroup(after: .sidebar) {
            Button(router.isInspectorPresented ? "Hide Inspector" : "Show Inspector") {
                router.isInspectorPresented.toggle()
            }
            .keyboardShortcut("i", modifiers: [.command, .control])
        }
        #endif
    }
}
