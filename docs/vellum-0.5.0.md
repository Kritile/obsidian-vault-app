# 0.5.0 preview: independent offline workspace and practical utilities

- Connection setup offers a single read-only root PROPFIND (Depth 0), independent of PIN and recursive scan, with actionable 403 diagnostics. Password reveal is explicit; existing PIN is not replaced when a profile is reconnected. The actual Android HTTP 403 still needs a same-device test.
- First launch can use a separate encrypted local workspace without WebDAV. It uses its own default store; settings allow switching between local and remote profiles without automatically copying or merging content. PIN, saved notes, and selection persist across restart. The only local copy cannot be erased by the remote-cache clear operation. Local quick capture and explicit QR cross-vault confirmation work. Local-only is not an automatic import of the cloud vault.
- Settings export saved Markdown and Obsidian Bases as an explicit, plaintext ZIP without networking. Excludes media, deferred/unavailable files, hidden/internal/known credential locations and unsaved editor buffers. Rejects path traversal, ambiguous names, empty or oversized exports. The export is not a full or encrypted vault backup.
- Collections show real last recorded care actions by exact event type/date, with missing-record and search filters. No invented care schedules or medical recommendations.
- Earlier WebDAV scope, safe multistatus and literal Markdown rename fixes are included.

Preview builds remain separately installed APKs. Do not remove older installations with unsynced data. Physical file-picker, Android WebDAV access, and GTR 4 companion connection still require device verification.
