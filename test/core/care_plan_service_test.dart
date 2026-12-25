import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/app/sync_controller.dart';
import 'package:pavel_vault/src/app/vault_controller.dart';
import 'package:pavel_vault/src/core/crypto/encrypted_object_store.dart';
import 'package:pavel_vault/src/core/vault/care_check_plan.dart';
import 'package:pavel_vault/src/core/vault/care_plan_service.dart';
import 'package:pavel_vault/src/core/vault/life_hub.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';

class _RacingSync extends SyncController {
  _RacingSync(this.vault):super(vault);
  final VaultController vault;
  String? raceSource;
  @override Future<String> saveNewNoteQueued(String path,String source,{required EncryptedObjectStore expectedStore})async{
    final race=raceSource;raceSource=null;
    if(race!=null)await vault.saveLocal(path,race);
    return super.saveNewNoteQueued(path,source,expectedStore:expectedStore);
  }
  @override Future<String> saveEditedNoteQueued(String path,String source,{required String expectedHash,required EncryptedObjectStore expectedStore})async{
    final race=raceSource;raceSource=null;
    if(race!=null)await vault.saveLocal(path,race);
    return super.saveEditedNoteQueued(path,source,expectedHash:expectedHash,expectedStore:expectedStore);
  }
}
const targetPath='Areas/Паукообразные/Животные/A.md';
CareCheckPlan plan(int days)=>CareCheckPlan(section:'arachnids',targetPath:targetPath,
  action:'Вода проверена',intervalDays:days,firstCheck:'2026-12-24');
Future<({VaultController vault,_RacingSync sync,CarePlanService service,ParsedNote target})> fixture()async{
  final root=await Directory.systemTemp.createTemp('vellum-care-plan-');
  final vault=VaultController();
  await vault.initializeStoreForTesting(EncryptedObjectStore(rootDirectory:root));
  final sync=_RacingSync(vault);
  addTearDown(()async{await sync.close();sync.dispose();vault.dispose();await root.delete(recursive:true);});
  await vault.saveLocal(targetPath,'---\ntype: specimen\nid: A\n---\n# A');
  return(vault:vault,sync:sync,service:CarePlanService(vault,sync),target:vault.index.byPath(targetPath)!);
}
void main(){
  test('exclusive plan creation never overwrites a file created at the write boundary',()async{
    final f=await fixture(),path=await carePlanPath(plan(7));
    f.sync.raceSource=serializeCareCheckPlan(plan(12));
    await expectLater(f.service.save(plan(7),target:f.target,expectedStore:f.vault.store,current:()=>true),
      throwsA(isA<NoteRevisionChanged>()));
    expect(parseCareCheckPlan(f.vault.index.byPath(path)!)?.intervalDays,12);
    expect(await f.vault.read(careJournalPath),isNull);
  });
  test('plan edit compares exact revision and preserves competing plan',()async{
    final f=await fixture();
    final path=await f.service.save(plan(7),target:f.target,expectedStore:f.vault.store,current:()=>true);
    final old=f.vault.index.byPath(path)!;
    f.sync.raceSource=serializeCareCheckPlan(plan(12));
    await expectLater(f.service.save(plan(9),target:f.target,expectedPlan:old,
      expectedStore:f.vault.store,current:()=>true),throwsA(isA<NoteRevisionChanged>()));
    expect(parseCareCheckPlan(f.vault.index.byPath(path)!)?.intervalDays,12);
    final latest=f.vault.index.byPath(path)!;
    await f.service.save(plan(9),target:f.target,expectedPlan:latest,expectedStore:f.vault.store,current:()=>true);
    expect(parseCareCheckPlan(f.vault.index.byPath(path)!)?.intervalDays,9);
    expect(await f.vault.read(careJournalPath),isNull);
  });
  test('rejects duplicate plan and stale target before any write',()async{
    final f=await fixture();
    final path=await f.service.save(plan(7),target:f.target,expectedStore:f.vault.store,current:()=>true);
    final old=f.vault.index.byPath(path)!;
    await f.vault.saveLocal('$carePlanFolder/check-${List.filled(64,'a').join()}.md',serializeCareCheckPlan(plan(11)));
    await expectLater(f.service.save(plan(9),target:f.target,expectedPlan:old,
      expectedStore:f.vault.store,current:()=>true),throwsStateError);
    expect(parseCareCheckPlan(f.vault.index.byPath(path)!)?.intervalDays,7);
    await f.vault.saveLocal(targetPath,'---\ntype: specimen\nid: Replacement\n---\n# B');
    await expectLater(f.service.save(plan(9),target:f.target,expectedPlan:old,
      expectedStore:f.vault.store,current:()=>true),throwsStateError);
    expect(parseCareCheckPlan(f.vault.index.byPath(path)!)?.intervalDays,7);
  });
}
