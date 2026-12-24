import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/app/sync_controller.dart';
import 'package:pavel_vault/src/app/vault_controller.dart';
import 'package:pavel_vault/src/core/crypto/encrypted_object_store.dart';
import 'package:pavel_vault/src/core/vault/native_entity.dart';
import 'package:pavel_vault/src/core/vault/native_entity_service.dart';

class _ConcurrentSync extends SyncController {
  _ConcurrentSync(this.vault):super(vault);
  final VaultController vault;
  bool pending=true;
  Future<void> race(String path)async{
    if(pending){pending=false;await vault.saveLocal(path,'# Existing record');}
  }
  @override
  Future<void> saveNote(String path,String source)async{
    await race(path);
    await super.saveNote(path,source);
  }
  @override
  Future<String> saveNewNoteIfAbsent(String path,String source,{required EncryptedObjectStore expectedStore})async{
    await race(path);
    return super.saveNewNoteIfAbsent(path,source,expectedStore:expectedStore);
  }
  @override
  Future<String> saveNewNoteQueued(String path,String source,{required EncryptedObjectStore expectedStore})async{
    await race(path);
    return super.saveNewNoteQueued(path,source,expectedStore:expectedStore);
  }
}
void main(){
  test('native entity creation preserves an existing note created at write boundary',()async{
    final dir=await Directory.systemTemp.createTemp('vellum-native-entity-');
    addTearDown(()=>dir.delete(recursive:true));
    final vault=VaultController();
    await vault.initializeStoreForTesting(EncryptedObjectStore(rootDirectory:dir));
    final sync=_ConcurrentSync(vault);sync.configure(null);addTearDown(sync.dispose);
    final service=NativeEntityService(vault,sync.saveNote);
    final actual=await service.create(NativeEntityKind.book,{'title':'Parallel','author':'Author'});
    expect(actual,'Areas/Книги/Parallel-2.md');
    expect((await vault.read('Areas/Книги/Parallel.md'))!.text,'# Existing record');
    expect((await vault.read(actual))!.text,contains('Parallel'));
  });
}
