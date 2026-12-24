import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/app/sync_controller.dart';
import 'package:pavel_vault/src/app/vault_controller.dart';
import 'package:pavel_vault/src/core/crypto/encrypted_object_store.dart';
import 'package:pavel_vault/src/core/vault/life_hub.dart';
import 'package:pavel_vault/src/core/vault/plant_care_batch_service.dart';

const a='Areas/Растения/Monstera.md',b='Areas/Растения/Philodendron.md',c='Areas/Растения/Ficus.md';
Future<VaultController> fixture()async{
  final root=await Directory.systemTemp.createTemp('vellum-plant-batch-');
  addTearDown(()=>root.delete(recursive:true));
  final vault=VaultController();
  await vault.initializeStoreForTesting(EncryptedObjectStore(rootDirectory:root));
  for(final path in [a,b,c]){
    await vault.saveLocal(path,'---\ntype: plant\nlatin: Test species\nstatus: active\n---\n# ${path.split('/').last}');
  }
  return vault;
}
class _PartialSync extends SyncController{
  _PartialSync(super.vault);
  int attempts=0;
  bool failSecond=true;
  @override
  Future<String> saveNewNoteQueued(String path,String source,{required EncryptedObjectStore expectedStore})async{
    attempts++;
    if(failSecond&&attempts==2)throw StateError('Test storage failure');
    return super.saveNewNoteQueued(path,source,expectedStore:expectedStore);
  }
}

void main(){
  test('explicit selected plants create individual canonical vault actions, no automatic unselected record',()async{
    final vault=await fixture();final sync=SyncController(vault);sync.configure(null);addTearDown(sync.dispose);
    final service=PlantCareBatchService(vault,sync);
    final progress=<int>[];
    final result=await service.record(plants:[vault.index.byPath(a)!,vault.index.byPath(b)!],action:'Полил',
      at:DateTime(2026,12,23,18),expectedStore:vault.store,comment:'Фактический полив',
      onProgress:(done,total)=>progress.add(done));
    expect(result.completed,[a,b]);expect(result.remaining,isEmpty);
    final events=vault.index.notes.where((n)=>n.frontmatter['type']=='vault-action').toList();
    expect(events.length,2);
    expect(events.map((n)=>n.frontmatter['target_path']).toSet(),{a,b});
    expect(events.every((n)=>n.document.path.startsWith('$actionJournalFolder/')),isTrue);
    expect(progress.last,2);
  });

  test('partial local failure reports saved plants and leaves remaining selection for retry without duplicate',()async{
    final vault=await fixture();final sync=_PartialSync(vault);sync.configure(null);addTearDown(sync.dispose);
    final service=PlantCareBatchService(vault,sync);
    final result=await service.record(plants:[vault.index.byPath(a)!,vault.index.byPath(b)!,vault.index.byPath(c)!],
      action:'Полил',at:DateTime(2026,12,23),expectedStore:vault.store);
    expect(result.completed,[a]);
    expect(result.remaining,[b,c]);
    expect(result.error,isNotNull);
    expect(vault.index.notes.where((n)=>n.frontmatter['type']=='vault-action').length,1);
    sync.failSecond=false;
    final retry=await service.record(plants:[for(final path in result.remaining) vault.index.byPath(path)!],
      action:'Полил',at:DateTime(2026,12,23),expectedStore:vault.store);
    expect(retry.completed,[b,c]);
    final events=vault.index.notes.where((n)=>n.frontmatter['type']=='vault-action').toList();
    expect(events.length,3);
    expect(events.map((n)=>n.frontmatter['target_path']).toSet(),{a,b,c});
  });

  test('stale or duplicate plant selection refuses the entire batch before recording',()async{
    final vault=await fixture();final sync=SyncController(vault);sync.configure(null);addTearDown(sync.dispose);
    final service=PlantCareBatchService(vault,sync);
    final old=vault.index.byPath(b)!;
    await vault.saveLocal(b,'---\ntype: plant\nlatin: Different species\n---\n# Different');
    await expectLater(service.record(plants:[vault.index.byPath(a)!,old],action:'Полил',
      at:DateTime(2026,12,23),expectedStore:vault.store),throwsStateError);
    await expectLater(service.record(plants:[vault.index.byPath(a)!,vault.index.byPath(a)!],action:'Полил',
      at:DateTime(2026,12,23),expectedStore:vault.store),throwsStateError);
    expect(vault.index.notes.where((n)=>n.frontmatter['type']=='vault-action'),isEmpty);
  });
}
