import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/core/markdown/obsidian_parser.dart';
import 'package:pavel_vault/src/core/vault/care_check_plan.dart';
import 'package:pavel_vault/src/core/vault/care_schedule.dart';
import 'package:pavel_vault/src/core/vault/life_hub.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';

ParsedNote note(String path,String source)=>ObsidianParser().parse(VaultDocument(
  path:path,bytes:Uint8List.fromList(utf8.encode(source)),modifiedAt:DateTime(2026,12,25)));
Future<ParsedNote> planNote(CareCheckPlan plan)async=>note(await carePlanPath(plan),serializeCareCheckPlan(plan));

void main(){
  test('combined schedules use only explicit plans and exact matching factual journal events',()async{
    const spider='Areas/Паукообразные/Животные/A.md',plant='Areas/Растения/P.md';
    const a=CareCheckPlan(section:'arachnids',targetPath:spider,action:'Вода проверена',
      intervalDays:7,firstCheck:'2026-12-24');
    const b=CareCheckPlan(section:'plants',targetPath:plant,action:'Полил',
      intervalDays:5,firstCheck:'2026-12-24');
    final notes=[
      note(spider,'---\ntype: specimen\n---\n# A'),
      note(plant,'---\ntype: plant\n---\n# P'),
      note('Areas/Растения/Unplanned.md','---\ntype: plant\n---\n# Unplanned'),
      await planNote(a),await planNote(b),
    ];
    final result=careSchedule(notes:notes,now:DateTime(2026,12,25,12),events:[
      LifeEvent(type:'care',title:'Корм принят · A',path:spider,date:DateTime(2026,12,25)),
      LifeEvent(type:'care',title:'Вода проверена · A',path:spider,date:DateTime(2026,12,26)),
      LifeEvent(type:'collection',title:'Полил · P',path:plant,date:DateTime(2026,12,25)),
    ]);
    expect(result.length,2);
    expect(result.first.plan?.targetPath,spider);
    expect(result.first.due?.status,CareCheckStatus.overdue);
    expect(result.first.target?.last,isNull);
    expect(result.last.due?.date,'2026-12-30');
    expect(result.last.target?.last?.title,'Полил · P');
    expect(result.last.due?.status,CareCheckStatus.upcoming);
  });
  test('duplicate, missing and malformed plans never count as due; paused remains paused',()async{
    const a=CareCheckPlan(section:'arachnids',targetPath:'Areas/Паукообразные/Животные/A.md',
      action:'Вода проверена',intervalDays:7,firstCheck:'2026-12-24');
    const b=CareCheckPlan(section:'plants',targetPath:'Areas/Растения/Missing.md',
      action:'Полил',intervalDays:5,firstCheck:'2026-12-24');
    const c=CareCheckPlan(section:'plants',targetPath:'Areas/Растения/Paused.md',
      action:'Полил',intervalDays:5,firstCheck:'2026-12-24',paused:true);
    final result=careSchedule(notes:[
      note(a.targetPath,'---\ntype: specimen\n---\n# A'),
      note(c.targetPath,'---\ntype: plant\n---\n# Paused'),
      await planNote(a),note('$carePlanFolder/check-${List.filled(64,'a').join()}.md',serializeCareCheckPlan(a)),
      await planNote(b),await planNote(c),
      note('$carePlanFolder/check-${List.filled(64,'b').join()}.md','---\ntype: care-check-plan\n---\n# Malformed'),
      note('$carePlanFolder/README.md','# Help'),
    ],events:const [],now:DateTime(2026,12,25));
    expect(result.length,4);
    expect(result.where((e)=>e.needsCheck),isEmpty);
    expect(result.singleWhere((e)=>e.issue==CareScheduleIssue.duplicate).sources.length,2);
    expect(result.singleWhere((e)=>e.issue==CareScheduleIssue.missingTarget).due,isNull);
    expect(result.singleWhere((e)=>e.issue==CareScheduleIssue.invalidPlan).plan,isNull);
    expect(result.singleWhere((e)=>e.due?.status==CareCheckStatus.paused).due?.date,isNull);
  });
}
