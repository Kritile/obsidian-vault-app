# Make Vellum Great Again — second iteration

Vellum remains an offline-first companion for the existing Obsidian vault. Markdown, frontmatter, and established journals remain the durable format; a disconnected client must not lose local edits or treat absent attachments as deleted.

## Native companion and health data

Zepp OS 3.5 / API 3.6 on 466×466 round GTR 4 is the initial target. A small JS client displays limited paginated snapshots, allows task completion, care actions and events, and uses a durable offline queue with idempotent operation identifiers. No full vault, attachments, continuous sensor polling or complex chart processing on the watch. Bluetooth communication to the Zepp Side Service uses documented APIs; configurable authenticated bridge; actual firmware, Side Service network reachability and real-device actions must be validated before declaring end-to-end integration.

Daily health data maps to the existing `step`, `sleep` (hours), `calories` (energy expenditure in kcal) properties. Existing user-entered values are protected; the importer never invents measurements and does not infer a workout sport type without source data. Heart-rate and workout records retain source/time metadata. No cloud analytics service or medical interpretation.

## Phone and desktop

Android in-app QR scan opens compatible Obsidian links locally; quick capture through launcher widget or Android Share. Capture respects vault lock/profile, does not transmit to external providers. Attachment policies preserve full offline storage by default, provide explicit on-demand/folder selection and pins; placeholders are never propagated as deletion and existing files are not implicitly evicted. Analytics use date-bearing existing journals and explicit missing values, suitable for offline use and narrow screens. No standalone Today dashboard.

## Release and verification

Every verified iteration uses a unique version and immutable source tag/release. Stable Android APK requires the existing permanent signing identity; test prereleases with isolated application IDs cannot upgrade the production package and must be clearly labelled. Release workflow is independent of real-device testing; simulator/CI results do not prove physical watch/phone behavior.
