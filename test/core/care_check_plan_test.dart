import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/core/markdown/obsidian_parser.dart';
import 'package:pavel_vault/src/core/vault/care_overview.dart';
import 'package:pavel_vault/src/core/vault/care_check_plan.dart';
import 'package:pavel_vault/src/core/vault/life_hub.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';

const target='Areas/Паукообразные/Животные/A.md';
const plan=CareCheckPlan(section:'arachnids',targetPath:target,action:'Вода проверена',
  intervalDays:7,firstCheck:'2026-12-24');
ParsedNote note(String path,String source) => ObsidianParser().parse(VaultDocument(
  path:path,bytes:Uint8List.fromList(utf8.encode(source)),modifiedAt:DateTime(2026,12,24)));
final specimen=note(target,'---\ntype: specimen\n---\n# A');
CareOverviewRow row({String action='Вода проверена',DateTime? date,String path=target}) =>
  CareOverviewRow(note: specimen,last: date==null?null:LifeEvent(
    type:'care',title:'$action · A',path:path,date:date));
void main() {
  test('explicit first check is not inferred from missing or old journal', () {
    expect(evaluateCareCheck(plan,row(),DateTime(2026,12,23)).status,CareCheckStatus.upcoming);
    expect(evaluateCareCheck(plan,row(),DateTime(2026,12,24)).status,CareCheckStatus.today);
    expect(evaluateCareCheck(plan,row(date:DateTime(2026,12,20)),DateTime(2026,12,25)).date,'2026-12-24');
    expect(evaluateCareCheck(plan,row(),DateTime(2026,12,25)).status,CareCheckStatus.overdue);
  });
  test('only matching recorded action on or after first check advances date', () {
    final now=DateTime(2026,12,26);
    expect(evaluateCareCheck(plan,row(date:DateTime(2026,12,25)),now).date,'2027-01-01');
    expect(evaluateCareCheck(plan,row(action:'Корм принят',date:DateTime(2026,12,25)),now).date,'2026-12-24');
    expect(evaluateCareCheck(plan,row(path:'Areas/Паукообразные/Животные/B.md',date:DateTime(2026,12,25)),now).date,'2026-12-24');
    expect(evaluateCareCheck(plan,row(date:DateTime(2026,12,27)),now).date,'2026-12-24');
  });
  test('paused plan never produces due date and invalid plans do not parse', () async {
    const paused=CareCheckPlan(section:'arachnids',targetPath:target,action:'Вода проверена',
      intervalDays:7,firstCheck:'2026-12-24',paused:true);
    final path=await carePlanPath(paused);
    expect(evaluateCareCheck(paused,row(),DateTime(2026,12,30)).status,CareCheckStatus.paused);
    expect(evaluateCareCheck(paused,row(),DateTime(2026,12,30)).date,isNull);
    final source=serializeCareCheckPlan(paused);
    expect(parseCareCheckPlan(note(path,source))?.paused,isTrue);
    expect(parseCareCheckPlan(note(path,source.replaceFirst('2026-12-24','2026-02-31'))),isNull);
    expect(parseCareCheckPlan(note(path,source.replaceFirst('interval_days: 7','interval_days: 0'))),isNull);
    expect(parseCareCheckPlan(note('Areas/Любое.md',source)),isNull);
  });
  test('stable path separates target and action and roundtrips without modifying specimen', () async {
    const other=CareCheckPlan(section:'arachnids',targetPath:target,action:'Корм принят',
      intervalDays:7,firstCheck:'2026-12-24');
    final path=await carePlanPath(plan);
    expect(path,startsWith('$carePlanFolder/'));
    expect(path,isNot(await carePlanPath(other)));
    final decoded=parseCareCheckPlan(note(path,serializeCareCheckPlan(plan)))!;
    expect(decoded.targetPath,target);
    expect(decoded.action,plan.action);
    expect(decoded.intervalDays,7);
    expect(decoded.firstCheck,'2026-12-24');
  });
}
