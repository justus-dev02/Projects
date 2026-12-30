# ADR 0007 – A task's status and column: stored twice, written in one place

- Status: accepted
- Date: 2026-10-20
- Refines: [ADR 0006](0006-concurrency-processes-and-identity.md) (consistency)

## Context

A task stores its status (`statusRaw`) and its board column (`column`), and every column maps to a
status. The same fact is therefore stored twice. A review found three problems:

1. Nine places in four services assigned `column` or the status directly, each with its own idea
   of the rule. The invariant held by convention only.
2. `TaskService.setStatus` allowed a status the board has no column for (the task stays in its
   column), but `ConsistencyService` treated exactly that state as broken and reset the status to
   the column's on the next launch: a status the user had set was silently lost. The repair also
   was not idempotent (a task moved into a foreign column was "fixed" on two consecutive runs).
3. Deleting a column renumbered the moved tasks densely, against the sparse keys of ADR 0006.

Removing the redundancy (deriving the status from the column) was considered and rejected:

- Every list, dashboard count and widget query filters by status in SQLite. Deriving it would turn
  these into joins over `column`.
- iCloud merges record by record. If one device deletes a column while another moves a task into
  it, the task ends up without a column. With a stored status it keeps "Done"; with a derived one
  it would silently become "To Do".

## Decision

Keep both values as a deliberate denormalisation, and make it impossible to write them separately.

- `TaskItem.statusRaw` and `TaskItem.column` have `internal(set)`; `TaskItem.status` is read-only.
- `TaskItem+Placement.swift` is the only code that writes them:
  - `place(in:order:now:)` – an explicit placement (drag and drop, creating a task in a column,
    changing or deleting a column) puts the task into a column and adopts its status.
  - `changeStatus(to:now:)` – sets the status and moves the task to a matching column if needed.
  - `ensurePlacement()` – restores the invariant without changing the status (repair, restores).
  - `restorePlacement(in:order:)` – undo and backup import put a task back where it was.
- A SwiftLint rule (`task_placement`, severity error) rejects assignments to `column` or
  `statusRaw` anywhere else in `ProjectsData`.

The invariant, enforced by these methods and stated once in code:

> If the task's project has a column for the task's status, the task lies in such a column.
> Otherwise it lies in any column of its own project.

The status is the source of truth. `ConsistencyService` never changes it any more; it only calls
`ensurePlacement()` and fixes `completedAt` and duplicate sort keys. It is needed only for states
the services cannot prevent: iCloud merges, other processes and old backups.

Adding a column, or changing a column's status, moves tasks that had no column for their status
into it, so the invariant holds right after the service call and not just after the next repair.

## Consequences

- The board and the status can no longer disagree through app code; only sync merges can break
  the invariant, and the repair is idempotent (tested).
- A task can show a status the board has no column for (e.g. "Review" after deleting the review
  column). It stays in its column until a matching column exists again.
- New task-creation paths reuse `TaskService.insertTask(from:in:column:activity:)` (new tasks) or
  `TaskItem.insert(from:into:labels:fields:in:)` (restored records) and inherit the placement rule.
