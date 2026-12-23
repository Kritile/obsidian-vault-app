# Make Vellum Great Again — V3 command center

V2 is preserved separately as `v0.3.0-preview`. V3 adds a local command palette and a read-only vault health screen, with safer, faster note navigation. These are native Flutter screens, not a website or a separate "Today" dashboard.

- Ctrl/Cmd+K (desktop), the search button and More/quick-actions menu open a compact searchable palette. It ranks note title, aliases, path, tags and local text; multiple search terms and `#tag` filters work offline. Exact and same-folder links win over ambiguous basenames; ambiguous links never silently choose another note. Search excludes archives, hidden folders and known credential directories by default. Local pinned notes stay in the encrypted profile store, not WebDAV.
- Commands navigate to existing note/task/daily/training forms, collections, Log, analytics, Watch and sync. No command silently mutates vault content. Profile lock/switch invalidates selection.
- Vault health reports local and remote-only inventory, last sync, pending operations/conflicts, unresolved or ambiguous wiki links, duplicate names. A remote-only attachment is known, not missing. Source notes with missing targets remain untouched; diagnostics are based on the current index, not absolute proof that the server file is absent. No scripts, no external service, and no automatic cleanup.
- Test-link ambiguity, routing, search ordering and scope, archive/credential exclusions, local pins, storage key exclusion, remote-only attachments, and narrow-screen layout. Keep app ID and encrypted cache/Markdown semantics compatible. Flutter/Watch CI and immutable preview release gates remain.

Physical phone/Watch verification remains a separate hardware check. Release version 0.4.0+4, with source tag and previous preview release preserved.
