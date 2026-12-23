import 'dart:convert';

const watchMaxBatchItems = 32;
const watchMaxRequestBytes = 64 * 1024;
const watchMaxWorkouts = 25;
const watchMaxSnapshotItems = 30;

Map<String, Object?> _object(Object? value, String name) {
  if (value is! Map || value.keys.any((key) => key is! String)) {
    throw FormatException('Invalid $name');
  }
  return Map<String, Object?>.from(value);
}

String _text(Object? value, String name, int maximum) {
  if (value is! String ||
      value.trim().isEmpty ||
      value.length > maximum ||
      value.contains(RegExp(r'[\x00-\x1f\x7f]'))) {
    throw FormatException('Invalid $name');
  }
  return value.trim();
}

String watchId(Object? value, String name) {
  if (value is! String || !RegExp(r'^[A-Za-z0-9._:-]{1,80}$').hasMatch(value)) {
    throw FormatException('Invalid $name');
  }
  return value;
}

DateTime watchDate(Object? value) {
  if (value is! String || !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) {
    throw const FormatException('Invalid date');
  }
  final parsed = DateTime.tryParse(value);
  if (parsed == null ||
      parsed.year < 2000 ||
      parsed.year > 2100 ||
      parsed.toIso8601String().substring(0, 10) != value) {
    throw const FormatException('Invalid date');
  }
  return parsed;
}

DateTime watchInstant(Object? value, String name) {
  if (value is! String ||
      !RegExp(
        r'^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d{1,6})?Z$',
      ).hasMatch(value)) {
    throw FormatException('Invalid $name');
  }
  watchDate(value.substring(0, 10));
  final parsed = DateTime.tryParse(value);
  if (parsed == null ||
      !parsed.isUtc ||
      parsed.toIso8601String().substring(0, 19) != value.substring(0, 19)) {
    throw FormatException('Invalid $name');
  }
  return parsed;
}

num? _quantity(
  Object? value,
  String name,
  num minimum,
  num maximum, {
  bool integer = false,
}) {
  if (value == null) return null;
  if (value is! num ||
      !value.isFinite ||
      value < minimum ||
      value > maximum ||
      (integer && value != value.round())) {
    throw FormatException('Invalid $name');
  }
  return integer ? value.round() : value;
}

List<Object?> _array(Object? value, String name, int maximum) {
  if (value is! List || value.length > maximum) {
    throw FormatException('Invalid $name');
  }
  return List<Object?>.of(value);
}

Object? _ordered(Object? value) {
  if (value is Map) {
    final keys = value.keys.cast<String>().toList()..sort();
    return {for (final key in keys) key: _ordered(value[key])};
  }
  if (value is List) return value.map(_ordered).toList();
  return value;
}

/// Stable canonical input, compared with an encrypted receipt to detect ID reuse.
String watchFingerprint(Map<String, Object?> raw) => jsonEncode(_ordered(raw));

class WatchWorkout {
  const WatchWorkout({required this.startedAt, required this.durationSeconds});
  final DateTime startedAt;
  final int durationSeconds;

  factory WatchWorkout.parse(Object? raw) {
    final data = _object(raw, 'workout');
    final duration = _quantity(
      data['durationSeconds'],
      'durationSeconds',
      1,
      7 * 24 * 3600,
      integer: true,
    );
    if (duration == null) throw const FormatException('Missing duration');
    return WatchWorkout(
      startedAt: watchInstant(data['startTime'], 'startTime'),
      durationSeconds: duration.toInt(),
    );
  }
}

class WatchHealthSample {
  const WatchHealthSample({
    required this.id,
    required this.date,
    required this.observedAt,
    required this.fingerprint,
    this.steps,
    this.sleepMinutes,
    this.calories,
    this.heartRate,
    this.workouts = const [],
  });

  final String id, fingerprint;
  final DateTime date, observedAt;
  final int? steps, sleepMinutes, heartRate;
  final num? calories;
  final List<WatchWorkout> workouts;

  factory WatchHealthSample.parse(Object? raw) {
    final data = _object(raw, 'health');
    final workoutRaw = data['workouts'] == null
        ? const <Object?>[]
        : _array(data['workouts'], 'workouts', watchMaxWorkouts);
    final steps = _quantity(
      data['steps'],
      'steps',
      0,
      200000,
      integer: true,
    )?.toInt();
    final sleep = _quantity(
      data['sleepMinutes'],
      'sleepMinutes',
      1,
      1440,
      integer: true,
    )?.toInt();
    final calories = _quantity(data['calories'], 'calories', 0, 20000);
    final heart = _quantity(
      data['heartRate'],
      'heartRate',
      1,
      300,
      integer: true,
    )?.toInt();
    if (steps == null &&
        sleep == null &&
        calories == null &&
        heart == null &&
        workoutRaw.isEmpty) {
      throw const FormatException('Empty health sample');
    }
    return WatchHealthSample(
      id: watchId(data['id'], 'sample id'),
      date: watchDate(data['date']),
      observedAt: watchInstant(data['observedAt'], 'observedAt'),
      fingerprint: watchFingerprint(data),
      steps: steps,
      sleepMinutes: sleep,
      calories: calories,
      heartRate: heart,
      workouts: workoutRaw.map(WatchWorkout.parse).toList(),
    );
  }
}

class WatchOperation {
  const WatchOperation({
    required this.id,
    required this.kind,
    required this.at,
    required this.payload,
    required this.fingerprint,
  });
  final String id, kind, fingerprint;
  final DateTime at;
  final Map<String, Object?> payload;

  factory WatchOperation.parse(Object? raw) {
    final data = _object(raw, 'operation');
    final payload = _object(data['payload'], 'payload');
    final kind = data['kind'];
    switch (kind) {
      case 'task.set_completed':
        _text(payload['taskId'], 'taskId', 512);
        if (payload['completed'] is! bool) {
          throw const FormatException('Invalid completed');
        }
      case 'collection.action':
        _text(payload['collectionId'], 'collectionId', 512);
        _text(payload['actionId'], 'actionId', 80);
      case 'event.add':
        _text(payload['title'], 'title', 180);
      default:
        throw const FormatException('Unsupported operation');
    }
    return WatchOperation(
      id: watchId(data['id'], 'operation id'),
      kind: kind as String,
      at: watchInstant(data['at'], 'at'),
      payload: payload,
      fingerprint: watchFingerprint(data),
    );
  }
}

class WatchSyncRequest {
  const WatchSyncRequest({
    required this.deviceId,
    required this.requestId,
    required this.operations,
    required this.health,
    this.cursor,
  });
  final String deviceId, requestId;
  final String? cursor;
  final List<WatchOperation> operations;
  final List<WatchHealthSample> health;

  factory WatchSyncRequest.parse(Object? raw) {
    final data = _object(raw, 'request');
    if (data['version'] != 1) {
      throw const FormatException('Unsupported protocol version');
    }
    final operations = _array(
      data['operations'],
      'operations',
      watchMaxBatchItems,
    ).map(WatchOperation.parse).toList();
    final health = _array(
      data['health'],
      'health',
      watchMaxBatchItems,
    ).map(WatchHealthSample.parse).toList();
    final ids = [...operations.map((o) => o.id), ...health.map((h) => h.id)];
    if (ids.length != ids.toSet().length) {
      throw const FormatException('Duplicate operation id in batch');
    }
    return WatchSyncRequest(
      deviceId: watchId(data['deviceId'], 'deviceId'),
      requestId: watchId(data['requestId'], 'requestId'),
      cursor: data['cursor'] == null
          ? null
          : _text(data['cursor'], 'cursor', 128),
      operations: operations,
      health: health,
    );
  }
}

/// Only fill a previously blank property, or replace a property if it is still
/// the exact value previously supplied by this same watch and the sample is newer.
/// A manually changed or cleared field is never overwritten.
class WatchHealthUpdates {
  const WatchHealthUpdates(this.fields, this.provenance);
  final Map<String, Object?> fields;
  final Map<String, Object?> provenance;
}

WatchHealthUpdates watchHealthUpdates({
  required Map<String, Object?> current,
  required Map<String, Object?> previous,
  required String deviceId,
  required WatchHealthSample sample,
}) {
  final fields = <String, Object?>{};
  final provenance = Map<String, Object?>.of(previous);
  bool equivalent(Object? a, Object? b) {
    if (a == b) return true;
    if (a == null || b == null) return false;
    final an = num.tryParse(a.toString()), bn = num.tryParse(b.toString());
    return an != null && bn != null && an == bn;
  }

  bool allowed(String field) {
    final prior = previous[field];
    final currentValue = current[field];
    if (prior == null) {
      return currentValue == null ||
          currentValue is String && currentValue.trim().isEmpty;
    }
    if (prior is! Map ||
        prior['device_id'] != deviceId ||
        !equivalent(currentValue, prior['value'])) {
      return false;
    }
    final priorTime = DateTime.tryParse(prior['observed_at']?.toString() ?? '');
    return priorTime != null && sample.observedAt.isAfter(priorTime);
  }

  void set(String field, Object value) {
    if (!allowed(field)) return;
    fields[field] = value;
    provenance[field] = {
      'value': value,
      'device_id': deviceId,
      'observed_at': sample.observedAt.toIso8601String(),
      'sample_id': sample.id,
    };
  }

  if (sample.steps != null) set('step', sample.steps!);
  if (sample.sleepMinutes != null) {
    set('sleep', (sample.sleepMinutes! / 60 * 10000).round() / 10000);
  }
  if (sample.calories != null) set('calories', sample.calories!);
  // Treat the last recorded HR value and its read timestamp as one pair.
  if (sample.heartRate != null &&
      allowed('watch_heart_rate') &&
      allowed('watch_heart_rate_observed_at')) {
    set('watch_heart_rate', sample.heartRate!);
    set('watch_heart_rate_observed_at', sample.observedAt.toIso8601String());
  }
  return WatchHealthUpdates(fields, provenance);
}
