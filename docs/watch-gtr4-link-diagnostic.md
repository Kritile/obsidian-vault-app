# GTR 4 configuration-only diagnostic (not a release)

The published v0.17.1 watch manifest requested API 3.6. A fresh Zeus CLI device catalogue on 2026-12-24 reports API_LEVEL 3.5 maximum for the three GTR 4 variants. Preview packaging at 3.5 succeeds. Physical install and home screen were confirmed, but pressing synchronization caused a watch reboot. The Zepp native log showed StoreProtocolImpl response timeouts around the reconnection. These observations do not establish the root cause of the reboot.

This isolated branch changes the Watch manifest to 3.5 and diagnostic preview identity to 0.17.2 (code 22). Its home screen offers one deferred configuration-only request with the documented ZML request timeout. No pairing state, Vault content, sensor readings or pending operations are written/transmitted by that probe; no automatic retries. The existing protocol code remains available for tests, not via the diagnostic home screen. Do not retry on a device that hangs or reboots. Do not merge this diagnostic as a production release.

Local Node tests: 27 passed, including a two-test RED/GREEN sequence for deferred single request and no persistence, and native Zeus Preview package generated. The Settings App renderer displayed the actual project code on the official Settings runtime 1767162754628 in a local DOM harness with synthetic RPC; on physical phone it eventually opened after the network route was restored. Physical BLE/firmware success is not yet verified.

No credentials, QR preview URLs, personal vault data, or device identifiers belong in the repository.

## Physical result: failed (2026-12-24)

The 0.17.2 preview displayed the connection-check message, then the entire GTR 4 froze. The user confirmed the watch recovered; no additional physical attempts were made. The Android Zepp log around the event recorded a Bluetooth GATT disconnection (status 8), failed reconnects, reconnection, and a StoreProtocolImpl response timeout after reconnection. These are symptoms and not a proven firmware crash stack. This narrows the issue to the initial transport/UI/runtime path: no WebDAV request, vault payload, sensor collection or state change is required to reproduce it.

Physical testing is suspended. Verify platform transport with the official SDK's minimal request/response example in a device simulator first, and isolate the UI repaint from the transport request. A simulated or mocked success does not establish physical firmware safety. No new preview or release should be promoted as a fix without evidence.

Reference: [official Zepp simulator guide](https://docs.zepp.com/docs/guides/tools/simulator/), [ZML request API](https://github.com/zepp-health/zml#request-apis). The installed 0.0.27 library initiates a native handshake before sending the application request; the 0.0.28 upgrade requires API 3.6+, so do not simply upgrade it on the 3.5 target.
