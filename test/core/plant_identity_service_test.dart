import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/app/sync_controller.dart';
import 'package:pavel_vault/src/app/vault_controller.dart';
import 'package:pavel_vault/src/core/crypto/encrypted_object_store.dart';
import 'package:pavel_vault/src/core/vault/life_hub.dart';
import 'package:pavel_vault/src/core/vault/plant_identity_service.dart';

Future<(VaultController,SyncController)> fixture()async{
  final dir=await Directory.systemTemp.createTemp('vellum-plant-id-');
  addTearDown(()=>dir.delete(recursive:true));
  final vault=VaultController();
  await vault.initializeStoreForTesting(EncryptedObjectStore(rootDirectory:dir));
  await vault.saveLocal('Areas/Растения/A.md','---\ntype: plant\nlatin: A\n---\n# A\nPreserve body');
  await vault.saveLocal('Areas/Растения/B.md','---\ntype: plant\nid: PL-EXISTING\n---\n# B');
  await vault.saveLocal('Areas/Растения/C.md','---\ntype: plant\nid: Custom ID\n---\n# C');
  final sync=SyncController(vault);sync.configure(null);addTearDown(sync.dispose);
  return(vault,sync);
}
void main(){
  test('explicit missing plant ID skips a collision and never changes other cards or content',()async{
    final (vault,sync)=await fixture();
    final ids=['PL-EXISTING','PL-NEW'];
    final service=PlantIdentityService(vault,sync,generateId:()=>ids.removeAt(0));
    final note=vault.index.byPath('Areas/Растения/A.md')!;
    final id=await service.assign(note,expectedStore:vault.store);
    expect(id,'PL-NEW');
    final latest=vault.index.byPath(note.document.path)!;
    expect(collectionLabelIdentity(latest)?.id,'PL-NEW');
    expect(latest.document.text,contains('Preserve body'));
    expect(vault.index.byPath('Areas/Растения/B.md')!.frontmatter['id'],'PL-EXISTING');
    expect(vault.index.byPath('Areas/Растения/C.md')!.frontmatter['id'],'Custom ID');
    expect(lifeLabelUri('Vault',latest,stableId:true),contains('vellum_id=PL-NEW'));
  });
  test('existing nonempty ID and stale replaced plant are refused rather than overwritten',()async{
    final (vault,sync)=await fixture();
    final service=PlantIdentityService(vault,sync,generateId:()=> 'PL-NEW');
    await expectLater(service.assign(vault.index.byPath('Areas/Растения/C.md')!,expectedStore:vault.store),throwsStateError);
    final old=vault.index.byPath('Areas/Растения/A.md')!;
    await vault.saveLocal(old.document.path,'---\ntype: plant\nlatin: Replacement\n---\n# Replacement');
    await expectLater(service.assign(old,expectedStore:vault.store),throwsStateError);
    expect(vault.index.byPath(old.document.path)!.frontmatter['id'],isNull);
  });
}
