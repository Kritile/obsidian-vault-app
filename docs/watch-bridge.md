# Vellum Watch: local Android companion bridge (v2)

## What this implementation does

The Vellum native app has an explicitly started **Vellum Watch** screen. While the screen is active, the current vault is unlocked and the OS keeps the app process alive, a Dart HTTP server binds **only** to IPv4 loopback `127.0.0.1:8765`. It never binds to Wi-Fi/LAN addresses or exposes WebDAV credentials. The Watch app's Zepp companion must make its requests from the same Android phone. Zepp's phone-side access to a loopback HTTP address is an **experimental transport until tested on the physical GTR 4 + Zepp app**. Some Zepp/Android versions may reject HTTP or background the Vellum process; that is a limitation, not permission to expose the vault or disable TLS globally.

Start in Vellum, copy the endpoint origin and generated pairing key into Vellum Watch settings in Zepp. The on-watch client uses the companion service, not a direct TCP connection. The first valid authenticated request binds one watch installation ID. Pairing keys (256 random bits) are stored inside the current encrypted Vellum profile; they are not added to vault files or WebDAV. Reset pairing to revoke the old key and bind another watch; first synchronize any pending actions. Do not copy the key into public source, logs or screenshots. Leaving the Watch screen or locking Vellum stops acceptance of requests. HTTP is intentionally loopback-only, guarded by token, exact host header, and no CORS; arbitrary routes, HTTP file transfer, and credentials endpoints do not exist.

## Wire protocol 1

POST `/v1/watch/sync` with `Content-Type: application/json` and `Authorization: Bearer <pairing key>`.

Request:
```json
{
  "version": 1,
  "deviceId": "example-device",
  "requestId": "request-001",
  "cursor": null,
  "operations": [
    {"id":"op-1","kind":"event.add","at":"2026-01-01T10:00:00Z","payload":{"title":"Quick event"}}
  ],
  "health": [
    {"id":"health-1","date":"2026-01-01","observedAt":"2026-01-01T10:00:00Z",
     "steps":1234,"sleepMinutes":435,"calories":123,"heartRate":72,
     "workouts":[{"startTime":"2026-01-01T08:00:00Z","durationSeconds":1800}]}
  ]
}
```

All examples are synthetic. Optional sensor values must be omitted when unavailable; steps/calories of zero may be genuine, while zero heart rate and zero sleep are not validated as measurements. Timestamps are UTC ISO 8601, date is watch-local YYYY-MM-DD. HR is today's latest valid recorded measurement; observedAt reflects the time the app read that value, not its exact measurement timestamp. Workout data is the API-reported start and duration only.

Allowed operation kinds:
- `task.set_completed`: `{taskId, completed}`; task ID from snapshot, existing dependency/recurrence semantics.
- `collection.action`: `{collectionId, actionId}`; both from snapshot. Actions write the existing care journal or separate action-journal Markdown note.
- `event.add`: `{title}`; creates one deterministic shared Life Log event.

A successful response contains `{version:1,cursor,acknowledged,snapshot:{tasks,collections,events,generatedAt},errors}`. Task rows contain `id,title,completed`; collection rows `id,title,kind,actions:[{id,title}]`; event rows `id,title,type,at,hasTime`. Date-only events use a date-only value, not invented time. Snapshot contains no raw note body, attachment, WebDAV path, secret or journal detail. There are up to 24 tasks / 24 collections / 20 events, 12 actions per collection, with a 20 KiB encoded snapshot budget; groups are round-robin. Cursor is currently a snapshot generation marker, not incremental pagination. Requests are restricted to 64 KiB, 32 operation and 32 health entries, and at most 25 workouts per sample; the Watch client sends smaller batches. Concurrent requests return 429. Unauthorized, mismatched device and locked-vault requests fail closed.

Acknowledgment means the operation was saved in the current encrypted local vault, and its receipt persisted; WebDAV is handled by Vellum's normal offline queue. Failed operations remain on the watch for retry. Equal immutable IDs and canonical payloads return the stored receipt without re-applying; reuse of an ID with different data is rejected. Collection/event filenames and care row markers also protect retries if an operation saved but receipt persistence failed.

## Existing Obsidian schema

The bridge reuses the actual existing `Daily/dd MMMM yyyy.md` naming convention or a single renamed daily note with that explicit date. A missing daily is created through `DailyNoteService` and the existing template. It fills:

- `step`: count
- `sleep`: hours (converted from minutes)
- `calories`: expended kcal, as agreed
- `watch_heart_rate`: most recent valid recorded BPM on that date
- `watch_heart_rate_observed_at`: time that the watch read the existing value, **not** measurement time

`vellum_watch_import` records imported values, source device and sample ID/time per field. Blank properties may receive data. Previously imported values are updated only by a newer sample from the same paired device if the current note value still equals the last imported value; manual edits or clearing an already imported field are preserved. Missing sensor values never become fabricated zeros. A pairing reset changes the recognized device identity; old imported values from another device remain conservative and will not be overwritten.

Actual workout starts and durations are deduplicated into `Areas/Health/Traning/Watch/<UTC-start-ms>.md` with `type: watch-workout`, `date`, `created`, `started_at`, `duration_seconds`, `source: zepp-watch`, `device_id`. No sport type, distance, route, pace, or workout calories are inferred. Existing manually typed training logs remain unchanged. Heart rate is separate from the blood-pressure journal.

## Verification and next steps

- Plain Dart protocol validation and true loopback socket integration tests exercise units, missing values, manual-field preservation, stale samples, malformed/bounded requests, authorization, one-device pairing and idempotent retry.
- Flutter tests additionally exercise actual encrypted profile daily-note merge, workout deduplication and Life Log event retry. They must run in project CI; local Flutter bootstrap is not required for the pure Dart checks.
- Physical Zepp test: enable developer mode, install Vellum Watch preview, start Vellum bridge, configure origin/key, verify a snapshot, queue one synthetic event from the watch and verify local diary/log. Then turn internet off while Bluetooth is available, repeat, reopen Vellum, and inspect pending status. Test invalid pairing key and lock/listener closure before importing real health records.
- If local Zepp fetch is unsupported, an alternative requires explicit design of a trusted HTTPS relay using limited append-only messages and a separate Vellum pull client; do not bind this raw HTTP service to the network. A LAN or Tailscale endpoint is not automatically provisioned.

The bridge is a limited foreground prototype, not a guarantee of Zepp background execution, passive continuous HR monitoring, or automatic remote sync. It reads no privileged system API and shares only fields needed for the companion functionality.
