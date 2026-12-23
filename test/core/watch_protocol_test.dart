import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/core/watch/watch_protocol.dart';

Map<String, Object?> request({
  List<Object?> operations = const [],
  List<Object?> health = const [],
}) => {
  'version': 1,
  'deviceId': 'watch-1',
  'requestId': 'req-1',
  'cursor': null,
  'operations': operations,
  'health': health,
};

Map<String, Object?> sample({
  String date = '2026-12-23',
  String id = 'h-1',
  String at = '2026-12-23T18:12:00Z',
}) => {
  'id': id,
  'date': date,
  'observedAt': at,
  'steps': 1234,
  'sleepMinutes': 450,
  'calories': 309,
  'heartRate': 72,
  'workouts': [
    {'startTime': '2026-12-23T12:30:00Z', 'durationSeconds': 1800},
  ],
};

void main() {
  test('validates actual watch units without fabricated missing data', () {
    final req = WatchSyncRequest.parse(request(health: [sample()]));
    final health = req.health.single;
    expect(health.steps, 1234);
    expect(health.sleepMinutes, 450);
    expect(health.heartRate, 72);
    expect(health.workouts.single.durationSeconds, 1800);
    final partial = WatchHealthSample.parse({
      'id': 'h-2',
      'date': '2026-12-23',
      'observedAt': '2026-12-23T19:00:00Z',
      'steps': 0,
    });
    expect(partial.steps, 0);
    expect(partial.heartRate, isNull);
    expect(partial.sleepMinutes, isNull);
  });
  test('rejects malformed or oversized watch payloads', () {
    expect(
      () =>
          WatchSyncRequest.parse(request(health: [sample(date: '2026-02-31')])),
      throwsFormatException,
    );
    expect(
      () => WatchSyncRequest.parse(
        request(
          health: [
            {...sample(), 'steps': -1},
          ],
        ),
      ),
      throwsFormatException,
    );
    expect(
      () => WatchSyncRequest.parse(
        request(
          health: [
            {...sample(), 'heartRate': 0},
          ],
        ),
      ),
      throwsFormatException,
    );
    expect(
      () => WatchSyncRequest.parse(request(operations: List.filled(33, {}))),
      throwsFormatException,
    );
    expect(
      () => WatchSyncRequest.parse(request(health: [sample(), sample()])),
      throwsFormatException,
    );
  });
  test(
    'health merge preserves manual edits and rejects stale observations',
    () {
      final updates = watchHealthUpdates(
        current: {'step': 8000, 'sleep': 7.5, 'calories': null},
        previous: {},
        deviceId: 'watch-1',
        sample: WatchHealthSample.parse(sample()),
      );
      expect(updates.fields, {
        'calories': 309,
        'watch_heart_rate': 72,
        'watch_heart_rate_observed_at': '2026-12-23T18:12:00.000Z',
      });
      final newer = WatchHealthSample.parse({
        ...sample(id: 'h-2', at: '2026-12-23T19:12:00Z'),
        'steps': 3456,
        'calories': 400,
        'sleepMinutes': 435,
      });
      final current = {'step': null, 'sleep': null, ...updates.fields};
      final further = watchHealthUpdates(
        current: current,
        previous: updates.provenance,
        deviceId: 'watch-1',
        sample: newer,
      );
      expect(further.fields['step'], 3456);
      expect(further.fields['sleep'], 7.25);
      expect(further.fields['calories'], 400);
      final manual = {
        ...current,
        ...further.fields,
        'step': 9999,
        'calories': null,
      };
      final old = watchHealthUpdates(
        current: manual,
        previous: further.provenance,
        deviceId: 'watch-1',
        sample: WatchHealthSample.parse(sample()),
      );
      expect(old.fields, isEmpty);
      final newest = watchHealthUpdates(
        current: manual,
        previous: further.provenance,
        deviceId: 'watch-1',
        sample: WatchHealthSample.parse({
          ...sample(id: 'h-3', at: '2026-12-23T20:12:00Z'),
          'steps': 800,
          'calories': 500,
        }),
      );
      expect(newest.fields.containsKey('step'), false);
      expect(newest.fields.containsKey('calories'), false);
    },
  );
}
