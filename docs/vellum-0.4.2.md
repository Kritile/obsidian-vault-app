# 0.4.2 preview: vault integrity

- WebDAV response paths must stay within the configured origin and vault. Reject traversal and decoded separators before issuing child operations.
- Refuse ambiguous, empty or non-WebDAV multistatus responses and failed resource-level statuses. Use successful property groups when a server omits optional metadata.
- Renaming Markdown notes preserves literal fenced and inline code, while still updating actual links.
- Both fixes were reproduced with regression tests. The hardened WebDAV client was validated in read-only mode against a real configured Mail.ru vault with the same 794-object count as the prior build. Android HTTP 403 remains device-dependent until verified on the handset.
