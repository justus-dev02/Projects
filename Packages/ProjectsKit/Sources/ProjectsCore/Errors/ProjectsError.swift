import Foundation

/// Every error that Projects surfaces to the user.
///
/// Lower layers translate framework errors (SwiftData, file system, JSON) into one of these cases
/// so that the UI can show a localized, actionable message instead of an internal description.
public enum ProjectsError: LocalizedError, Equatable, Sendable {
    public enum Field: String, Sendable {
        case workspaceName
        case workspaceDescription
        case projectName
        case projectDescription
        case taskTitle
        case taskNotes
        case columnName
        case labelName
        case templateName
        case filterName
        case customFieldName
        case subtaskTitle
        case comment
        case personName
        case question

        var title: String {
            switch self {
            case .workspaceName: String(localized: "Workspace name", bundle: .module, comment: "Form field")
            case .workspaceDescription: String(localized: "Workspace description", bundle: .module, comment: "Form field")
            case .projectName: String(localized: "Project name", bundle: .module, comment: "Form field")
            case .projectDescription: String(localized: "Project description", bundle: .module, comment: "Form field")
            case .taskTitle: String(localized: "Task title", bundle: .module, comment: "Form field")
            case .taskNotes: String(localized: "Task notes", bundle: .module, comment: "Form field")
            case .columnName: String(localized: "Column name", bundle: .module, comment: "Form field")
            case .labelName: String(localized: "Label name", bundle: .module, comment: "Form field")
            case .templateName: String(localized: "Template name", bundle: .module, comment: "Form field")
            case .filterName: String(localized: "Filter name", bundle: .module, comment: "Form field: name of a saved filter")
            case .customFieldName: String(localized: "Field name", bundle: .module, comment: "Form field")
            case .subtaskTitle: String(localized: "Subtask title", bundle: .module, comment: "Form field")
            case .comment: String(localized: "Comment", bundle: .module, comment: "Form field")
            case .personName: String(localized: "Name", bundle: .module, comment: "Form field: name of a person involved in a task")
            case .question: String(localized: "Question", bundle: .module, comment: "Form field: an open question about a task")
            }
        }
    }

    public enum Entity: String, Sendable {
        case workspace
        case project
        case task
        case column
        case template

        var title: String {
            switch self {
            case .workspace: String(localized: "Workspace", bundle: .module, comment: "Entity name")
            case .project: String(localized: "Project", bundle: .module, comment: "Entity name")
            case .task: String(localized: "Task", bundle: .module, comment: "Entity name")
            case .column: String(localized: "Column", bundle: .module, comment: "Entity name")
            case .template: String(localized: "Template", bundle: .module, comment: "Entity name")
            }
        }
    }

    case emptyField(Field)
    case fieldTooLong(Field, maxLength: Int)
    case notFound(Entity)
    case cannotDeleteLastColumn
    case selfDependency
    case dependencyCycle
    case dependencyAcrossProjects
    /// The task cannot leave "To Do" while the listed tasks are not done.
    case taskBlocked(taskTitle: String, blockerTitles: [String])
    case invalidCustomFieldValue(fieldName: String)
    case requiredCustomFieldMissing(fieldName: String)
    case customFieldNeedsOptions
    case attachmentTooLarge(maxBytes: Int)
    /// A task in the trash cannot go back because its project was deleted.
    case restoreTargetMissing(taskTitle: String)
    case unsupportedBackupVersion(Int)
    /// An import file that is not readable CSV text.
    case importUnreadable
    /// A CSV file without a column for task titles.
    case importMissingTitleColumn
    /// Access to Apple Reminders was not granted.
    case remindersAccessDenied
    case corruptBackup
    /// An encrypted backup and a password that does not open it.
    case wrongBackupPassword
    /// The device has no passcode, so the app cannot be locked.
    case deviceAuthenticationUnavailable
    case persistenceFailed
    case storeUnavailable

    public var errorDescription: String? {
        switch self {
        case .emptyField(let field):
            let name = field.title
            return String(localized: "\(name) must not be empty.", bundle: .module, comment: "Validation error")
        case .fieldTooLong(let field, let maxLength):
            let name = field.title
            return String(
                localized: "\(name) must not be longer than \(maxLength) characters.",
                bundle: .module,
                comment: "Validation error"
            )
        case .notFound(let entity):
            let name = entity.title
            return String(localized: "\(name) could not be found.", bundle: .module, comment: "Error")
        case .cannotDeleteLastColumn:
            return String(
                localized: "A project needs at least one column.",
                bundle: .module,
                comment: "Error"
            )
        case .selfDependency:
            return String(localized: "A task cannot depend on itself.", bundle: .module, comment: "Error")
        case .dependencyCycle:
            return String(
                localized: "This dependency would create a cycle.",
                bundle: .module,
                comment: "Error"
            )
        case .dependencyAcrossProjects:
            return String(
                localized: "Dependencies are only possible within the same project.",
                bundle: .module,
                comment: "Error"
            )
        case .taskBlocked(let taskTitle, let blockerTitles):
            let blockers = blockerTitles.map { "“\($0)”" }.formatted(.list(type: .and))
            return String(
                localized: "“\(taskTitle)” is waiting for \(blockers).",
                bundle: .module,
                comment: "Error: a blocked task cannot be started. Second argument is a list of task titles"
            )
        case .invalidCustomFieldValue(let fieldName):
            return String(
                localized: "The value for “\(fieldName)” is not valid.",
                bundle: .module,
                comment: "Error"
            )
        case .requiredCustomFieldMissing(let fieldName):
            return String(localized: "“\(fieldName)” is required.", bundle: .module, comment: "Error")
        case .customFieldNeedsOptions:
            return String(
                localized: "A choice field needs at least one option.",
                bundle: .module,
                comment: "Error"
            )
        case .attachmentTooLarge(let maxBytes):
            let size = Int64(maxBytes).formatted(.byteCount(style: .memory))
            return String(
                localized: "Attachments can be at most \(size).",
                bundle: .module,
                comment: "Error"
            )
        case .restoreTargetMissing(let taskTitle):
            return String(
                localized: "The project of “\(taskTitle)” no longer exists.",
                bundle: .module,
                comment: "Error: restoring a task from the trash"
            )
        case .unsupportedBackupVersion(let version):
            return String(
                localized: "This backup was created with a newer version of Projects (format \(version)).",
                bundle: .module,
                comment: "Error"
            )
        case .importUnreadable:
            return String(localized: "The file could not be read as CSV.", bundle: .module, comment: "Error")
        case .importMissingTitleColumn:
            return String(localized: "The file has no column with task titles.", bundle: .module, comment: "Error")
        case .remindersAccessDenied:
            return String(localized: "Projects has no access to your reminders.", bundle: .module, comment: "Error")
        case .corruptBackup:
            return String(localized: "The backup file is damaged or not a Projects backup.", bundle: .module, comment: "Error")
        case .wrongBackupPassword:
            return String(localized: "The password is wrong or the backup file is damaged.", bundle: .module, comment: "Error")
        case .deviceAuthenticationUnavailable:
            return String(localized: "This device has no passcode or password.", bundle: .module, comment: "Error: turning on the app lock")
        case .persistenceFailed:
            return String(localized: "Your changes could not be saved.", bundle: .module, comment: "Error")
        case .storeUnavailable:
            return String(localized: "The database could not be opened.", bundle: .module, comment: "Error")
        }
    }

    public var recoverySuggestion: String? {
        switch self {
        case .persistenceFailed:
            String(localized: "Please try again. If the problem persists, restart the app.", bundle: .module, comment: "Recovery")
        case .taskBlocked:
            String(
                localized: "Finish the blocking tasks first, or remove them under “Blocked By”.",
                bundle: .module,
                comment: "Recovery"
            )
        case .unsupportedBackupVersion:
            String(localized: "Update Projects and try again.", bundle: .module, comment: "Recovery")
        case .deviceAuthenticationUnavailable:
            String(localized: "Set one in the system settings to lock Projects.", bundle: .module, comment: "Recovery")
        case .importUnreadable:
            String(localized: "Save the file as CSV in UTF-8 and try again.", bundle: .module, comment: "Recovery")
        case .importMissingTitleColumn:
            String(localized: "The first row must name the columns, for example “Title”, “Due date” and “Priority”.", bundle: .module, comment: "Recovery")
        case .remindersAccessDenied:
            String(localized: "Allow access in Settings ▸ Privacy & Security ▸ Reminders.", bundle: .module, comment: "Recovery")
        case .restoreTargetMissing:
            String(localized: "Open the Trash and choose another project to restore it to.", bundle: .module, comment: "Recovery")
        case .storeUnavailable:
            String(
                localized: "You can restore a backup or reset the local database in Settings.",
                bundle: .module,
                comment: "Recovery"
            )
        default:
            nil
        }
    }
}
