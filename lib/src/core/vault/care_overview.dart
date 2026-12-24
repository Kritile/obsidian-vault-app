import 'life_hub.dart';
import 'vault_models.dart';

class CareOverviewRow {
  const CareOverviewRow({required this.note, this.last, this.daysSince});
  final ParsedNote note;
  final LifeEvent? last;
  final int? daysSince;
}

List<CareOverviewRow> careOverview({
  required Iterable<ParsedNote> notes,
  required LifeSection section,
  required Iterable<LifeEvent> events,
  required String action,
  required DateTime now,
}) {
  final actions = section.key == 'arachnids'
      ? careActions
      : section.key == 'plants'
          ? section.actions
          : const <String>[];
  if (!actions.contains(action)) {
    throw ArgumentError.value(action, 'action', 'Unsupported care action');
  }
  final entries = notes.where((note) =>
      section.includes(note) && !lifeExcluded(note.document.path)).toList();
  final paths = entries.map((note) => note.document.path).toSet();
  final lastByPath = <String, LifeEvent>{};
  final eventType = section.key == 'arachnids' ? 'care' : 'collection';
  for (final event in events) {
    if (event.type != eventType || !paths.contains(event.path) ||
        event.title.split(' · ').first != action || event.date.isAfter(now)) {
      continue;
    }
    final last = lastByPath[event.path];
    if (last == null || event.date.isAfter(last.date)) {
      lastByPath[event.path] = event;
    }
  }
  final today = _calendarDay(now);
  final rows = [
    for (final note in entries)
      CareOverviewRow(
        note: note,
        last: lastByPath[note.document.path],
        daysSince: lastByPath[note.document.path] == null
            ? null
            : today.difference(_calendarDay(lastByPath[note.document.path]!.date)).inDays,
      ),
  ];
  rows.sort((a, b) {
    if (a.daysSince == null && b.daysSince != null) return -1;
    if (a.daysSince != null && b.daysSince == null) return 1;
    final byAge = (b.daysSince ?? 0).compareTo(a.daysSince ?? 0);
    if (byAge != 0) return byAge;
    final byTitle = lifeTitle(a.note).toLowerCase().compareTo(lifeTitle(b.note).toLowerCase());
    return byTitle != 0 ? byTitle : a.note.document.path.compareTo(b.note.document.path);
  });
  return rows;
}

DateTime _calendarDay(DateTime time) {
  final local = time.toLocal();
  return DateTime.utc(local.year, local.month, local.day);
}
