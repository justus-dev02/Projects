import Foundation
import SwiftData

/// Store predicates for projects. Views use them with `@Query`, so every screen agrees on which
/// projects count as active.
public enum ProjectQueries {
    /// Projects that are not archived and do not lie in an archived workspace: the store form of
    /// `!Project.isInArchive`. New tasks, templates and the dashboard only offer these.
    public static var active: Predicate<Project> {
        #Predicate<Project> { project in
            !project.isArchived && project.workspace?.isArchived == false
        }
    }
}
