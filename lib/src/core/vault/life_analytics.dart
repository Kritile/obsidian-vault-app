import 'life_hub.dart';
import 'vault_models.dart';

enum AnalyticsCategory { care, training, reading, health }

enum AnalyticsValueKind { count, duration, observation }

/// Series correspond to existing vault formats, not inferred habits or
/// reconstructed measurements. Watch workouts are kept separate from manually
/// entered sessions because there is no reliable shared session identifier.
enum AnalyticsMetric {
  arachnidCare(
    AnalyticsCategory.care,
    'Уход за паукообразными',
    'зап.',
    AnalyticsValueKind.count,
  ),
  plantCare(
    AnalyticsCategory.care,
    'Уход за растениями',
    'зап.',
    AnalyticsValueKind.count,
  ),
  trainingEntries(
    AnalyticsCategory.training,
    'Тренировки (журнал)',
    'зап.',
    AnalyticsValueKind.count,
  ),
  trainingMinutes(
    AnalyticsCategory.training,
    'Время (журнал)',
    'мин',
    AnalyticsValueKind.duration,
  ),
  watchTrainingEntries(
    AnalyticsCategory.training,
    'Тренировки (часы)',
    'зап.',
    AnalyticsValueKind.count,
  ),
  watchTrainingMinutes(
    AnalyticsCategory.training,
    'Время (часы)',
    'мин',
    AnalyticsValueKind.duration,
  ),
  booksStarted(
    AnalyticsCategory.reading,
    'Начато книг',
    'книг',
    AnalyticsValueKind.count,
  ),
  booksFinished(
    AnalyticsCategory.reading,
    'Прочитано книг',
    'книг',
    AnalyticsValueKind.count,
  ),
  steps(
    AnalyticsCategory.health,
    'Шаги',
    'шагов',
    AnalyticsValueKind.observation,
  ),
  sleepHours(
    AnalyticsCategory.health,
    'Сон',
    'ч',
    AnalyticsValueKind.observation,
  ),
  calories(
    AnalyticsCategory.health,
    'Расход калорий',
    'ккал',
    AnalyticsValueKind.observation,
  ),
  watchHeartRate(
    AnalyticsCategory.health,
    'Пульс (часы, последнее значение)',
    'уд/мин',
    AnalyticsValueKind.observation,
  ),
  morningSystolic(
    AnalyticsCategory.health,
    'Давление утром (SYS)',
    'мм рт. ст.',
    AnalyticsValueKind.observation,
  ),
  morningDiastolic(
    AnalyticsCategory.health,
    'Давление утром (DIA)',
    'мм рт. ст.',
    AnalyticsValueKind.observation,
  ),
  eveningSystolic(
    AnalyticsCategory.health,
    'Давление вечером (SYS)',
    'мм рт. ст.',
    AnalyticsValueKind.observation,
  ),
  eveningDiastolic(
    AnalyticsCategory.health,
    'Давление вечером (DIA)',
    'мм рт. ст.',
    AnalyticsValueKind.observation,
  ),
  morningPulse(
    AnalyticsCategory.health,
    'Пульс утром (дневник АД)',
    'уд/мин',
    AnalyticsValueKind.observation,
  ),
  eveningPulse(
    AnalyticsCategory.health,
    'Пульс вечером (дневник АД)',
    'уд/мин',
    AnalyticsValueKind.observation,
  );

  const AnalyticsMetric(this.category, this.label, this.unit, this.kind);

  final AnalyticsCategory category;
  final String label;
  final String unit;
  final AnalyticsValueKind kind;
}

DateTime _civilDay(DateTime d) => DateTime.utc(d.year, d.month, d.day);

/// Inclusive civil-day range. UTC here is only a DST-independent calendar
/// encoding, not the timestamp of a midnight measurement or event.
class AnalyticsRange {
  AnalyticsRange(DateTime start, DateTime end)
    : start = _civilDay(start),
      end = _civilDay(end) {
    if (dayCount < 1 || dayCount > 366) {
      throw ArgumentError('Analytics range must contain 1–366 calendar days');
    }
  }

  final DateTime start, end;

  int get dayCount => end.difference(start).inDays + 1;

  List<DateTime> get days => List.generate(
    dayCount,
    (i) => start.add(Duration(days: i)),
    growable: false,
  );
}

class AnalyticsSource {
  const AnalyticsSource({required this.path, required this.label, this.value});

  final String path, label;
  final double? value;
}

class AnalyticsDay {
  AnalyticsDay._(this.date, _MutableDay source)
    : _values = Map.unmodifiable(source.values),
      _samples = Map.unmodifiable(source.samples),
      _conflicts = Set.unmodifiable(source.conflicts),
      _sources = Map.unmodifiable({
        for (final entry in source.sources.entries)
          entry.key: List<AnalyticsSource>.unmodifiable(entry.value),
      });

  final DateTime date;
  final Map<AnalyticsMetric, double> _values;
  final Map<AnalyticsMetric, int> _samples;
  final Set<AnalyticsMetric> _conflicts;
  final Map<AnalyticsMetric, List<AnalyticsSource>> _sources;

  double? value(AnalyticsMetric metric) =>
      _values[metric] ?? (metric.kind == AnalyticsValueKind.count ? 0.0 : null);

  int samples(AnalyticsMetric metric) => _samples[metric] ?? 0;
  bool conflicting(AnalyticsMetric metric) => _conflicts.contains(metric);
  List<AnalyticsSource> sources(AnalyticsMetric metric) =>
      _sources[metric] ?? const [];
}

class AnalyticsSeries {
  AnalyticsSeries(this.metric, Iterable<AnalyticsDay> days)
    : values = List.unmodifiable(days.map((day) => day.value(metric))),
      sampleCount = days.fold(0, (total, day) => total + day.samples(metric)),
      conflictingDays = days.where((day) => day.conflicting(metric)).length;

  final AnalyticsMetric metric;
  final List<double?> values;
  final int sampleCount, conflictingDays;

  /// Number of days with an actual recorded value; for event counts, number
  /// of days with at least one recorded event. Missing data is never imputed.
  int get coveredDays => metric.kind == AnalyticsValueKind.count
      ? values.whereType<double>().where((value) => value > 0).length
      : values.whereType<double>().length;

  double? get total {
    final present = values.whereType<double>();
    if (present.isEmpty) return null;
    return present.fold<double>(0, (total, value) => total + value);
  }

  double? get average {
    final present = values.whereType<double>();
    if (present.isEmpty) return null;
    return total! / present.length;
  }
}

/// Read-only snapshot derived solely from parsed local vault notes.
class AnalyticsReport {
  AnalyticsReport._(this.range, List<AnalyticsDay> days)
    : days = List.unmodifiable(days);

  final AnalyticsRange range;
  final List<AnalyticsDay> days;

  AnalyticsSeries series(AnalyticsMetric metric) =>
      AnalyticsSeries(metric, days);

  static AnalyticsReport build(
    Iterable<ParsedNote> notes, {
    required AnalyticsRange range,
    Iterable<String> excluded = const [],
  }) {
    final days = {for (final day in range.days) day: _MutableDay()};
    final seenPaths = <String>{};
    final readingKeys = <(AnalyticsMetric, DateTime, String)>{};

    void exercise(
      ParsedNote note,
      DateTime date,
      AnalyticsMetric count,
      AnalyticsMetric duration,
      double? minutes,
    ) {
      final day = days[date];
      if (day == null) return;
      final source = AnalyticsSource(
        path: note.document.path,
        label: lifeTitle(note),
      );
      day.add(count, source, 1);
      if (minutes != null) {
        day.add(
          duration,
          AnalyticsSource(
            path: source.path,
            label: source.label,
            value: minutes,
          ),
          minutes,
        );
      }
    }

    void reading(
      DateTime date,
      AnalyticsMetric metric,
      String target,
      AnalyticsSource source,
    ) {
      final day = days[date];
      if (day == null) return;
      // Metadata and the action journal may describe the same book event.
      // Keep both sources visible, but count one unique book/day/action.
      day.source(metric, source);
      if (readingKeys.add((metric, date, _canonicalPath(target)))) {
        day.add(metric, source, 1, recordSource: false);
      }
    }

    for (final note in notes) {
      final path = note.document.path;
      if (!seenPaths.add(path) ||
          note.document.metadataOnly ||
          lifeExcluded(path, excluded) ||
          !note.document.isMarkdown ||
          path.split('/').last.startsWith('00 — ')) {
        continue;
      }
      final f = note.frontmatter;
      final kind = lifeText(f['type']);
      if (const {'collection-dashboard', 'home-dashboard'}.contains(kind)) {
        continue;
      }

      if (path == careJournalPath) {
        for (final event in _validCareEvents(note.document.text)) {
          if (lifeExcluded(event.path, excluded)) continue;
          days[_civilDay(event.date)]?.add(
            AnalyticsMetric.arachnidCare,
            AnalyticsSource(path: path, label: event.title),
            1,
          );
        }
        continue;
      }

      if (kind == 'vault-action') {
        final target = lifeText(f['target_path']).trim();
        if (target.isEmpty || lifeExcluded(target, excluded)) continue;
        final explicitDay = _parseDay(f['day']);
        final at = _parseDay(f['occurred_at'], localTimestamp: true);
        final date = at ?? explicitDay;
        if (date == null) continue;
        final action = lifeText(f['action']).trim().toLowerCase();
        // Reuse section labels and event title already understood by Life Log.
        final history = lifeHistory([note], excluded: excluded);
        final label = history.isEmpty
            ? '${lifeText(f['action'])} · ${lifeText(f['target_title'])}'
            : history.first.title;
        final source = AnalyticsSource(path: path, label: label);

        if (target.startsWith('Areas/Растения/')) {
          final plantActions = lifeSections
              .firstWhere((s) => s.key == 'plants')
              .actions;
          if (plantActions.any((name) => name.toLowerCase() == action)) {
            days[date]?.add(AnalyticsMetric.plantCare, source, 1);
          }
        } else if (target.startsWith('Areas/Книги/')) {
          final metric = switch (action) {
            'начал читать' => AnalyticsMetric.booksStarted,
            'прочитал' => AnalyticsMetric.booksFinished,
            _ => null,
          };
          if (metric != null) reading(date, metric, target, source);
        }
        continue;
      }

      if (path.startsWith('Areas/Книги/')) {
        final start = _parseDay(f['start_date']);
        final finish = _parseDay(f['finish_date']);
        final source = AnalyticsSource(path: path, label: lifeTitle(note));
        if (start != null) {
          reading(start, AnalyticsMetric.booksStarted, path, source);
        }
        if (finish != null) {
          reading(finish, AnalyticsMetric.booksFinished, path, source);
        }
        continue;
      }

      if (kind == 'watch-workout') {
        final date =
            _parseDay(f['date']) ??
            _parseDay(f['started_at'], localTimestamp: true);
        if (date == null) continue;
        final seconds = _number(f['duration_seconds'], whole: true);
        exercise(
          note,
          date,
          AnalyticsMetric.watchTrainingEntries,
          AnalyticsMetric.watchTrainingMinutes,
          seconds == null ? null : seconds / 60,
        );
        continue;
      }

      if (kind == 'training-log' || note.type == VaultEntityType.training) {
        final date = _parseDay(f['date']) ?? _parseDay(f['created']);
        if (date != null) {
          exercise(
            note,
            date,
            AnalyticsMetric.trainingEntries,
            AnalyticsMetric.trainingMinutes,
            _number(lifeField(note, 'metrics.duration')),
          );
        }
        continue;
      }

      final daily =
          note.type == VaultEntityType.daily ||
          path.startsWith('Daily/') ||
          path.contains('/Daily/');
      final pressure = path.startsWith('Areas/Давление/Дневник АД/');
      if (!daily && !pressure) continue;
      final date = _parseDay(f['date']) ?? _parseDay(f['created']);
      final day = days[date];
      if (day == null) continue;

      void observe(
        AnalyticsMetric metric,
        String key, {
        bool whole = false,
        bool positive = false,
        double? max,
      }) {
        final value = _number(
          f[key],
          whole: whole,
          positive: positive,
          max: max,
        );
        if (value == null) return;
        day.observe(
          metric,
          AnalyticsSource(path: path, label: lifeTitle(note), value: value),
          value,
        );
      }

      if (daily) {
        observe(AnalyticsMetric.steps, 'step', whole: true);
        observe(AnalyticsMetric.sleepHours, 'sleep', max: 24);
        observe(AnalyticsMetric.calories, 'calories');
        observe(
          AnalyticsMetric.watchHeartRate,
          'watch_heart_rate',
          positive: true,
        );
      }
      if (pressure) {
        observe(
          AnalyticsMetric.morningSystolic,
          'morning_systolic',
          positive: true,
        );
        observe(
          AnalyticsMetric.morningDiastolic,
          'morning_diastolic',
          positive: true,
        );
        observe(
          AnalyticsMetric.eveningSystolic,
          'evening_systolic',
          positive: true,
        );
        observe(
          AnalyticsMetric.eveningDiastolic,
          'evening_diastolic',
          positive: true,
        );
        observe(AnalyticsMetric.morningPulse, 'morning_pulse', positive: true);
        observe(AnalyticsMetric.eveningPulse, 'evening_pulse', positive: true);
      }
    }

    return AnalyticsReport._(range, [
      for (final entry in days.entries) AnalyticsDay._(entry.key, entry.value),
    ]);
  }
}

class _MutableDay {
  final values = <AnalyticsMetric, double>{};
  final samples = <AnalyticsMetric, int>{};
  final conflicts = <AnalyticsMetric>{};
  final sources = <AnalyticsMetric, List<AnalyticsSource>>{};

  void source(AnalyticsMetric metric, AnalyticsSource source) =>
      sources.putIfAbsent(metric, () => []).add(source);

  void add(
    AnalyticsMetric metric,
    AnalyticsSource item,
    double value, {
    bool recordSource = true,
  }) {
    if (recordSource) source(metric, item);
    values.update(metric, (old) => old + value, ifAbsent: () => value);
    samples.update(metric, (count) => count + 1, ifAbsent: () => 1);
  }

  void observe(AnalyticsMetric metric, AnalyticsSource item, double value) {
    source(metric, item);
    if (conflicts.contains(metric)) return;
    final previous = values[metric];
    if (previous != null && previous != value) {
      values.remove(metric);
      samples.remove(metric);
      conflicts.add(metric);
      return;
    }
    values[metric] = value;
    // Identical same-day notes are not additional health measurements.
    samples[metric] = 1;
  }
}

String _canonicalPath(String path) => path
    .trim()
    .replaceAll('\\', '/')
    .replaceFirst(RegExp(r'\.md$', caseSensitive: false), '');

double? _number(
  Object? value, {
  bool whole = false,
  bool positive = false,
  double? max,
}) {
  final text = lifeText(value).trim().replaceAll(',', '.');
  if (!RegExp(r'^\d+(?:\.\d+)?$').hasMatch(text)) return null;
  final n = double.tryParse(text);
  if (n == null ||
      !n.isFinite ||
      n < 0 ||
      (positive && n == 0) ||
      (whole && n != n.floorToDouble()) ||
      (max != null && n > max)) {
    return null;
  }
  return n;
}

/// Strictly validates the calendar component. DateTime.tryParse alone accepts
/// overflowing dates (e.g. November 50) and would invent a different day.
DateTime? _parseDay(Object? raw, {bool localTimestamp = false}) {
  var text = lifeText(raw).trim();
  final dotted = RegExp(r'^(\d{2})\.(\d{2})\.(\d{4})$').firstMatch(text);
  if (dotted != null) text = '${dotted[3]}-${dotted[2]}-${dotted[1]}';
  final match = RegExp(
    r'^(\d{4})-(\d{2})-(\d{2})(?:[T ](\d{2}):(\d{2})(?::(\d{2})(?:\.\d+)?)?(?:Z|[+-]\d{2}:?\d{2})?)?$',
  ).firstMatch(text);
  if (match == null) return null;
  final y = int.parse(match[1]!);
  final m = int.parse(match[2]!);
  final d = int.parse(match[3]!);
  final day = DateTime.utc(y, m, d);
  if (y < 1 || day.year != y || day.month != m || day.day != d) return null;
  if (match[4] != null) {
    final h = int.parse(match[4]!);
    final min = int.parse(match[5]!);
    final sec = int.tryParse(match[6] ?? '') ?? 0;
    if (h > 23 || min > 59 || sec > 59) return null;
    final timestamp = DateTime.tryParse(text);
    if (timestamp == null) return null;
    if (localTimestamp) return _civilDay(timestamp.toLocal());
  }
  return day;
}

/// Use the same Markdown table parser as Life Log, filtering calendar
/// overflows first. Empty/invalid rows are omitted, not converted to dates.
List<LifeEvent> _validCareEvents(String source) {
  final lines = source.split(RegExp(r'\r?\n'));
  for (var i = 0; i + 1 < lines.length; i++) {
    final header = lifeTableCells(lines[i]);
    final divider = lifeTableCells(lines[i + 1]);
    if (header?.length != 5 ||
        header![0] != 'Дата' ||
        header[2] != 'Событие' ||
        divider?.length != 5 ||
        !divider!.every((cell) => RegExp(r'^:?-{3,}:?$').hasMatch(cell))) {
      continue;
    }
    final filtered = [lines[i], lines[i + 1]];
    for (var j = i + 2; j < lines.length; j++) {
      final cells = lifeTableCells(lines[j]);
      if (cells?.length != 5) break;
      if (_parseDay(cells![0], localTimestamp: true) != null) {
        filtered.add(lines[j]);
      }
    }
    return readCareJournal(filtered.join('\n'));
  }
  return const [];
}
