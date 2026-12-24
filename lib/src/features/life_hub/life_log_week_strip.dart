import 'package:flutter/material.dart';
import '../../core/cache/storage_models.dart';
import '../../core/vault/life_hub.dart';
import '../../shared/app_motion.dart';

/// Local calendar buckets, rather than elapsed 24-hour windows, also handle
/// daylight-saving transitions and date-only records correctly.
Map<DateTime, int> lifeWeekCounts(Iterable<LifeEvent> events, DateTime now) {
  final counts = <DateTime, int>{
    for (var offset = 6; offset >= 0; offset--)
      DateTime(now.year, now.month, now.day - offset): 0,
  };
  final latest = now.add(const Duration(minutes: 1));
  for (final event in events) {
    if (event.date.isAfter(latest)) continue;
    final date = DateTime(event.date.year, event.date.month, event.date.day);
    final count = counts[date];
    if (count != null) counts[date] = count + 1;
  }
  return counts;
}

class LifeLogWeekStrip extends StatelessWidget {
  const LifeLogWeekStrip({
    super.key,
    required this.now,
    required this.events,
    required this.selectedDay,
    required this.motion,
    required this.onSelect,
  });

  final DateTime now;
  final Iterable<LifeEvent> events;
  final DateTime? selectedDay;
  final MotionPreference motion;
  final ValueChanged<DateTime> onSelect;

  static const _weekday = ['Пн', 'Вт', 'Ср', 'Чт', 'Пт', 'Сб', 'Вс'];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final counts = lifeWeekCounts(events, now);
    final max = counts.values.fold(1, (a, b) => a > b ? a : b);
    final duration = motionDuration(context, motion);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Последние 7 дней', style: theme.textTheme.labelLarge),
            const SizedBox(height: 6),
            LayoutBuilder(
              builder: (context, constraints) {
                final width = (constraints.maxWidth / 7).clamp(44.0, 100.0).toDouble();
                return SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  reverse: true,
                  child: Row(
                    children: [
                      for (final entry in counts.entries)
                        SizedBox(
                          width: width,
                          child: _DayTile(
                            day: entry.key,
                            count: entry.value,
                            proportion: entry.value / max,
                            selected: selectedDay != null &&
                                DateUtils.isSameDay(selectedDay, entry.key),
                            today: DateUtils.isSameDay(now, entry.key),
                            weekday: _weekday[entry.key.weekday - 1],
                            duration: duration,
                            onTap: () => onSelect(entry.key),
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
            const SizedBox(height: 4),
            Text('Нажмите день, чтобы открыть его записи',
                style: theme.textTheme.labelSmall),
          ],
        ),
      ),
    );
  }
}

class _DayTile extends StatelessWidget {
  const _DayTile({required this.day, required this.count,
    required this.proportion, required this.selected, required this.today,
    required this.weekday, required this.duration, required this.onTap});

  final DateTime day;
  final int count;
  final double proportion;
  final bool selected, today;
  final String weekday;
  final Duration duration;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), colors = theme.colorScheme;
    final accent = selected ? colors.onPrimaryContainer : colors.primary;
    final label = '${lifeDay(day)} · $count записей';
    return Tooltip(
      message: label,
      child: Semantics(
        label: label,
        button: true,
        selected: selected,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2),
          child: Material(
            color: selected ? colors.primaryContainer : colors.surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
              side: today ? BorderSide(color: colors.primary) : BorderSide.none,
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 3),
                child: Column(
                  children: [
                    Text(weekday, style: theme.textTheme.labelSmall),
                    Text('${day.day}', style: theme.textTheme.labelLarge),
                    const SizedBox(height: 4),
                    SizedBox(
                      height: 24,
                      child: Align(
                        alignment: Alignment.bottomCenter,
                        child: AnimatedContainer(
                          duration: duration,
                          curve: Curves.easeOutCubic,
                          width: 10,
                          height: count == 0 ? 2 : 4 + 20 * proportion,
                          decoration: BoxDecoration(
                            color: count == 0 ? colors.outlineVariant : accent,
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                      ),
                    ),
                    Text('$count', maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
