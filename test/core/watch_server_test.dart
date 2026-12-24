import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/core/watch/watch_bridge_server.dart';
import 'package:pavel_vault/src/core/watch/watch_protocol.dart';

class MemoryBackend implements WatchBridgeBackend {
  String? paired;
  final receipts = <String, String>{};
  int applied = 0;
  bool active = true;
  @override
  bool get available => active;
  @override
  Future<String?> pairedDevice() async => paired;
  @override
  Future<void> pairDevice(String id) async {
    paired = id;
  }

  @override
  Future<String?> readReceipt(String device, String id) async =>
      receipts['$device:$id'];
  @override
  Future<void> saveReceipt(String device, String id, String fingerprint) async {
    receipts['$device:$id'] = fingerprint;
  }

  @override
  Future<void> applyOperation(String device, WatchOperation operation) async {
    applied++;
  }

  @override
  Future<void> applyHealth(String device, WatchHealthSample health) async {
    applied++;
  }

  @override
  Future<Map<String, Object?>> snapshot() async => {
    'tasks': [],
    'collections': [],
    'events': [],
  };
}

Map<String, Object?> payload({
  String id = 'op-1',
  String device = 'watch-1',
  String title = 'Test',
}) => {
  'version': 1,
  'deviceId': device,
  'requestId': 'request-1',
  'cursor': null,
  'operations': [
    {
      'id': id,
      'kind': 'event.add',
      'at': '2026-12-23T12:00:00Z',
      'payload': {'title': title},
    },
  ],
  'health': [],
};

void main() {
  test(
    'watch bridge authenticates, limits pairing, and acknowledges retries once',
    () async {
      final backend = MemoryBackend();
      final server = await WatchBridgeServer.start(
        backend: backend,
        token: 'a' * 43,
        port: 0,
      );
      final client = HttpClient();
      Future<(int, Map<String, Object?>)> post(
        Map<String, Object?> body,
        String token,
      ) async {
        final request = await client.postUrl(server.uri);
        request.headers
          ..contentType = ContentType.json
          ..set(HttpHeaders.authorizationHeader, 'Bearer $token');
        request.write(jsonEncode(body));
        final response = await request.close();
        final data =
            jsonDecode(await utf8.decoder.bind(response).join()) as Map;
        return (response.statusCode, Map<String, Object?>.from(data));
      }

      try {
        expect(server.diagnostics.requests, 0);
        expect((await post(payload(), 'b' * 43)).$1, 401);
        expect(server.diagnostics.requests, 1);
        expect(server.diagnostics.lastStatus, 401);
        expect(server.diagnostics.lastResponseAt, isNotNull);
        expect(server.diagnostics.lastAcknowledged, 0);
        expect(backend.applied, 0);
        final result = await post(payload(), 'a' * 43);
        expect(result.$1, 200);
        expect(result.$2['acknowledged'], ['op-1']);
        expect(server.diagnostics.requests, 2);
        expect(server.diagnostics.lastStatus, 200);
        expect(server.diagnostics.lastAcknowledged, 1);
        expect(server.diagnostics.lastErrors, 0);
        expect(backend.applied, 1);
        expect((await post(payload(), 'a' * 43)).$2['acknowledged'], ['op-1']);
        expect(backend.applied, 1);
        expect(
          (await post(payload(title: 'Changed'), 'a' * 43)).$2['acknowledged'],
          isEmpty,
        );
        expect(backend.applied, 1);
        expect(server.diagnostics.lastErrors, 1);
        expect(server.diagnostics.lastAcknowledged, 0);
        expect((await post(payload(device: 'watch-2'), 'a' * 43)).$1, 403);
        expect(server.diagnostics.lastStatus, 403);
        backend.active = false;
        expect((await post(payload(id: 'op-2'), 'a' * 43)).$1, 503);
        expect(backend.applied, 1);
      } finally {
        client.close(force: true);
        await server.close();
      }
    },
  );
}
