# Care check plans Implementation Plan

> For agentic workers: use test-driven-development and verification-before-completion.

**Goal:** Add optional user-defined care checks, independent of factual care history.
**Architecture:** pure model/parser/serializer and calendar calculation, then narrow-friendly UI in CareOverviewScreen. Stable per-action Markdown records, no new dependencies.
**Tech stack:** Flutter/Dart, existing Markdown parser, Cryptography SHA256.
**Spec:** docs/superpowers/specs/2026-12-24-care-check-plans.md

## Constraints
Never suggest a biological interval or mark care complete without explicit log. Preserve data on malformed/duplicate plan or profile change. No auto-delete or automatic write.

## Tasks
- [ ] Core: write failing tests in test/core/care_check_plan_test.dart using model API in lib/src/core/vault/care_check_plan.dart; confirm failure; implement parse/serialize/path/evaluate and validate strict calendar date, interval, section/action and target. Run analyzer/full tests.
- [ ] UI: display factual age plus optional due status, due filter and plan editor; use actual matched journal records. Test empty plan, pause, invalid values, narrow screen, explicit date and profile change. Save via existing sync.saveNote only after user confirmation and verify exact writable identity. No overwritten invalid/duplicate records.
- [ ] Integrate: CI quality and platform builds, documentation, merge verified head.
