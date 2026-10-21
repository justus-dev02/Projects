# ADR 0008 – Archive and project status

- Status: accepted
- Date: 2026-10-22

## Context

Projects have two properties that sound alike: `isArchived` (projects and workspaces) and a
`ProjectStatus` (`active`, `onHold`, `completed`). Neither was defined beyond the UI that sets it.
A review found:

1. No task query looked at either. The tasks of an archived project stayed in "Tasks" and in the
   numbers and lists of "Today". Their reminders kept firing, and the widget, Spotlight and Siri
   kept offering them.
2. Archiving a workspace did not report its tasks to the platform integrations at all.
3. Screens decided on their own which projects count as active: some checked the workspace,
   others did not.

## Decision

**Archiving hides, the status describes.**

| | Archived (project or its workspace) | Status `onHold` / `completed` |
|---|---|---|
| Project and its tasks | kept, unchanged, can be restored | kept |
| Tasks inside the project (board, list, table, calendar, timeline) | shown | shown |
| "Tasks", "Today", dashboard numbers | hidden | shown |
| Reminders | cancelled, rescheduled on restore | scheduled |
| Widget, Spotlight, Siri and Shortcuts | hidden | shown |
| Offered for new tasks and templates | no | yes |
| Progress cards on "Today" | no | only `active` projects |

The status is the user's planning state and never changes what is visible. A completed project
with open tasks still shows them, because hiding open work silently is worse than showing it.
Archiving is the one explicit way to put a project away.

The rule exists once per form:

- in memory: `Project.isInArchive` and `TaskItem.isInArchive`,
- in the store: `TaskQueries.activeProjects()` (tasks) and `ProjectQueries.active` (projects).

Every task query that spans projects includes `activeProjects()`. Queries for one project
(`TaskQueries.descriptor(…, projectID:)`) do not, so an archived project still shows its tasks.

Archiving or restoring a project or a workspace reports all affected tasks to the
`TaskChangeObserving` observer. `ExternalChangeReader` also reports the tasks of projects and
workspaces that changed on another device or in another process, so reminders and Spotlight follow
an archive that arrives through iCloud.

## Consequences

- New cross-project queries must start from `TaskQueries` helpers, which already include the
  archive rule. `ArchiveTests` covers every helper for archived projects and archived workspaces.
- Spotlight and Siri cannot find archived tasks. Users open the archived project instead.
