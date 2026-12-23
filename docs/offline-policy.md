# Smart offline attachment policy

The default remains **Все вложения офлайн**. On a new connection, the user
can select "Вложения по запросу" before the first full synchronization. A
per-profile encrypted policy is stored under an internal key (not a vault
file and never uploaded). Settings → Управление памятью → Офлайн-доступ
allows changing the mode, including hybrid folder selection. The Files
browser has cloud/available filters; its file card menu allows downloading,
pinning and unpinning individually. Selecting a hybrid folder loads all
known eligible attachments below that folder on a later sync. A pin is
persisted even if the request fails offline; subsequent sync can retry it.

## Safety and compatibility

- Policy only defers *new*, recognizable binary attachments (images, audio,
  video, PDFs, archive/office/model/ebook/font formats). Notes, Base files,
  JSON and other application-readable metadata always load. Unknown
  extensions remain full offline. The policy never deletes previously
  downloaded payloads, local edits, or pending writes. Unpin is **not**
  eviction. No automatic eviction is implemented.
- Deferred attachments are marked `remoteOnly` in the encrypted v2 cache
  manifest, with server metadata and no payload/hash. Their list/index
  entries are distinguished from cached attachment metadata. They are
  excluded from upload and download-space calculations; they create no fake
  zero-byte file or baseline. On remote deletion, only the catalogue entry is
  forgotten; nothing is sent to WebDAV. Existing cached files with a
  previous sync baseline continue normal reconciliation; remote deletion
  creates a conflict and retains local bytes.
- On demand the serialized sync engine reads current remote bytes, verifies
  available space (including the existing baseline-copy scheme), and
  materializes through the repository's conditional write. A concurrent local
  edit is retained; hydration never invents an upload baseline for that edit.
  Existing locally available copies are returned directly, then checked by
  normal sync. The encryption/metadata path remains identical to normal
  downloaded files. Interrupted materialization is reconciled from real
  encrypted bytes if present.
- Switching back to full downloads the deferred catalogue on the next sync.
  Old clients ignore the optional manifest flag and will download the remote
  files normally; they do not have the new policy. Existing recovery-from-
  WebDAV operations remain full recovery, and deleting the entire profile
  may reset the
  device policy if the entire encrypted namespace is explicitly removed.
  Normal cache recovery/clear preserve local policy, Watch pairing and
  receipts, and Life Log device settings without exposing them as vault files.
- Deferred embedded images display a cloud-download action. Merely scrolling
  a collection does not fetch every image. Exact attachment paths take
  precedence; ambiguous basenames are not downloaded automatically.
- The existing WebDAV conditional-write and conflict protections remain
  mandatory. A missing local copy is not delete intent.

## Verification

Pure Dart policy roundtrip, pin/unpin, folder-boundary and safety smoke check
runs with standalone Dart (no Flutter bootstrap). Flutter tests
`test/core/offline_attachment_test.dart` cover default/full, deferred metadata
catalogue and reopen, hybrid filtering, no remote mutation, explicit
hydration, low storage, stale metadata recovery and concurrent local write.
The existing sync queue and cache-recovery tests remain regression coverage.
Full Flutter analyze, tests and platform/device validation are run by CI.
