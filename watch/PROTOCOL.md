# Vellum Watch Bridge v1

The watch is an offline thin client. Its native Zepp mini-app initiates
a ZML Bluetooth request to a Side Service in Zepp on the phone.
Only Side Service knows the paired endpoint origin and scoped bearer
token. The phone bridge is the authority for vault access, mutation
validation, conflicts and deduplication. No direct WebDAV credentials,
GitHub secrets or note bodies are transmitted.

## HTTP exchange

`POST {origin}/v1/watch/sync`, with `Authorization: Bearer <pairing-token>`,
`Content-Type: application/json`, direct response status 200.
External origins must be HTTPS, without userinfo, path, query or fragment.
The exact loopback origin `http://127.0.0.1:8765` is allowed only with an
explicit local-experimental setting. Do not configure redirects or an
arbitrary Internet relay. The protocol is pull+push in one exchange.

Request (synthetic example):

```json
{
  "version": 1,
  "deviceId": "w-example",
  "requestId": "r-001",
  "cursor": null,
  "operations": [
    {
      "id": "w-example-op-1",
      "kind": "task.set_completed",
      "at": "2026-12-24T05:10:00.000Z",
      "payload": {"taskId": "task-opaque-id", "completed": true}
    },
    {
      "id": "w-example-op-2",
      "kind": "collection.action",
      "at": "2026-12-24T05:11:00.000Z",
      "payload": {"collectionId": "plant-opaque-id", "actionId": "water-opaque-id"}
    },
    {
      "id": "w-example-op-3",
      "kind": "event.add",
      "at": "2026-12-24T05:12:00.000Z",
      "payload": {"title": "Идея"}
    }
  ],
  "health": [
    {
      "id": "w-example-health-4",
      "date": "2026-12-24",
      "observedAt": "2026-12-24T05:30:01.000Z",
      "steps": 1854,
      "sleepMinutes": 421,
      "calories": 225,
      "heartRate": 71,
      "workouts": [
        {"startTime": "2026-12-23T18:43:00.000Z", "durationSeconds": 1640}
      ]
    }
  ]
}
```

`cursor` is null for initial request; after a successful response it is
a nonempty opaque string. The operation/health/device/request IDs are
opaque ASCII and immutable for a pending item, <=80 chars; the device
serial and monotonic sequence are persisted. `requestId` is per exchange,
not the deduplication key. Watch sends at most 12 operations and 4 health
observations per exchange. It performs at most 3 exchanges per manual
sync invocation, stopping at errors, no progress, or an empty queue.

The bridge must check that the token belongs to this device/profile;
validate each action ID and its authorized current object; allow only
explicit action kinds above. Do not interpret arbitrary paths or strings
as executable commands. It must acknowledge only IDs for which the
effect is durable/idempotent in the chosen vault. If the underlying
synchronization fails after accepting a local action but before upload,
the bridge is responsible for a durable outbox and eventual retry.
Repeated requests with the same IDs must not create duplicates. Process
operations in order. Never delete or overwrite manual data on retry.

`at` and `observedAt` are ISO8601 UTC strings. `date` is the device-local
calendar day, not the UTC date. Numbers reflect real available sensor
values; omitted fields must not overwrite previously imported or manual
fields. A workout is uniquely identified by its start time and duration
for this device; no sport or route is inferred from these fields.
The heartRate is a last valid measurement from today, observed when
the summary was read, not a medical timestamp.

## Response

```json
{
  "version": 1,
  "cursor": "snapshot-revision-2",
  "acknowledged": ["w-example-op-1", "w-example-op-2", "w-example-health-4"],
  "snapshot": {
    "tasks": [
      {"id":"task-opaque-id","title":"Собрать отчёт","completed":true}
    ],
    "collections": [
      {
        "id":"plant-opaque-id","title":"Растение","kind":"plants",
        "actions":[{"id":"water-opaque-id","title":"Полил"}]
      }
    ],
    "events": [
      {"id":"event-opaque-id","title":"Полил · Растение","type":"collection","at":"2026-12-24T05:11:00Z","hasTime":true},
      {"id":"old-event-id","title":"Прочитал книгу","type":"collection","at":"2026-12-22","hasTime":false}
    ],
    "generatedAt":"2026-12-24T05:30:00Z"
  },
  "errors": [{"id":"w-example-op-3","message":"Record not accepted yet"}]
}
```

Only acknowledged IDs included in this request are removed from the
watch queue. Unknown ACKs, invalid version/cursor/shape or oversized
responses fail the entire transfer on the watch. Error IDs remain
pending until acknowledged on a subsequent exchange; server errors shown
to watch are generic to avoid accidentally forwarding internal data.

Snapshot is a sanitized replacement, not a delta. It is bounded to
24 tasks, 24 collection items with at most 12 actions each, and 20
recent events. The bridge should trim optional snapshot items to keep
its encoded snapshot <=20 KiB and entire encoded response <=25 KiB.
Titles are limited to 120 characters and never contain raw note bodies.
IDs are opaque, up to 300 characters; they need not disclose paths.
Historical date-only records include `hasTime:false` and a date string;
timestamped ones include `hasTime:true` and UTC timestamps.
The watch stores at most 100 unacknowledged operations and 48 health
observations; it refuses further writes rather than evicting old ones.

Once the configured health switch is disabled, pending health items are
not transferred; they remain on the device until explicit reset or
re-enabling. Switching endpoint/token changes the pairing ID. The watch
then refuses to transmit the previous pairing's data, requiring the
owner to explicitly reset; this avoids cross-profile leaks.
