# Life Log CSV Implementation Plan
**Goal:** export filtered Life Log offline. **Architecture:** pure CSV serializer and shared spreadsheet-safe cell helper; explicit dialog with visible/all filtered count and local destination. **Spec:** docs/superpowers/specs/2026-12-24-life-log-csv.md
- [ ] Core red/green test: export event order, exact date/time precision, literal formula markers and escaped quotes/newlines; keep music CSV behavior.
- [ ] UI red/green test: explicit warning and choice, cancel, current profile guard, pass exact snapshot to local saver. Test narrow screen and no data mutation.
- [ ] Full CI and PR, release notes.
