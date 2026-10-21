# ADR 0003 – Single-user scope; collaboration deferred

- Status: accepted
- Date: 2026-10-08

## Context

Version 1 contained a login (any password worked for any account), workspace members, invitations
and a chat. Without a server none of these could reach a second person; they only looked finished.

## Decision

Remove authentication, members, invitations and chat. Projects is a single-user app whose data
syncs across the user's own devices through iCloud.

## Options for real collaboration later

| Option | Effort | Notes |
|---|---|---|
| CloudKit sharing (`CKShare`) | high | Not supported by SwiftData today; requires `NSPersistentCloudKitContainer` with a shared store, i.e. a Core Data persistence layer behind the existing services. |
| Own backend (e.g. Vapor or Supabase) | high | Accounts, permissions, server-side conflict handling, push. Sign in with Apple for identity. |

### What such a change would touch

An earlier version of this ADR said that either option "replaces only `ProjectsData`'s
persistence; services and UI keep their interfaces". That is not true, and the code is not built
for it:

- Views read SwiftData directly with `@Query` and display `@Model` objects (`TaskItem`, `Project`
  …). This is deliberate (ARCHITECTURE.md, goal 3): it keeps lists reactive without a cache.
- The service protocols (`TaskServicing` …) take and return the same `@Model` classes. They
  isolate *writes* and make coordinators testable with fakes, but they are not a
  persistence-neutral boundary.

The realistic paths are therefore:

| Option | What changes |
|---|---|
| `CKShare` once SwiftData supports shared stores | Persistence setup, a share UI, per-record permissions in the services. Views stay. |
| `CKShare` through Core Data (`NSPersistentCloudKitContainer`) | Models, queries and every view that uses `@Query` or a model type – effectively the data layer *and* the UI. |
| Own backend | Same as Core Data, plus accounts, permissions, conflict handling and push. |

We accept this coupling: a neutral repository layer with value types would cost reactivity and a
large amount of mapping code today, for a feature that is not planned. If collaboration becomes
a goal, the first step is a new ADR that decides between waiting for SwiftData sharing and
introducing such a layer.

## Consequences

Features shown in the app are features that work. The README does not claim collaboration.
