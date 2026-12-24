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
  throw UnimplementedError('Care overview');
}
