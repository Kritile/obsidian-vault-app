import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/vault/life_analytics.dart';
import '../../core/vault/life_hub.dart';
import '../../shared/app_motion.dart';
import '../vault/note_screen.dart';

const _categories = {
  AnalyticsCategory.care: ('Уход', Icons.eco_outlined),
  AnalyticsCategory.training: ('Тренировки', Icons.fitness_center),
  AnalyticsCategory.reading: ('Чтение', Icons.menu_book_outlined),
  AnalyticsCategory.health: ('Здоровье', Icons.monitor_heart_outlined),
};

const _periods = [7, 30, 90, 365];

class LifeAnalyticsScreen extends ConsumerStatefulWidget {
  const LifeAnalyticsScreen({super.key});

  @override
  ConsumerState<LifeAnalyticsScreen> createState() =>
      _LifeAnalyticsScreenState();
}

class _LifeAnalyticsScreenState extends ConsumerState<LifeAnalyticsScreen> {
  int _period = 30;
  AnalyticsRange? _customRange;
  AnalyticsCategory _category = AnalyticsCategory.care;
  AnalyticsMetric _metric = AnalyticsMetric.arachnidCare;
  DateTime? _selectedDate;
  List<String> _excluded = const [];

  @override
  void initState() {
    super.initState();
    Future.microtask(_loadExclusions);
  }

  Future<void> _loadExclusions() async {
    if (!mounted) return;
    try {
      final vault = ref.read(vaultControllerProvider);
      if (!vault.ready) return;
      final data = await vault.store.read('__vellum_life_log_settings_v1__');
      if (data == null || !mounted) return;
      final decoded = jsonDecode(utf8.decode(data));
      if (decoded is Map && decoded['exclude'] is List) {
        setState(() {
          _excluded = (decoded['exclude'] as List)
              .map((item) => item.toString())
              .toList();
        });
      }
    } catch (_) {
      // The vault can be locked or its optional Life Log settings absent.
    }
  }

  AnalyticsRange _range(DateTime now) {
    final today = DateTime.utc(now.year, now.month, now.day);
    return _customRange ??
        AnalyticsRange(today.subtract(Duration(days: _period - 1)), today);
  }

  Future<void> _pickRange(AnalyticsRange current) async {
    final first = DateTime(2000);
    final today = DateTime.now();
    DateTime localDay(DateTime d) => DateTime(d.year, d.month, d.day);
    final selected = await showDateRangePicker(
      context: context,
      firstDate: first,
      lastDate: today,
      initialDateRange: DateTimeRange(
        start: localDay(current.start),
        end: localDay(current.end),
      ),
    );
    if (!mounted || selected == null) return;
    try {
      final custom = AnalyticsRange(selected.start, selected.end);
      setState(() {
        _customRange = custom;
        _selectedDate = null;
      });
    } on ArgumentError {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Выберите не более 366 календарных дней.'),
        ),
      );
    }
  }

  void _selectCategory(AnalyticsCategory category) {
    if (_category == category) return;
    setState(() {
      _category = category;
      _metric = AnalyticsMetric.values.firstWhere(
        (metric) => metric.category == category,
      );
      _selectedDate = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final vault = ref.watch(vaultControllerProvider);
    final motion = ref.watch(settingsControllerProvider).motionPreference;
    final colors = Theme.of(context).colorScheme;
    final range = _range(DateTime.now());
    final report = AnalyticsReport.build(
      vault.index.notes,
      range: range,
      excluded: _excluded,
    );
    final series = report.series(_metric);
    final dayIndex = _selectedIndex(report, series);
    final day = report.days[dayIndex];
    final metrics = AnalyticsMetric.values.where(
      (metric) => metric.category == _category,
    );
    final selectedRange = '${lifeDay(range.start)} — ${lifeDay(range.end)}';
    final durationMetricCount = switch (_metric) {
      AnalyticsMetric.trainingMinutes => AnalyticsMetric.trainingEntries,
      AnalyticsMetric.watchTrainingMinutes =>
        AnalyticsMetric.watchTrainingEntries,
      _ => null,
    };

    return Scaffold(
      appBar: AppBar(title: const Text('Аналитика')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(12),
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 850),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: colors.primaryContainer,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            Icons.insights,
                            color: colors.onPrimaryContainer,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'История в цифрах',
                            style: Theme.of(context).textTheme.titleLarge
                                ?.copyWith(color: colors.onPrimaryContainer),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Только фактические записи из локального Vault. Без прогнозов и вымышленных показателей.',
                            style: TextStyle(color: colors.onPrimaryContainer),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Период',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        for (final period in _periods)
                          ChoiceChip(
                            label: Text('$period дн.'),
                            selected: _customRange == null && _period == period,
                            onSelected: (_) {
                              setState(() {
                                _period = period;
                                _customRange = null;
                                _selectedDate = null;
                              });
                            },
                          ),
                        ActionChip(
                          avatar: const Icon(Icons.date_range, size: 18),
                          label: Text(
                            _customRange == null ? 'Даты' : 'Свой период',
                          ),
                          onPressed: () => _pickRange(range),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      selectedRange,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 14),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        for (final entry in _categories.entries)
                          ChoiceChip(
                            avatar: Icon(entry.value.$2, size: 17),
                            label: Text(entry.value.$1),
                            selected: entry.key == _category,
                            onSelected: (_) => _selectCategory(entry.key),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    // A fixed-width dropdown with soft wrapping is much more
                    // comfortable than 10 long health chips on cover screens.
                    InputDecorator(
                      decoration: const InputDecoration(
                        labelText: 'Показатель',
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<AnalyticsMetric>(
                          isExpanded: true,
                          value: _metric,
                          itemHeight: null,
                          items: [
                            for (final m in metrics)
                              DropdownMenuItem(
                                value: m,
                                child: Text(
                                  m.label,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                          ],
                          onChanged: (m) {
                            if (m == null) return;
                            setState(() {
                              _metric = m;
                              _selectedDate = null;
                            });
                          },
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    AnimatedSwitcher(
                      duration: motionDuration(
                        context,
                        motion,
                        expressive: 320,
                        balanced: 180,
                      ),
                      transitionBuilder: (child, animation) =>
                          FadeTransition(opacity: animation, child: child),
                      child: _SeriesCard(
                        key: ValueKey((_metric, range.start, range.end)),
                        range: range,
                        series: series,
                        durationCount: durationMetricCount == null
                            ? null
                            : report.series(durationMetricCount).total?.round(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    _ChartCard(
                      range: range,
                      series: series,
                      selected: dayIndex,
                      day: day,
                      onSelected: (index) {
                        setState(() => _selectedDate = report.days[index].date);
                      },
                    ),
                    const SizedBox(height: 10),
                    _SourceCard(
                      day: day,
                      metric: _metric,
                      onOpen: (source) {
                        final note = ref
                            .read(vaultControllerProvider)
                            .index
                            .byPath(source.path);
                        if (note == null) return;
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => NoteScreen(note: note),
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 14),
                    Text(switch (_category) {
                      AnalyticsCategory.care =>
                        'Кормление, полив и другие действия учитываются только при записи в журнале. Ноль означает отсутствие записей, а не отсутствие ухода.',
                      AnalyticsCategory.training =>
                        'Ручные и импортированные тренировки показаны отдельно: одна и та же тренировка может присутствовать в обоих источниках. Суммируется только известная длительность.',
                      AnalyticsCategory.reading =>
                        'Начало и завершение чтения считаются как уникальная книга на дату и действие. Повтор в карточке и журнале не увеличивает показатель за этот день.',
                      AnalyticsCategory.health =>
                        'Средние рассчитаны по дням с данными, без заполнения пропусков. Пульс часов — последнее сохранённое значение дня, не суточное среднее. Показатели не являются медицинской оценкой.',
                    }, style: Theme.of(context).textTheme.bodySmall),
                    const SizedBox(height: 16),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  int _selectedIndex(AnalyticsReport report, AnalyticsSeries series) {
    final selected = _selectedDate;
    if (selected != null) {
      final index = report.days.indexWhere((day) => day.date == selected);
      if (index >= 0) return index;
    }
    for (var i = series.values.length - 1; i >= 0; i--) {
      final value = series.values[i];
      if (value != null &&
          (series.metric.kind != AnalyticsValueKind.count || value > 0)) {
        return i;
      }
    }
    return series.values.length - 1;
  }
}

String _format(double? value) {
  if (value == null) return '—';
  if (value == value.roundToDouble()) return value.round().toString();
  final text = value.toStringAsFixed(2).replaceFirst(RegExp(r'0+$'), '');
  return text.replaceFirst(RegExp(r'\.$'), '').replaceAll('.', ',');
}

String _measurement(double? value, AnalyticsMetric metric) =>
    value == null ? 'Нет данных' : '${_format(value)} ${metric.unit}';

class _SeriesCard extends StatelessWidget {
  const _SeriesCard({
    required this.range,
    required this.series,
    required this.durationCount,
    super.key,
  });

  final AnalyticsRange range;
  final AnalyticsSeries series;
  final int? durationCount;

  @override
  Widget build(BuildContext context) {
    final metric = series.metric;
    final colors = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final isCount = metric.kind == AnalyticsValueKind.count;
    final isDuration = metric.kind == AnalyticsValueKind.duration;
    final lastHeartRate = metric == AnalyticsMetric.watchHeartRate;
    final headline = isCount || isDuration
        ? series.total
        : lastHeartRate
        ? series.values.whereType<double>().lastOrNull
        : series.average;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(metric.label, style: text.titleMedium),
            Text(
              isCount
                  ? 'Записано за период'
                  : isDuration
                  ? 'Сумма известных значений'
                  : lastHeartRate
                  ? 'Последнее значение за период'
                  : 'Среднее по дням с данными',
              style: text.bodySmall,
            ),
            const SizedBox(height: 6),
            Text(
              _measurement(headline, metric),
              style: text.headlineSmall?.copyWith(
                color: colors.primary,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              isCount
                  ? 'Дней с записями: ${series.coveredDays} из ${range.dayCount}'
                  : 'Дней с данными: ${series.coveredDays} из ${range.dayCount}',
            ),
            if (durationCount != null)
              Text(
                'Длительность указана у ${series.sampleCount} из $durationCount записей',
              ),
            if (metric == AnalyticsMetric.steps ||
                metric == AnalyticsMetric.calories)
              Text(
                'Суммарно по известным дням: ${_measurement(series.total, metric)}',
              ),
            if (series.conflictingDays > 0)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  'Дней с противоречащими значениями: ${series.conflictingDays}. Они не включены в расчёт.',
                  style: TextStyle(color: colors.error),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _ChartCard extends StatelessWidget {
  const _ChartCard({
    required this.range,
    required this.series,
    required this.selected,
    required this.day,
    required this.onSelected,
  });

  final AnalyticsRange range;
  final AnalyticsSeries series;
  final int selected;
  final AnalyticsDay day;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final metric = series.metric;
    final count = metric.kind == AnalyticsValueKind.count;
    final maxValue = series.values.whereType<double>().fold<double>(
      0,
      (a, b) => math.max(a, b),
    );
    final value = day.conflicting(metric)
        ? 'Противоречащие данные'
        : _measurement(day.value(metric), metric);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('По дням', style: Theme.of(context).textTheme.titleMedium),
            Text(
              maxValue > 0
                  ? 'Максимум: ${_measurement(maxValue, metric)}'
                  : 'Нет ненулевых значений',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 10),
            Semantics(
              label: 'График: ${metric.label}',
              hint: 'Дни можно выбирать кнопками под графиком',
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final width = constraints.maxWidth;
                  return GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapDown: (details) {
                      if (width <= 0) return;
                      final at =
                          (details.localPosition.dx /
                                  width *
                                  series.values.length)
                              .floor()
                              .clamp(0, series.values.length - 1);
                      onSelected(at);
                    },
                    child: SizedBox(
                      height: 126,
                      width: width,
                      child: CustomPaint(
                        painter: _BarPainter(
                          values: series.values,
                          count: count,
                          maximum: maxValue > 0 ? maxValue : 1,
                          selected: selected,
                          bar: colors.primary,
                          selectedBar: colors.tertiary,
                          selectedBackground: colors.primaryContainer,
                          grid: colors.outlineVariant,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  child: Text(
                    _shortDate(range.start),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
                Flexible(
                  child: Text(
                    _shortDate(range.end),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              count
                  ? 'Пустой день — нет записей.'
                  : 'Пустой день — нет данных. Точка — записанный ноль.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                IconButton(
                  tooltip: 'Предыдущий день',
                  onPressed: selected == 0
                      ? null
                      : () => onSelected(selected - 1),
                  icon: const Icon(Icons.chevron_left),
                ),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(lifeDay(day.date), textAlign: TextAlign.center),
                      Text(
                        value,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Следующий день',
                  onPressed: selected + 1 == series.values.length
                      ? null
                      : () => onSelected(selected + 1),
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

String _shortDate(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}';

class _BarPainter extends CustomPainter {
  const _BarPainter({
    required this.values,
    required this.count,
    required this.maximum,
    required this.selected,
    required this.bar,
    required this.selectedBar,
    required this.selectedBackground,
    required this.grid,
  });

  final List<double?> values;
  final bool count;
  final double maximum;
  final int selected;
  final Color bar, selectedBar, selectedBackground, grid;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 4 || values.isEmpty) return;
    final slot = size.width / values.length;
    final baseline = size.height - 3;
    final chartHeight = baseline - 3;
    final selectedPaint = Paint()
      ..color = selectedBackground.withValues(alpha: .42);
    canvas.drawRect(
      Rect.fromLTRB(selected * slot, 0, (selected + 1) * slot, size.height),
      selectedPaint,
    );
    final line = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (final part in [0.0, .5, 1.0]) {
      final y = baseline - chartHeight * part;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), line);
    }
    final paint = Paint();
    for (var index = 0; index < values.length; index++) {
      final value = values[index];
      if (value == null || (count && value == 0)) continue;
      paint.color = index == selected ? selectedBar : bar;
      final center = (index + .5) * slot;
      if (value == 0) {
        canvas.drawCircle(
          Offset(center, baseline),
          math.min(2.0, slot * .42),
          paint,
        );
        continue;
      }
      final width = math.min(18.0, slot * .72);
      final height = math.max(
        1.0,
        chartHeight * (value / maximum).clamp(0.0, 1.0),
      );
      final rect = Rect.fromLTRB(
        center - width / 2,
        baseline - height,
        center + width / 2,
        baseline,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          rect,
          Radius.circular(math.min(3.0, width / 2)),
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _BarPainter oldDelegate) =>
      oldDelegate.values != values ||
      oldDelegate.selected != selected ||
      oldDelegate.maximum != maximum ||
      oldDelegate.count != count ||
      oldDelegate.bar != bar ||
      oldDelegate.selectedBar != selectedBar ||
      oldDelegate.selectedBackground != selectedBackground ||
      oldDelegate.grid != grid;
}

class _SourceCard extends StatelessWidget {
  const _SourceCard({
    required this.day,
    required this.metric,
    required this.onOpen,
  });

  final AnalyticsDay day;
  final AnalyticsMetric metric;
  final ValueChanged<AnalyticsSource> onOpen;

  @override
  Widget build(BuildContext context) {
    final sources = day.sources(metric);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Источники дня',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            if (sources.isEmpty)
              const Text('Нет датированных записей для этого дня.'),
            for (final source in sources.take(30))
              InkWell(
                onTap: () => onOpen(source),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(
                    children: [
                      const Icon(Icons.description_outlined, size: 19),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(source.label),
                            Text(
                              source.value == null
                                  ? source.path.split('/').last
                                  : '${_measurement(source.value, metric)} · ${source.path.split('/').last}',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                      const Icon(Icons.chevron_right, size: 17),
                    ],
                  ),
                ),
              ),
            if (sources.length > 30)
              Text('Показано 30 из ${sources.length} источников.'),
          ],
        ),
      ),
    );
  }
}
