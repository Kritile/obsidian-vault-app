import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:pavel_vault/src/app/report_controller.dart';
import 'package:pavel_vault/src/app/sync_controller.dart';
import 'package:pavel_vault/src/app/vault_controller.dart';
import 'package:pavel_vault/src/core/crypto/encrypted_object_store.dart';
import 'package:pavel_vault/src/core/vault/report_layout.dart';

class _RaceSync extends SyncController {
  _RaceSync(this.vault):super(vault);
  final VaultController vault;
  String? racePath,raceSource;
  Future<void> trigger(String path)async{
    if(path==racePath){racePath=null;await vault.saveLocal(path,raceSource!);}
  }
  @override
  Future<void> saveNote(String path,String source)async{await trigger(path);await super.saveNote(path,source);}
  @override
  Future<String> saveNewNoteQueued(String path,String source,{required EncryptedObjectStore expectedStore})async{
    await trigger(path);return super.saveNewNoteQueued(path,source,expectedStore:expectedStore);
  }
  @override
  Future<String> saveEditedNoteQueued(String path,String source,{required String expectedHash,required EncryptedObjectStore expectedStore})async{
    await trigger(path);return super.saveEditedNoteQueued(path,source,expectedHash:expectedHash,expectedStore:expectedStore);
  }
}
Future<(VaultController,_RaceSync,ReportController)> fixture()async{
  final dir=await Directory.systemTemp.createTemp('vellum-report-safe-');
  addTearDown(()=>dir.delete(recursive:true));
  final vault=VaultController();
  await vault.initializeStoreForTesting(EncryptedObjectStore(rootDirectory:dir));
  final sync=_RaceSync(vault);sync.configure(null);addTearDown(sync.dispose);
  final report=ReportController(vault,sync:sync);
  return(vault,sync,report);
}
void main(){

  test('saving layout records removed blocks and keeps unchanged bytes stable',()async{
    final (vault,_,report)=await fixture();
    final prior=ReportLayoutConfig(blocks:[
      const ReportBlockDefinition(id:'daily',title:'Daily',kind:'daily'),
      ReportBlockDefinition(id:'custom',title:'Removed',kind:'custom',updatedAt:DateTime.utc(2026,12,23)),
    ]);
    await vault.saveLocal(ReportLayoutConfig.path,prior.encode());
    await report.refresh();
    await report.saveLayout(const ReportLayoutConfig(blocks:[ReportBlockDefinition(id:'daily',title:'Daily',kind:'daily')]));
    final updated=ReportLayoutConfig.decode((await vault.read(ReportLayoutConfig.path))!.text);
    expect(updated.deleted.containsKey('custom'),isTrue);
    expect(ReportLayoutConfig.merge(updated,prior).blocks.map((b)=>b.id),['daily']);
    final saved=(await vault.read(ReportLayoutConfig.path))!;
    await report.saveLayout(updated);
    expect((await vault.read(ReportLayoutConfig.path))!.text,saved.text);
    expect((await vault.read(ReportLayoutConfig.path))!.modifiedAt,saved.modifiedAt);
  });

  setUpAll(()=>initializeDateFormatting('ru'));
  test('periodic report cannot overwrite a report created by another device at write boundary',()async{
    final (vault,sync,report)=await fixture();
    const path='Resources/Reports/Weekly/Week-20260713.md';
    sync.racePath=path;sync.raceSource='# Existing report';
    await report.ensurePeriodicReports(now:DateTime(2026,7,22));
    expect((await vault.read(path))!.text,'# Existing report');
  });
  test('exporting an existing report template creates a separately named copy',()async{
    final (vault,_,report)=await fixture();
    const path='Templates/Reports/Test.md';
    await vault.saveLocal(path,'# Existing template');
    final created=await report.exportTemplate('Test');
    expect(created,'Templates/Reports/Test-2.md');
    expect((await vault.read(path))!.text,'# Existing template');
  });
  test('layout write detects a concurrent revision and does not display an unsaved layout',()async{
    final (vault,sync,report)=await fixture();
    final original=ReportLayoutConfig.defaults();
    const next=ReportLayoutConfig(blocks:[ReportBlockDefinition(id:'daily',title:'Mine',kind:'daily')]);
    const other=ReportLayoutConfig(blocks:[ReportBlockDefinition(id:'notes',title:'Concurrent',kind:'notes')]);
    await vault.saveLocal(ReportLayoutConfig.path,original.encode());
    await report.refresh();
    final concurrentSource=other.encode();
    sync.racePath=ReportLayoutConfig.path;sync.raceSource=concurrentSource;
    await expectLater(report.saveLayout(next),throwsA(anything));
    expect((await vault.read(ReportLayoutConfig.path))!.text,concurrentSource);
    expect(report.layout.blocks.map((block)=>block.title),isNot(contains('Mine')));
  });
}
