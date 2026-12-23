# Life Analytics (Vellum v2)

A read-only, offline view of the existing vault journals. Open **Ещё → Аналитика** (the app route is `LifeAnalyticsScreen`). There is no separate analytics database, cloud chart service, collection upload, or modification of the original notes.

## Data definitions

| Category | Sources and calculation |
| --- | --- |
| Arachnids | The dated rows in the existing five-column care table (`Areas/Паукообразные/Журнал ухода.md`), not specimen creation/acquisition timestamps. Every recorded action counts once. |
| Plants | Explicit `vault-action` entries targeting `Areas/Растения/` with the collection's existing actions: watering, spraying, fertilizing, repotting or observation. |
| Reading | `start_date` and `finish_date` on book notes plus matching explicit `vault-action` entries. The same book, calendar day and action are counted once across both sources; both notes remain visible as evidence. |
| Training | Explicitly dated existing training notes; known `metrics.duration` values use minutes. Separate watch-workout series use `duration_seconds` divided by 60. The two sources are intentionally not summed, because a manual and imported session could be the same workout. |
| Daily health | Daily notes' `step` (integer count), `sleep` (hours), `calories` (expenditure, kcal), and optional `watch_heart_rate` (last available saved bpm, not a daily mean). |
| Blood pressure diary | Its existing morning/evening systolic, diastolic and pulse readings, as separate series. No diagnosis, advice, or interpretation is generated. |

The date filters are inclusive civil dates, independent of DST, for up to 366 days. Missing dates do not use file modification timestamps. Invalid calendar dates, unavailable samples, secret/archived paths and configured Life Log exclusions are omitted. Real timestamps with time zones are assigned to their local day; daily-note and book dates are calendar dates.

Event counts show the number of records, not proven absences of activity. For measurements, a blank day is missing data, not a zero. Explicit zero steps/calorie/sleep entries remain zero. Invalid and conflicting same-day measurement values do not enter the calculation. Identical duplicate daily values count only once, and disagreeing duplicate values remain available as sources without asserting which one is correct. Known-day averages and total coverage are displayed explicitly. Duration totals use only the sessions with a recorded duration, and their count is shown separately.

## UX

- Presets 7, 30, 90 and 365 days, plus custom dates.
- Care, training, reading and health categories, metric-specific graphs and summary values.
- Tap graph or step between days. Select a source to inspect its original vault note.
- No new third-party dependencies. Native canvas bars are lightweight: missing points leave gaps, count-only days without records are blank, and a real numeric zero has a visible dot. Wide and narrow screens, reduced-motion settings, accessible graph label and previous/next day controls.

## Verification

The aggregation contract is covered by synthetic tests in `test/core/life_analytics_test.dart`. The two widget tests in `test/life_analytics_screen_test.dart` check a narrow cover-width screen and the explicit-zero health/source flow. Run with the normal Flutter CI:

```sh
flutter analyze
flutter test test/core/life_analytics_test.dart test/life_analytics_screen_test.dart
flutter test
```

Local standalone Dart verification exercises the same pure aggregation cases without Flutter; real-device rendering is checked separately through the Flutter test runner and platform builds.
