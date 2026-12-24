import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'watch_protocol.dart';

abstract interface class WatchBridgeBackend {
  /// Must become false on lock, profile switch or screen disposal.
  bool get available;
  Future<String?> pairedDevice();
  Future<void> pairDevice(String id);
  Future<String?> readReceipt(String device, String id);
  Future<void> saveReceipt(String device, String id, String fingerprint);
  Future<void> applyOperation(String device, WatchOperation operation);
  Future<void> applyHealth(String device, WatchHealthSample health);
  Future<Map<String, Object?>> snapshot();
}

/// Generate a 256-bit capability; caller persists it in the encrypted store.
String newWatchToken() {
  final random = Random.secure();
  return base64UrlEncode(
    List.generate(32, (_) => random.nextInt(256)),
  ).replaceAll('=', '');
}

bool _equalToken(String expected, String provided) {
  // Avoid early exit based on matched characters.
  final a = utf8.encode(expected), b = utf8.encode(provided);
  var difference = a.length ^ b.length;
  for (var i = 0; i < a.length; i++) {
    difference |= a[i] ^ (i < b.length ? b[i] : 0);
  }
  return difference == 0;
}

/// Local-phone prototype. Never binds to all interfaces. No CORS, file
/// endpoints, credentials or arbitrary writes. Zepp's phone-side access to a
/// loopback HTTP endpoint must be confirmed on the actual device.
class WatchBridgeDiagnostics {
  const WatchBridgeDiagnostics({
    this.requests = 0, this.lastStatus, this.lastResponseAt,
    this.lastAcknowledged = 0, this.lastErrors = 0,
  });
  final int requests;
  final int? lastStatus;
  final DateTime? lastResponseAt;
  final int lastAcknowledged;
  final int lastErrors;
}

class WatchBridgeServer {
  WatchBridgeServer._(this._server, this._backend, this._token);

  final HttpServer _server;
  final WatchBridgeBackend _backend;
  final String _token;
  bool _busy = false;
  bool _closed = false;
  Future<void>? _current;
  int _requests = 0;
  int? _lastStatus;
  DateTime? _lastResponseAt;
  int _lastAcknowledged = 0, _lastErrors = 0;
  // Counts only, no request body, identifiers, notes or tokens.
  WatchBridgeDiagnostics get diagnostics => WatchBridgeDiagnostics(
    requests: _requests, lastStatus: _lastStatus, lastResponseAt: _lastResponseAt,
    lastAcknowledged: _lastAcknowledged, lastErrors: _lastErrors,
  );
  int get port => _server.port;
  Uri get uri => Uri.parse('http://127.0.0.1:$port/v1/watch/sync');

  static Future<WatchBridgeServer> start({
    required WatchBridgeBackend backend,
    required String token,
    int port = 8765,
  }) async {
    if (!RegExp(r'^[A-Za-z0-9_-]{43}$').hasMatch(token)) {
      throw ArgumentError('Token must be a 32-byte URL-safe capability');
    }
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
    server.idleTimeout = const Duration(seconds: 10);
    final bridge = WatchBridgeServer._(server, backend, token);
    server.listen(bridge._accept);
    return bridge;
  }

  Future<void> close() async {
    _closed = true;
    await _server.close(force: true);
    await _current;
  }

  void _accept(HttpRequest request) {
    unawaited(
      _handle(request).catchError((Object _) async {
        try {
          await request.response.close();
        } catch (_) {}
      }),
    );
  }

  Future<void> _reply(
    HttpRequest request,
    int status,
    Map<String, Object?> value,
  ) async {
    final response = request.response;
    response.statusCode = status;
    response.headers
      ..contentType = ContentType.json
      ..set(HttpHeaders.cacheControlHeader, 'no-store')
      ..set('X-Content-Type-Options', 'nosniff');
    response.write(jsonEncode(value));
    _lastStatus = status;
    _lastResponseAt = DateTime.now().toUtc();
    final acknowledged = value['acknowledged'];
    final errors = value['errors'];
    _lastAcknowledged = acknowledged is List ? acknowledged.length : 0;
    _lastErrors = errors is List ? errors.length : 0;
    await response.close();
  }

  Future<void> _error(HttpRequest request, int status, String message) =>
      _reply(request, status, {'version': 1, 'error': message});

  bool get _available => !_closed && _backend.available;

  Future<void> _handle(HttpRequest request) async {
    _requests++;
    if (!_available) return _error(request, 503, 'Bridge unavailable');
    if (request.connectionInfo?.remoteAddress.isLoopback != true ||
        request.headers.value(HttpHeaders.hostHeader) != '127.0.0.1:$port') {
      return _error(request, 403, 'Loopback only');
    }
    if (request.method != 'POST' ||
        request.uri.path != '/v1/watch/sync' ||
        request.uri.hasQuery) {
      return _error(request, 404, 'Not found');
    }
    final authorization = request.headers.value(
      HttpHeaders.authorizationHeader,
    );
    if (authorization == null ||
        !_equalToken('Bearer $_token', authorization)) {
      return _error(request, 401, 'Pairing token required');
    }
    if (request.headers.contentType?.mimeType != 'application/json') {
      return _error(request, 415, 'JSON required');
    }
    if (request.contentLength > watchMaxRequestBytes) {
      return _error(request, 413, 'Payload too large');
    }
    if (_busy) return _error(request, 429, 'Retry later');

    _busy = true;
    // Keep an explicit in-flight future so profile/session shutdown can wait.
    final done = Completer<void>();
    _current = done.future;
    try {
      final bytes = <int>[];
      await for (final chunk in request.timeout(const Duration(seconds: 10))) {
        if (bytes.length + chunk.length > watchMaxRequestBytes) {
          return _error(request, 413, 'Payload too large');
        }
        bytes.addAll(chunk);
      }
      final message = WatchSyncRequest.parse(jsonDecode(utf8.decode(bytes)));
      if (!_available) return _error(request, 503, 'Bridge unavailable');
      final paired = await _backend.pairedDevice();
      if (paired != null && paired != message.deviceId) {
        return _error(request, 403, 'Device is not paired');
      }
      if (paired == null) await _backend.pairDevice(message.deviceId);
      final acknowledged = <String>[], errors = <Map<String, Object?>>[];
      Future<void> process(
        String id,
        String fingerprint,
        Future<void> Function() apply,
      ) async {
        if (!_available) {
          errors.add({'id': id, 'message': 'Bridge unavailable'});
          return;
        }
        try {
          final receipt = await _backend.readReceipt(message.deviceId, id);
          if (receipt != null) {
            if (receipt != fingerprint) {
              errors.add({
                'id': id,
                'message': 'ID reused with different content',
              });
              return;
            }
          } else {
            // Callback must persist to local vault before acknowledgment.
            await apply();
            await _backend.saveReceipt(message.deviceId, id, fingerprint);
          }
          acknowledged.add(id);
        } catch (_) {
          // Keep the item queued; do not disclose local path, health values or exception text.
          errors.add({
            'id': id,
            'message': 'Not saved; retry after checking Vellum',
          });
        }
      }

      for (final operation in message.operations) {
        await process(
          operation.id,
          operation.fingerprint,
          () => _backend.applyOperation(message.deviceId, operation),
        );
      }
      for (final health in message.health) {
        await process(
          health.id,
          health.fingerprint,
          () => _backend.applyHealth(message.deviceId, health),
        );
      }
      if (!_available) return _error(request, 503, 'Bridge unavailable');
      final snapshot = await _backend.snapshot();
      final now = DateTime.now().toUtc().toIso8601String();
      final response = <String, Object?>{
        'version': 1,
        'cursor': now,
        'acknowledged': acknowledged,
        'snapshot': {...snapshot, 'generatedAt': now},
        'errors': errors,
      };
      if (utf8.encode(jsonEncode(response)).length > watchMaxRequestBytes) {
        return _error(request, 500, 'Snapshot exceeds limit');
      }
      return _reply(request, 200, response);
    } on FormatException {
      return _error(request, 400, 'Malformed or unsupported request');
    } on TimeoutException {
      return _error(request, 408, 'Request timed out');
    } catch (_) {
      return _error(request, 500, 'Bridge unavailable');
    } finally {
      _busy = false;
      done.complete();
    }
  }
}
