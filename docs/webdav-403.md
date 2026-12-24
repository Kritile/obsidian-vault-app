# WebDAV connection troubleshooting (0.4.1 preview)

HTTP 403 means the request was refused; the generic Dio description did not identify the failing request. The Android connection screen now reports the status, method, depth, exact request path and response format for a forbidden directory listing. The error deliberately excludes authorization headers, login fields, response body and query strings. The app still stops on inaccessible directories and has not relaxed HTTP/TLS validation or retries.

If a 403 persists, compare Obsidian/Remotely Save on the same handset and network, then share the displayed error with the maintainer (redact personal folder names if desired). Confirm the full WebDAV vault URL and use an app-specific password. A diagnostic result does not guarantee that the server permits access.
