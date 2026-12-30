# ADR 0011 – Encrypted iCloud fields, encrypted backups and the app lock

- Status: accepted
- Date: 2026-12-30
- Builds on: [ADR 0002](0002-persistence-and-sync.md)

## Decision

1. **Everything the user writes is encrypted in CloudKit** (`@Attribute(.allowsCloudEncryption)`):
   names, titles, notes, comments, questions, people, labels, custom fields, activity details, file
   names, attachments and trash contents. For users with Advanced Data Protection these fields are
   end-to-end encrypted; for everyone else Apple holds the keys, as for any iCloud data.
   Identifiers, dates, order, status, priority, colors, symbols and relationships are not encrypted.
2. **It is part of `SchemaV3`, not a new version.** The option does not change the version hash of
   the local store (measured: identical hashes, existing stores open unchanged), so a `SchemaV4`
   with the same hashes would only be ambiguous. No build with sync had been released.
3. **Backups are encrypted with a password by default** (`BackupArchive`: AES-256-GCM, key from
   PBKDF2-HMAC-SHA256 with 600,000 rounds) and can include attachments. Plain JSON stays available
   as an open format. A wrong password or damaged file is detected before any data changes.
4. **The app lock** (off by default) uses the device owner authentication of the system, with the
   passcode as fallback. It hides the app's windows; it does not encrypt the store, which the
   system's data protection does. Widgets, notifications, Siri and Spotlight keep working.
5. **Attachment previews** are written to one temporary folder, deleted when the preview closes and
   at launch.

## Consequences

- CloudKit does not allow turning encryption on or off for a field once the schema is in
  production. A new text field needs the option from the start; `CloudEncryptionTests` fails without it.
- Encrypted fields cannot be queried or sorted on the server. The app never does; it queries SQLite.
- The encryption is Apple's (CryptoKit, CommonCrypto, CloudKit), so `ITSAppUsesNonExemptEncryption`
  stays `NO`.
- A backup is built in memory. With very many large attachments, exporting without them is lighter.
