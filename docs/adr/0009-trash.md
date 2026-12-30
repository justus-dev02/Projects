# ADR 0009 – Trash

- Status: accepted
- Date: 2026-10-22
- Refines: [ADR 0004](0004-undo.md)

## Context

Deleting a task could only be undone through a toast or the window's undo manager. The snapshot
lived in memory: after a restart, a closed window or on another device the task was gone for good,
and the snapshot held every attachment's data in RAM.

## Options

| Option | Effect |
|---|---|
| Soft delete (`TaskItem.deletedAt`) | Keeps all relationships, but every query, statistic, relationship accessor (`taskList`, `sortedTasks`, `blockers` …), the widget, reminders and Spotlight must exclude deleted tasks. One forgotten filter shows deleted tasks. |
| **Trash entry with a serialized task** | The task is really deleted; a `TrashedTask` keeps a JSON payload (the backup record) and the attachments. Nothing else has to know about deleted tasks. |

## Decision

A trash entry (`TrashedTask`, `SchemaV3`):

- `TaskService.delete` / `deleteUndoably` write one entry per task with a `TrashPayload`
  (`BackupDocument.TaskRecord` with subtasks, comments, people, questions, labels, custom fields,
  blockers, column and order, plus activity and dependent tasks), move the task's attachments to
  the entry (re-parented, not copied) and delete the task. Reminders, Spotlight and widgets treat
  this like any deletion.
- **Undo restores the trash entries of the deletion** (`DeletedTasks` holds their identifiers).
  Undo and the trash are one code path; ADR 0004's in-memory snapshot is gone.
- `TrashService` restores entries into their project, or into a project the user picks when the
  original was deleted (`ProjectsError.restoreTargetMissing`; nothing is restored partially).
  Labels and custom fields of another workspace or project are dropped, the task is placed by its
  status (ADR 0007), and dependencies are kept only within the project.
- Entries expire after `TrashPolicy.retentionDays` (30); `AppLifecycle` purges them at launch.
  "Empty Trash" and "Delete Permanently" remove entries and their attachments.
- Entries sync through iCloud like any record, so a task deleted on the iPhone can be restored on
  the Mac. If two devices restore the same entry, the second finds the task and only removes the
  entry.
- Deleting a project or workspace stays permanent (with a confirmation); its tasks do not go to
  the trash.

## Consequences

- No list or query needed a change, which was the reason to prefer this over soft deletion.
- The payload format is versioned (`TrashPayload.version`); a future change must decode older
  entries for 30 days.
- Covered by `TrashTests`, `UndoTests` and `TrashModelTests`.
