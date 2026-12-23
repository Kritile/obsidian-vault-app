# Make Vellum Great Again — audit and first-stage update

## Scope and compatibility
Preserve the existing editor, Markdown/Obsidian files, projects, tasks, calendar, reports, encrypted cache, authentication and Android/Linux/Windows targets. Add native views rather than executing arbitrary vault JavaScript.

- Native searchable collection hub with compact cards, item actions, care journal and filters, local imagery, music catalog and playback-device status.
- Life Log combines explicit historical dates, care records, collection actions, music events and shared manual/technical log files. Undated notes are not assigned invented dates. Technical edit logging coalesces changes within five minutes and distinguishes archiving/restoration.
- Plant and arachnid QR codes are generated offline from Obsidian URIs; individual and A4 SVG labels are available with editable vault name.
- Android launcher assets, Windows ICO and source icon have transparent corners.
- Sync compares cached metadata and remote fingerprints before downloading bytes, recovers missing local cache, avoids treating remote disappearance as an automatic deletion, and verifies mutations. Index refresh and image fallback avoid decrypting unrelated attachments. See sync-audit.md.
- GitHub CI and tag release workflow cover Android, Windows and Linux; release signing requires a stable configured Android key. See release.md.

## Validation and remaining work
CI is required for Flutter analysis, widget tests and actual platform builds. Real-device checks should cover a narrow foldable screen, offline saves, interrupted sync, QR scanning, and upgrading a previously installed Android app. The initial full download is retained until an attachment policy is explicitly selected. WebDAV providers without conditional writes cannot guarantee conflict-free concurrent updates; the client detects known conflicts and preserves recoverable data. No personal vault contents or credentials are part of this source change.

Potential next phase: native Zepp OS companion, system quick capture, in-app QR scan, adjustable offline attachment policy, and historical analytics. These require their own platform and integration validation.
