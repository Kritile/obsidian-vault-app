import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/app/sync_controller.dart';
import 'package:pavel_vault/src/app/vault_controller.dart';
import 'package:pavel_vault/src/core/crypto/encrypted_object_store.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';

Future<VaultController> fixture() async {
  final root=await Directory.systemTemp.createTemp('vellum-attachment-create-');
  addTearDown(()=>root.delete(recursive:true));
  final vault=VaultController();
  await vault.initializeStoreForTesting(EncryptedObjectStore(rootDirectory:root));
  return vault;
}
void main(){
  test('exclusive attachment creation cannot overwrite local bytes or remote-only catalogue',()async{
    final vault=await fixture();final sync=SyncController(vault);sync.configure(null);addTearDown(sync.dispose);
    final old=Uint8List.fromList([1,2,3]),fresh=Uint8List.fromList([4,5]);
    await vault.saveBytes('Attachments/existing.png',old);
    await expectLater(sync.saveAttachmentIfAbsent('Attachments/existing.png',fresh,expectedStore:vault.store),throwsStateError);
    expect((await vault.read('Attachments/existing.png'))?.bytes,old);
    await vault.cache.rememberRemoteOnly(const VaultFileMetadata(path:'Attachments/remote.png',contentHash:null,size:10,remoteOnly:true));
    await expectLater(sync.saveAttachmentIfAbsent('Attachments/remote.png',fresh,expectedStore:vault.store),throwsStateError);
    expect((await vault.cache.listMetadata()).singleWhere((m)=>m.path=='Attachments/remote.png').remoteOnly,isTrue);
    await sync.saveAttachmentIfAbsent('Attachments/new.png',fresh,expectedStore:vault.store);
    expect((await vault.read('Attachments/new.png'))?.bytes,fresh);
  });
  test('attachment returned after workspace switch cannot create file in new workspace',()async{
    final vault=await fixture();final sync=SyncController(vault);sync.configure(null);addTearDown(sync.dispose);
    final oldStore=vault.store;
    final target=await Directory.systemTemp.createTemp('vellum-attachment-new-profile-');
    addTearDown(()=>target.delete(recursive:true));
    await vault.initializeStoreForTesting(EncryptedObjectStore(rootDirectory:target));
    await expectLater(sync.saveAttachmentIfAbsent('Attachments/new.png',Uint8List.fromList([1]),expectedStore:oldStore),throwsStateError);
    expect(await vault.read('Attachments/new.png'),isNull);
  });
}
