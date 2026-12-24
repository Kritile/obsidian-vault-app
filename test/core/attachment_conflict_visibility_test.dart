import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/app/sync_controller.dart';
import 'package:pavel_vault/src/app/vault_controller.dart';
import 'package:pavel_vault/src/core/crypto/encrypted_object_store.dart';
import 'package:pavel_vault/src/core/sync/sync_engine.dart';
import 'package:pavel_vault/src/core/sync/webdav_client.dart';
import 'package:pavel_vault/src/core/sync/webdav_profile.dart';

class _ConflictRemote extends WebDavClient {
  _ConflictRemote():super(WebDavCredentials(baseUrl:Uri.parse('https://example.invalid'),username:'test',password:'test'));
  final bytes=Uint8List.fromList([7,8,9]);
  int uploads=0;
  @override
  Future<WebDavEntry?> entry(String path)async=>WebDavEntry(path:path,isDirectory:false,
    modifiedAt:DateTime.utc(2026,12,24),size:bytes.length,etag:'server');
  @override
  Future<Uint8List> download(String path)async=>bytes;
  @override
  Future<String?> upload(String path,Uint8List bytes,{String? expectedEtag,bool createOnly=false})async{
    uploads++;throw StateError('Must never overwrite the existing remote file');
  }
}

void main(){
  test('exclusive attachment conflict preserves both versions and appears in controller for explicit resolution',()async{
    final root=await Directory.systemTemp.createTemp('vellum-attachment-conflict-');
    final vault=VaultController();
    await vault.initializeStoreForTesting(EncryptedObjectStore(rootDirectory:root));
    final remote=_ConflictRemote();
    final engine=SyncEngine(local:vault.cache,store:vault.store,remote:remote);
    final sync=SyncController(vault,engineFactory:(_,_)=>engine);
    sync.configure(WebDavProfile(id:'profile-test',name:'Test',baseUrl:Uri.parse('https://example.invalid'),
      username:'test',password:'test'));
    addTearDown(()async{await sync.close();sync.dispose();vault.dispose();await root.delete(recursive:true);});
    const path='Attachments/existing.png';
    final local=Uint8List.fromList([1,2,3]);
    await sync.saveAttachmentIfAbsent(path,local,expectedStore:vault.store);
    expect((await vault.read(path))?.bytes,local);
    expect(remote.uploads,0);
    expect(sync.conflicts.single.path,path);
    expect(sync.conflicts.single.local,local);
    expect(sync.conflicts.single.remote,remote.bytes);
    expect(sync.operationNotice,contains('конфликт'));
  });
}
