import 'care_overview.dart';
import 'life_hub.dart';
import 'vault_models.dart';

const carePlanFolder = 'Resources/График ухода';
class CareCheckPlan {
  const CareCheckPlan({required this.section,required this.targetPath,
    required this.action,required this.intervalDays,required this.firstCheck,this.paused=false});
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
CareCheckPlan? parseCareCheckPlan(ParsedNote note) => throw UnimplementedError();
String serializeCareCheckPlan(CareCheckPlan plan) => throw UnimplementedError();
Future<String> carePlanPath(CareCheckPlan plan) async => throw UnimplementedError();
CareCheckDue evaluateCareCheck(CareCheckPlan plan, CareOverviewRow row, DateTime now) => throw UnimplementedError();
