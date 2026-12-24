import 'dart:convert';

import 'package:cryptography/cryptography.dart';

import 'care_overview.dart';
import 'life_hub.dart';
import 'vault_models.dart';

const carePlanFolder = 'Resources/График ухода';

class CareCheckPlan {
  const CareCheckPlan({
    required this.section,
    required this.targetPath,
    required this.action,
    required this.intervalDays,
    required this.firstCheck,
    this.paused = false,
  });
  final String section, targetPath, action, firstCheck;
  final int intervalDays;
  final bool paused;
}

enum CareCheckStatus { upcoming, today, overdue, paused }

class CareCheckDue {
  const CareCheckDue(this.status, this.date);
  final CareCheckStatus status;
  final String? date;
}

/// Strict calendar date, not an instant; UTC is only used for calendar
/// arithmetic so daylight-saving transitions cannot shift the next day.
DateTime? parseCareCheckDay(String value) {
  final m = RegExp(r'^([0-9]{4})-([0-9]{2})-([0-9]{2})$').firstMatch(value);
  if (m == null) return null;
  final year = int.parse(m[1]!);
  if (year < 1900 || year > 9999) return null;
  final d = DateTime.utc(year, int.parse(m[2]!), int.parse(m[3]!));
  return lifeDay(d) == value ? d : null;
}

bool validCareCheckPlan(CareCheckPlan plan) {
  final section = lifeSections.where((s) => s.key == plan.section).firstOrNull;
  if (section == null || !['arachnids', 'plants'].contains(section.key)) return false;
  final actions = section.key == 'arachnids' ? careActions : section.actions;
  final segments = plan.targetPath.split('/');
  return actions.contains(plan.action) &&
      plan.intervalDays >= 1 && plan.intervalDays <= 3650 &&
      parseCareCheckDay(plan.firstCheck) != null &&
      plan.targetPath.startsWith('${section.folder}/') &&
      plan.targetPath.toLowerCase().endsWith('.md') &&
      !plan.targetPath.contains('\\') &&
      !plan.targetPath.codeUnits.any((c) => c < 32 || c == 127) &&
      segments.every((part) => part.isNotEmpty && part != '.' && part != '..') &&
      !segments.last.startsWith('00 — ') && !segments.last.startsWith('_') &&
      !lifeExcluded(plan.targetPath);
}

CareCheckPlan? parseCareCheckPlan(ParsedNote note) {
  final path = note.document.path;
  if (!path.startsWith('$carePlanFolder/') ||
      !RegExp(r'^check-[a-f0-9]{64}\.md$').hasMatch(path.split('/').last) ||
      path.substring(carePlanFolder.length + 1).contains('/')) {
    return null;
  }
  final f = note.frontmatter;
  if (f['type'] != 'care-check-plan' ||
      f['section'] is! String || f['target_path'] is! String ||
      f['action'] is! String || f['interval_days'] is! int ||
      f['first_check'] is! String || f['paused'] is! bool) {
    return null;
  }
  final plan = CareCheckPlan(
    section: f['section'] as String,
    targetPath: f['target_path'] as String,
    action: f['action'] as String,
    intervalDays: f['interval_days'] as int,
    firstCheck: f['first_check'] as String,
    paused: f['paused'] as bool,
  );
  return validCareCheckPlan(plan) ? plan : null;
}

String serializeCareCheckPlan(CareCheckPlan plan) {
  if (!validCareCheckPlan(plan)) throw ArgumentError('Некорректный план ухода');
  return lifeMarkdown({
    'type': 'care-check-plan',
    'section': plan.section,
    'target_path': plan.targetPath,
    'action': plan.action,
    'interval_days': plan.intervalDays,
    'first_check': plan.firstCheck,
    'paused': plan.paused,
  }, 'План проверки ухода',
    'Пользовательский интервал проверки. Не является рекомендацией по содержанию и не добавляет записи в журнал автоматически.');
}

Future<String> carePlanPath(CareCheckPlan plan) async {
  if (!validCareCheckPlan(plan)) throw ArgumentError('Некорректный план ухода');
  final key = jsonEncode([plan.section, plan.targetPath, plan.action]);
  final digest = await Sha256().hash(utf8.encode(key));
  final hex = digest.bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return '$carePlanFolder/check-$hex.md';
}

CareCheckDue evaluateCareCheck(CareCheckPlan plan, CareOverviewRow row, DateTime now) {
  if (!validCareCheckPlan(plan) || row.note.document.path != plan.targetPath) {
    throw ArgumentError('План не соответствует записи');
  }
  if (plan.paused) return const CareCheckDue(CareCheckStatus.paused, null);
  final today = parseCareCheckDay(lifeDay(now.toLocal()))!;
  final first = parseCareCheckDay(plan.firstCheck)!;
  var due = first;
  final event = row.last;
  if (event != null &&
      event.path == plan.targetPath &&
      event.type == (plan.section == 'arachnids' ? 'care' : 'collection') &&
      event.title.split(' · ').first == plan.action &&
      !event.date.isAfter(now)) {
    final day = parseCareCheckDay(lifeDay(event.date.toLocal()))!;
    if (!day.isBefore(first)) due = day.add(Duration(days: plan.intervalDays));
  }
  final status = due.isBefore(today) ? CareCheckStatus.overdue :
    due == today ? CareCheckStatus.today : CareCheckStatus.upcoming;
  return CareCheckDue(status, lifeDay(due));
}
