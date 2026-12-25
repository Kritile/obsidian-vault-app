import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:pavel_vault/src/app/sync_controller.dart';
import 'package:pavel_vault/src/app/vault_controller.dart';
import 'package:pavel_vault/src/core/crypto/encrypted_object_store.dart';
import 'package:pavel_vault/src/core/vault/daily_note_service.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';
import 'package:pavel_vault/src/core/vault/tomorrow_plan.dart';

const path='Daily/24 December 2026.md';
final date=DateTime(2026,12,24);
const original='---\ncreated: 2026-12-24\nstep: 100\n---\n# Day\n\n### Что было сделано\n\n- Before - 1ч\n\n### Tomorrow\nkeep\n';
class _RaceSync extends SyncController {
  _RaceSync(this.vault):super(vault);
  final VaultController vault;
  String? race;
  Future<void> trigger(String path)async{
    if(race!=null){
      final value=race!;race=null;await vault.saveLocal(path,value);
    }
  }
  @override
  Future<void> saveNote(String path,String source)async{await trigger(path);await super.saveNote(path,source);}
  @override
  Future<String> saveEditedNote(String path,String source,{required String expectedHash,required EncryptedObjectStore expectedStore})async{
    await trigger(path);return super.saveEditedNote(path,source,expectedHash:expectedHash,expectedStore:expectedStore);
  }
  @override
  Future<String> saveEditedNoteQueued(String path,String source,{required String expectedHash,required EncryptedObjectStore expectedStore})async{
    await trigger(path);return super.saveEditedNoteQueued(path,source,expectedHash:expectedHash,expectedStore:expectedStore);
  }
  @override
  Future<String> saveNewNoteIfAbsent(String path,String source,{required EncryptedObjectStore expectedStore})async{
    await trigger(path);return super.saveNewNoteIfAbsent(path,source,expectedStore:expectedStore);
  }
}
Future<(VaultController,_RaceSync,DailyNoteService)> fixture()async{
  final dir=await Directory.systemTemp.createTemp('vellum-daily-cas-');
  addTearDown(()=>dir.delete(recursive:true));
  final vault=VaultController();
  await vault.initializeStoreForTesting(EncryptedObjectStore(rootDirectory:dir));
  final sync=_RaceSync(vault);sync.configure(null);addTearDown(sync.dispose);
  return (vault,sync,DailyNoteService(vault,sync));
}
void main(){
  setUpAll(()=>initializeDateFormatting('ru'));
  test('tomorrow checklist changes the selected duplicate line only, preserves CRLF and ignores examples',()async{
    final(vault,sync,service)=await fixture();
    final source=original.replaceFirst('### Tomorrow\nkeep',
      '### Что нужно сделать завтра\n\n- [ ] Same\n- [ ] Same\n```md\n- [ ] Example\n```\n<!--\n- [ ] Hidden\n-->\n%%\n- [ ] Hidden 2\n%%\n    - [ ] Indented code\n2. [X] Done\n\n### Тренировки\nkeep').replaceAll('\n','\r\n');
    final section=tomorrowPlanSection(source),tasks=tomorrowPlanTasks(section);
    expect(tasks.map((task)=>task.text),['Same','Same','Done']);
    expect(tasks.map((task)=>task.completed),[false,false,true]);
    final second=tasks[1];
    await vault.saveLocal(path,source);
    final note=vault.index.byPath(path)!;
    final newer=source.replaceFirst('step: 100','step: 200');
    sync.race=newer;
    await service.toggleTomorrowTask(date:date,original:note,task:second,completed:true,expectedStore:vault.store);
    final expected=newer.replaceFirst('- [ ] Same\r\n- [ ] Same','- [ ] Same\r\n- [x] Same');
    expect((await vault.read(path))!.text,expected);
    final updated=vault.index.byPath(path)!;
    final liveTasks=tomorrowPlanTasks(tomorrowPlanSection(updated.document.text));
    sync.race=expected.replaceFirst('- [ ] Same','- [ ] Changed');
    await expectLater(service.toggleTomorrowTask(date:date,original:updated,task:liveTasks.last,
      completed:false,expectedStore:vault.store),throwsStateError);
    expect((await vault.read(path))!.text,expected.replaceFirst('- [ ] Same','- [ ] Changed'));
  });
  test('native daily metric patch preserves other metrics, body and concurrent edits; detects same-field conflict',()async{
    final (vault,sync,service)=await fixture();
    final source=original.replaceFirst('step: 100','step: 100\nsleep: 6.5\ncalories: 1800\nvellum_watch_import: retained');
    await vault.saveLocal(path,source);
    final snapshot=vault.index.byPath(path)!;
    final newer=source.replaceFirst('sleep: 6.5','sleep: 7').replaceFirst('### Tomorrow\nkeep','### Tomorrow\nkeep newer');
    await vault.saveLocal(path,newer);
    sync.race=newer.replaceFirst('- Before - 1ч','- Before - 1ч\n- Concurrent - 2ч');
    await service.updateMetrics(date:date,original:snapshot,changes:{'step':'0'},expectedStore:vault.store);
    final latest=vault.index.byPath(path)!;
    expect(latest.frontmatter['step'].toString(),'0');
    expect(latest.frontmatter['sleep'].toString(),'7');
    expect(latest.frontmatter['calories'].toString(),'1800');
    expect(latest.frontmatter['vellum_watch_import'],'retained');
    expect(latest.body,contains('keep newer'));
    expect(latest.body,contains('Concurrent'));
    await expectLater(service.updateMetrics(date:date,original:snapshot,changes:{'sleep':'8'},expectedStore:vault.store),throwsStateError);
    sync.race=vault.parser.updateFrontmatter(latest.document.text,['step'],777);
    await expectLater(service.updateMetrics(date:date,original:latest,changes:{'step':'123'},expectedStore:vault.store),throwsStateError);
    expect(vault.index.byPath(path)!.frontmatter['step'].toString(),'777');
    final after=vault.index.byPath(path)!;
    await service.updateMetrics(date:date,original:after,changes:{'calories':''},expectedStore:vault.store);
    expect(vault.index.byPath(path)!.frontmatter['calories'],isNull);
    await expectLater(service.updateMetrics(date:date,original:vault.index.byPath(path)!,changes:{'step':'-1'},expectedStore:vault.store),throwsArgumentError);
    expect(vault.index.byPath(path)!.frontmatter['step'].toString(),'777');
  });
  test('ambiguous and mismatched date notes cannot receive metric edits',()async{
    final (vault,_,service)=await fixture();
    await vault.saveLocal(path,original);
    final snapshot=vault.index.byPath(path)!;
    await vault.saveLocal('Daily/duplicate.md',original);
    await expectLater(service.updateMetrics(date:date,original:snapshot,changes:{'step':'1'},expectedStore:vault.store),throwsStateError);
    expect((await vault.read(path))!.text,original);
    expect((await vault.read('Daily/duplicate.md'))!.text,original);
    await expectLater(service.updateMetrics(date:date.add(const Duration(days:1)),original:snapshot,changes:{'step':'1'},expectedStore:vault.store),throwsStateError);
  });
  test('work correction touches exactly one real line and preserves a concurrent append, YAML and code blocks',()async{
    final (vault,sync,service)=await fixture();
    final source=original.replaceFirst('### Tomorrow','```text\n- Before - 1ч\n```\n\n### Tomorrow').replaceAll('\n','\r\n');
    await vault.saveLocal(path,source);
    final entry=vault.index.workEntries(ReportPeriod(start:date,end:date,type:'daily')).single;
    final newer=source.replaceFirst('step: 100','step: 200').replaceFirst('### Tomorrow','- Concurrent - 2ч\r\n\r\n### Tomorrow');
    sync.race=newer;
    await service.updateWorkEntry(original:entry,description:'Corrected',hours:1.5,projects:['Project'],expectedStore:vault.store);
    final saved=(await vault.read(path))!.text;
    expect(saved,newer.replaceFirst('- Before - 1ч','- Corrected - 1.5ч - #Project'));
    await expectLater(service.updateWorkEntry(original:entry,description:'Stale',hours:1,projects:[],expectedStore:vault.store),throwsStateError);
    expect((await vault.read(path))!.text,saved);
  });
  test('work correction rejects duplicate, stale and invalid lines rather than overwriting',()async{
    final (vault,sync,service)=await fixture();
    await vault.saveLocal(path,original);
    final entry=vault.index.workEntries(ReportPeriod(start:date,end:date,type:'daily')).single;
    sync.race=original.replaceFirst('- Before - 1ч','- Before - 1ч\n- Before - 1ч');
    await expectLater(service.updateWorkEntry(original:entry,description:'Corrected',hours:2,projects:[],expectedStore:vault.store),throwsStateError);
    final current=(await vault.read(path))!.text;
    expect(current,contains('- Before - 1ч\n- Before - 1ч'));
    await expectLater(service.updateWorkEntry(original:entry,description:'Corrected',hours:0,projects:[],expectedStore:vault.store),throwsArgumentError);
    expect((await vault.read(path))!.text,current);
  });
  test('work correction refuses noncanonical and ambiguous sections; preserves comments',()async{
    final (vault,_,service)=await fixture();
    final source=original.replaceFirst('### Tomorrow','<!--\n- Before - 1ч\n-->\n\n### Tomorrow');
    await vault.saveLocal(path,source);
    final entry=vault.index.workEntries(ReportPeriod(start:date,end:date,type:'daily')).first;
    await service.updateWorkEntry(original:entry,description:'Corrected',hours:2,projects:[],expectedStore:vault.store);
    expect((await vault.read(path))!.text,source.replaceFirst('- Before - 1ч','- Corrected - 2ч'));
    final duplicateHeading=original.replaceFirst('### Tomorrow','### Что было сделано\n\nOther\n\n### Tomorrow');
    await vault.saveLocal(path,duplicateHeading);
    final duplicate=vault.index.workEntries(ReportPeriod(start:date,end:date,type:'daily')).first;
    await expectLater(service.updateWorkEntry(original:duplicate,description:'No',hours:2,projects:[],expectedStore:vault.store),throwsStateError);
    expect((await vault.read(path))!.text,duplicateHeading);
    final unusual=original.replaceFirst('- Before - 1ч','- Before, 1 ч');
    await vault.saveLocal(path,unusual);
    final legacy=vault.index.workEntries(ReportPeriod(start:date,end:date,type:'daily')).first;
    expect(vault.workCodec.canEdit(legacy),isFalse);
    await expectLater(service.updateWorkEntry(original:legacy,description:'No',hours:2,projects:[],expectedStore:vault.store),throwsStateError);
    expect((await vault.read(path))!.text,unusual);
  });
  test('tomorrow plan edits the unique complete section and preserves unrelated changes on race',()async{
    final (vault,sync,service)=await fixture();
    final source=original.replaceFirst('### Tomorrow\nkeep','### Что нужно сделать завтра\n\n- [ ] Before\n#### Details\nNested text\n\n### Тренировки\nkeep').replaceAll('\n','\r\n');
    await vault.saveLocal(path,source);
    final snapshot=vault.index.byPath(path)!;
    final newer=source.replaceFirst('step: 100','step: 200').replaceFirst('- Before - 1ч','- Before - 1ч\r\n- Concurrent - 2ч');
    sync.race=newer;
    await service.updateTomorrowPlan(date:date,original:snapshot,
      body:'- [ ] After\n#### Details\nNested edit',expectedStore:vault.store);
    final saved=(await vault.read(path))!.text;
    expect(saved,newer.replaceFirst('- [ ] Before\r\n#### Details\r\nNested text','- [ ] After\r\n#### Details\r\nNested edit'));
    final latest=vault.index.byPath(path)!;
    sync.race=saved.replaceFirst('Nested edit','Another edit');
    await expectLater(service.updateTomorrowPlan(date:date,original:latest,body:'My correction',expectedStore:vault.store),throwsStateError);
    expect((await vault.read(path))!.text,saved.replaceFirst('Nested edit','Another edit'));
    final after=vault.index.byPath(path)!;
    await service.updateTomorrowPlan(date:date,original:after,body:'',expectedStore:vault.store);
    final cleared=(await vault.read(path))!.text;
    expect(cleared,contains('### Что нужно сделать завтра\r\n'));
    expect(cleared,isNot(contains('Another edit')));
    expect(cleared,contains('### Тренировки\r\nkeep'));
    expect(cleared,contains('- Concurrent - 2ч'));
  });
  test('tomorrow plan can append only safely, rejects duplicate headings and unsafe new Markdown',()async{
    final (vault,_,service)=await fixture();
    await vault.saveLocal(path,original);
    final current=vault.index.byPath(path)!;
    await service.updateTomorrowPlan(date:date,original:current,body:'- [ ] New plan',expectedStore:vault.store);
    final added=(await vault.read(path))!.text;
    expect(added,startsWith(original));
    expect(added,contains('### Что нужно сделать завтра\n\n- [ ] New plan'));
    final snapshot=vault.index.byPath(path)!;
    await expectLater(service.updateTomorrowPlan(date:date,original:snapshot,body:'### Break section',expectedStore:vault.store),throwsArgumentError);
    expect((await vault.read(path))!.text,added);
    final duplicate='$added\n### Что нужно сделать завтра\nAnother';
    await vault.saveLocal(path,duplicate);
    await expectLater(service.updateTomorrowPlan(date:date,original:vault.index.byPath(path)!,body:'No',expectedStore:vault.store),throwsStateError);
    expect((await vault.read(path))!.text,duplicate);
    final fence='$original\n```text\nUnclosed';
    await vault.saveLocal(path,fence);
    await expectLater(service.updateTomorrowPlan(date:date,original:vault.index.byPath(path)!,body:'No',expectedStore:vault.store),throwsA(anything));
    expect((await vault.read(path))!.text,fence);
  });
  test('invalid daily health values do not create a note or queue invalid data',()async{
    final (vault,_,service)=await fixture();
    await expectLater(service.create(date:date,steps:'-1'),throwsArgumentError);
    await expectLater(service.create(date:date,sleep:'NaN'),throwsArgumentError);
    await expectLater(service.create(date:date,sleep:'25'),throwsArgumentError);
    await expectLater(service.create(date:date,calories:'-4'),throwsArgumentError);
    expect(await vault.read(path),isNull);
  });
  test('measured zero survives daily YAML and comma sleep is normalized',()async{
    final (vault,_,service)=await fixture();
    final zeroPath=await service.create(date:date,steps:'0',sleep:'0',calories:'0');
    final zero=vault.parser.parse((await vault.read(zeroPath))!).frontmatter;
    expect(double.tryParse(zero['step'].toString()),0);
    expect(double.tryParse(zero['sleep'].toString()),0);
    expect(double.tryParse(zero['calories'].toString()),0);
    final secondPath=await service.create(date:date.add(const Duration(days:1)),sleep:'7,5');
    final second=vault.parser.parse((await vault.read(secondPath))!).frontmatter;
    expect(double.tryParse(second['sleep'].toString()),7.5);
    expect(second['step'],isNull);
    expect(second['calories'],isNull);
  });
  test('daily work append re-reads on race and preserves concurrent work and watch data',()async{
    final (vault,sync,service)=await fixture();
    await vault.saveLocal(path,original);
    sync.race=original.replaceFirst('step: 100','step: 200').replaceFirst('- Before - 1ч','- Before - 1ч\n- Concurrent - 2ч');
    await service.addWorkEntry(date:date,description:'My work',hours:3,projects:['Project']);
    final saved=(await vault.read(path))!.text;
    expect(saved,contains('step: 200'));
    expect(saved,contains('- Before - 1ч'));
    expect(saved,contains('- Concurrent - 2ч'));
    expect(saved,contains('- My work - 3ч - #Project'));
    expect(saved,contains('### Tomorrow\nkeep'));
    expect(RegExp('My work').allMatches(saved).length,1);
  });
  test('daily creation cannot overwrite a note created on another device at save boundary',()async{
    final (vault,sync,service)=await fixture();
    sync.race=original;
    await expectLater(service.create(date:date,steps:'777'),throwsA(anything));
    expect((await vault.read(path))!.text,original);
  });
  test('invalid work entry leaves previous note unchanged',()async{
    final (vault,_,service)=await fixture();
    await vault.saveLocal(path,original);
    await expectLater(service.addWorkEntry(date:date,description:'invalid',hours:-1,projects:[]),throwsA(anything));
    expect((await vault.read(path))!.text,original);
  });
}
