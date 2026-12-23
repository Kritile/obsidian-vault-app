import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/core/vault/life_analytics.dart';
import 'package:pavel_vault/src/core/vault/life_hub.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';

ParsedNote _note(
  String path,
  Map<String, Object?> fields, {
  String text = '',
  VaultEntityType type = VaultEntityType.note,
}) => ParsedNote(
  document: VaultDocument(
    path: path,
    bytes: Uint8List.fromList(utf8.encode(text)),
    // The builder must never substitute file timestamps for absent dates.
    modifiedAt: DateTime(2026, 12, 21),
  ),
  frontmatter: fields,
  body: text,
  type: type,
  tags: [],
  links: [],
  tasks: [],
);

final _range = AnalyticsRange(
  DateTime(2026, 12, 19, 16),
  DateTime(2026, 12, 23, 8),
);

AnalyticsReport _build(
  List<ParsedNote> notes, {
  List<String> excluded = const [],
}) => AnalyticsReport.build(notes, range: _range, excluded: excluded);

ParsedNote _action(
  String name,
  String section,
  String target,
  String action,
  String day,
) => _note('$actionJournalFolder/$name.md', {
  'type': 'vault-action',
  'section': section,
  'target_path': target,
  'target_title': 'Test item',
  'action': action,
  'day': day,
  'created': '2026-12-23T12:00:00',
});

void main() {
  test('range is inclusive and calendar days are independent of DST', () {
    expect(_range.dayCount, 5);
    expect(lifeDay(_range.days.first), '2026-12-19');
    expect(lifeDay(_range.days.last), '2026-12-23');
    final dst = AnalyticsRange(DateTime(2026, 3, 28), DateTime(2026, 3, 30));
    expect(dst.dayCount, 3);
    expect(dst.days.map(lifeDay).join(','), '2026-03-28,2026-03-29,2026-03-30');
  });

  test('care counts journal actions, not acquisitions or invalid dates', () {
    const careText =
        '# Journal\n'
        '| Дата | Особь | Событие | Результат | Комментарий |\n'
        '| --- | --- | --- | --- | --- |\n'
        '| 2026-12-19T23:59 | [[Areas/Паукообразные/Животные/A\\|TEST]] | Наблюдение | — | — |\n'
        '| 2026-12-23 | [[Areas/Паукообразные/Животные/A\\|TEST]] | Долита вода | — | — |\n'
        '| 2026-12-24 | [[Areas/Паукообразные/Животные/A\\|TEST]] | Долита вода | — | — |\n'
        '| 2026-11-50T12:00 | [[Areas/Паукообразные/Животные/A\\|TEST]] | Наблюдение | — | — |\n';
    final report = _build([
      _note(careJournalPath, {}, text: careText),
      _note('Areas/Паукообразные/Животные/A.md', {
        'type': 'specimen',
        'acquired': '2026-12-21',
      }),
      _action('a', 'plants', 'Areas/Растения/Plant.md', 'Полил', '2026-12-20'),
      _action(
        'b',
        'plants',
        'Areas/Растения/Plant.md',
        'Наблюдение',
        '2026-12-22',
      ),
      _action('c', 'plants', 'Archive/Plant.md', 'Полил', '2026-12-20'),
      _action('d', 'books', 'Areas/Книги/B.md', 'Заметка', '2026-12-20'),
    ]);
    final care = report.series(AnalyticsMetric.arachnidCare);
    expect(care.values, [1.0, 0.0, 0.0, 0.0, 1.0]);
    expect(care.total, 2.0);
    final plant = report.series(AnalyticsMetric.plantCare);
    expect(plant.values, [0.0, 1.0, 0.0, 1.0, 0.0]);
    expect(plant.total, 2.0);
    expect(
      report.days.first.sources(AnalyticsMetric.arachnidCare).single.path,
      careJournalPath,
    );
  });

  test('reading completion counts a unique book per day across sources', () {
    const path = 'Areas/Книги/Sample.md';
    final report = _build(
      [
        _note(path, {'start_date': '2026-12-19', 'finish_date': '2026-12-22'}),
        _action('r1', 'books', path, 'Прочитал', '2026-12-22'),
        _action('r2', 'books', path, 'Прочитал', '2026-12-23'),
        _action('r3', 'books', path, 'Начал читать', '2026-12-19'),
        _note('Areas/Книги/Undated.md', {'status': 'Прочитал'}),
        _note('Archive/Old.md', {'finish_date': '2026-12-21'}),
        _action(
          'a',
          'books',
          'Areas/Книги/Excluded.md',
          'Прочитал',
          '2026-12-21',
        ),
      ],
      excluded: ['Areas/Книги/Excluded.md'],
    );
    expect(report.series(AnalyticsMetric.booksStarted).total, 1.0);
    expect(report.series(AnalyticsMetric.booksFinished).values, [
      0.0,
      0.0,
      0.0,
      1.0,
      1.0,
    ]);
    expect(report.days[3].sources(AnalyticsMetric.booksFinished).length, 2);
  });

  test('daily measurements preserve explicit zero, gaps and conflicts', () {
    final report = _build([
      _note('Daily/day19.md', {
        'created': '2026-12-19',
        'step': 0,
        'sleep': '7,5',
      }),
      _note('Daily/day20.md', {
        'created': '2026-12-20',
        'step': 100,
        'calories': 350,
        'watch_heart_rate': 68,
      }),
      _note('Daily/day20 copy.md', {
        'created': '2026-12-20',
        'step': 100,
        'calories': 400,
      }),
      _note('Daily/day22.md', {
        'created': '2026-12-22',
        'step': '-1',
        'sleep': 'unknown',
        'calories': 'bad 399',
      }),
      _note('Daily/day23.md', {
        'created': '2026-12-23',
        'sleep': 25,
        'watch_heart_rate': 0,
      }),
      _note('Daily/undated.md', {'step': 999}),
      _note('Daily/outside.md', {'created': '2026-12-24', 'step': 999}),
      _note('Archive/Daily/old.md', {'created': '2026-12-21', 'step': 999}),
      _note('Daily/invalid.md', {'created': '2026-11-50T00:00', 'step': 999}),
    ]);
    final steps = report.series(AnalyticsMetric.steps);
    expect(steps.values, [0.0, 100.0, null, null, null]);
    expect(steps.coveredDays, 2);
    expect(steps.average, 50.0);
    expect(steps.total, 100.0);
    final sleep = report.series(AnalyticsMetric.sleepHours);
    expect(sleep.average, 7.5);
    expect(sleep.coveredDays, 1);
    expect(report.series(AnalyticsMetric.calories).values, [
      null,
      null,
      null,
      null,
      null,
    ]);
    expect(report.series(AnalyticsMetric.calories).total, isNull);
    expect(report.series(AnalyticsMetric.calories).conflictingDays, 1);
    expect(report.series(AnalyticsMetric.watchHeartRate).values, [
      null,
      68.0,
      null,
      null,
      null,
    ]);
  });

  test(
    'manual durations and watch workouts are separate and use known units',
    () {
      final report = _build([
        _note('Areas/Health/Traning/M1.md', {
          'type': 'training-log',
          'date': '2026-12-20',
          'metrics': {'duration': 40},
        }),
        _note('Areas/Health/Traning/M2.md', {
          'type': 'training-log',
          'date': '2026-12-20',
          'metrics': {'duration': '30,5'},
        }),
        _note('Areas/Health/Traning/M3.md', {
          'type': 'training-log',
          'date': '2026-12-21',
        }),
        _note('Areas/Health/Traning/Watch/W1.md', {
          'type': 'watch-workout',
          'date': '2026-12-20',
          'duration_seconds': 1800,
        }),
        _note('Areas/Health/Traning/Watch/W2.md', {
          'type': 'watch-workout',
          'date': '2026-12-22',
          'duration_seconds': 30,
        }),
        _note('Areas/Health/Traning/Undated.md', {
          'type': 'training-log',
          'metrics': {'duration': 90},
        }),
      ]);
      expect(report.series(AnalyticsMetric.trainingEntries).total, 3.0);
      expect(report.series(AnalyticsMetric.trainingMinutes).values, [
        null,
        70.5,
        null,
        null,
        null,
      ]);
      expect(report.series(AnalyticsMetric.trainingMinutes).sampleCount, 2);
      expect(report.series(AnalyticsMetric.watchTrainingEntries).total, 2.0);
      expect(report.series(AnalyticsMetric.watchTrainingMinutes).total, 30.5);
    },
  );

  test('pressure readings remain separate from watch heart rate', () {
    final report = _build([
      _note('Areas/Давление/Дневник АД/BP.md', {
        'date': '2026-12-20',
        'morning_systolic': 120,
        'morning_diastolic': 80,
        'evening_systolic': 119,
        'evening_diastolic': 77,
        'morning_pulse': 64,
      }),
    ]);
    expect(report.series(AnalyticsMetric.morningSystolic).average, 120.0);
    expect(report.series(AnalyticsMetric.eveningDiastolic).average, 77.0);
    expect(report.series(AnalyticsMetric.morningPulse).average, 64.0);
    expect(report.series(AnalyticsMetric.eveningPulse).average, isNull);
    expect(report.series(AnalyticsMetric.watchHeartRate).average, isNull);
  });

  test('empty vault reports no measurements rather than zero totals', () {
    final report = _build([]);
    final readings = report.series(AnalyticsMetric.steps);
    expect(readings.total, isNull);
    expect(readings.average, isNull);
    expect(readings.coveredDays, 0);
    expect(readings.values, [null, null, null, null, null]);
    expect(report.series(AnalyticsMetric.booksFinished).total, 0.0);
    expect(report.series(AnalyticsMetric.booksFinished).sampleCount, 0);
  });
}
