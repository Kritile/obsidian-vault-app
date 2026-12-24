import 'dart:async';
import 'dart:io';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/app/vault_controller.dart';
import 'package:pavel_vault/src/core/crypto/encrypted_object_store.dart';
import 'package:pavel_vault/src/core/vault/encrypted_cached_repository.dart';
import 'package:pavel_vault/src/core/vault/life_hub.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';

class _GatedStore extends EncryptedObjectStore {
  _GatedStore(Directory dir):super(rootDirectory:dir);
  bool armed=false;
  final started=Completer<void>(),release=Completer<void>();
  @override
  Future<Uint8List?> read(String key)async{
    if(armed&&key=='__vellum_life_log_settings_v1__'){
      armed=false;started.complete();await release.future;
    }
    return super.read(key);
  }
}
class _RaceRepo extends EncryptedCachedRepository{
  _RaceRepo(super.store);
  String? racePath;
  String? concurrentSource;
  Future<void> trigger(String path)async{
    if(path==racePath){
      racePath=null;
      final doc=(await read(path))!;
      await super.write(doc.copyWith(bytes:Uint8List.fromList(utf8.encode(concurrentSource!)),contentHash:null));
    }
  }
  @override
  Future<void> write(VaultDocument document,{String? expectedEtag})async{await trigger(document.path);await super.write(document,expectedEtag:expectedEtag);}
  @override
  Future<bool> replaceIfUnchanged(VaultDocument document,String? expectedHash)async{
    await trigger(document.path);return super.replaceIfUnchanged(document,expectedHash);
  }
}
void main(){
  test('technical life log cannot write an old workspace path into a replacement profile',()async{
    final oldDir=await Directory.systemTemp.createTemp('vellum-log-old-');
    final newDir=await Directory.systemTemp.createTemp('vellum-log-new-');
    addTearDown(()=>oldDir.delete(recursive:true));addTearDown(()=>newDir.delete(recursive:true));
    final vault=VaultController();
    final old=_GatedStore(oldDir),fresh=EncryptedObjectStore(rootDirectory:newDir);
    await vault.initializeStoreForTesting(old);
    old.armed=true;
    final operation=vault.recordLifeFileEvent(type:'edit',path:'Areas/Old workspace.md');
    await old.started.future;
    await vault.initializeStoreForTesting(fresh);
    old.release.complete();
    expect(await operation,isNull);
    expect(vault.index.notes.where((n)=>n.document.path.startsWith(lifeTechnicalFolder)),isEmpty);
    expect(await fresh.read('__vellum_life_device_v1__'),isNull);
  });
  test('technical log appends without losing a concurrent journal row and coalesces same path',()async{
    final dir=await Directory.systemTemp.createTemp('vellum-log-race-');
    addTearDown(()=>dir.delete(recursive:true));
    final vault=VaultController(),store=EncryptedObjectStore(rootDirectory:dir);
    await vault.initializeStoreForTesting(store);
    final path=(await vault.recordLifeFileEvent(type:'edit',path:'Areas/First.md'))!;
    final repo=_RaceRepo(store);await repo.initialize();vault.cache=repo;
    final original=(await repo.read(path))!.text;
    repo.racePath=path;
    repo.concurrentSource=original.replaceFirst('\n```\n','\n{"type":"edit","path":"Areas/Concurrent.md","title":"Concurrent","at":"2026-12-24T05:30:00Z"}\n```\n');
    await vault.recordLifeFileEvent(type:'edit',path:'Areas/Second.md');
    await vault.recordLifeFileEvent(type:'edit',path:'Areas/Second.md');
    final after=(await repo.read(path))!.text;
    expect(after,contains('Areas/First.md'));
    expect(after,contains('Areas/Concurrent.md'));
    expect(RegExp('Areas/Second.md').allMatches(after).length,1);
  });
}
