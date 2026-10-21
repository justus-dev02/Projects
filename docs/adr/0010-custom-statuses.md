# ADR 0010 – Custom statuses: columns with a fixed category

- Status: accepted
- Date: 2026-10-22
- Builds on: [ADR 0007](0007-task-status-and-column.md)

## Context

The four statuses (To Do, In Progress, Review, Done) were the only ones users saw. A board could
already have a column "Waiting for Feedback" that counts as In Progress, but the task detail,
menus and table showed "In Progress" and offered only the four statuses, so a project's own
workflow ("Backlog → Next → Doing → Waiting → QA → Done") was not visible anywhere but the board.

Making statuses fully free-form (a status entity per project, no fixed meaning) was rejected:
"Today", the dashboard counts, the widget, completion and recurrence, and the rule that blocked
tasks stay in To Do all need to know what a status *means*, across projects and inside SQLite
predicates.

## Decision

- **A project's columns are its statuses.** Users name, add, order and color them in the column
  editor. Every column has a **category**, one of the four `TaskStatus` values, which carries the
  meaning everywhere outside the project.
- The task's stored `statusRaw` is the category (ADR 0007 unchanged); its column is the specific
  status. `TaskItem.statusName` is what the UI shows: the column's name, or the category title
  when the board has no column for the category.
- The task detail, the context menu and the project table offer and show the project's columns.
  Choosing one moves the task to the end of that column (`TaskWorkflow.move(_:to:)`), with the
  same blocking rules as dragging a card.
- Filters, "Today" and the widget stay on categories, so they work across projects.
- Several columns may share a category; `ensurePlacement()` never moves a task between columns of
  the same category, so the specific status survives repairs and sync merges.

## Consequences

- No schema change: the column already is the specific status.
- Cross-project filters cannot select one project's column ("Waiting" in project A). A filter on
  specific statuses would need a project scope and is not planned.
- A category "Cancelled" (closed but not done) would be a new `TaskStatus` case with its own
  meaning for statistics; it is not part of this decision.
