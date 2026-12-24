import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:pavel_vault/src/app/sync_controller.dart';
import 'package:pavel_vault/src/app/vault_controller.dart';
import 'package:pavel_vault/src/core/crypto/encrypted_object_store.dart';
import 'package:pavel_vault/src/core/vault/training_service.dart';

class _ConcurrentSync extends SyncController{
  _ConcurrentSync(this.vault):super(vault);
  final VaultController vault;
  bool race=false;
  Future<void> trigger(String path)async{if(race){race=false;await vault.saveLocal(path,'# Existing workout');}}
  @override
  Future<void> saveNote(String path,String source)async{await trigger(path);await super.saveNote(path,source);}
  @override
  Future<String> saveNewNoteQueued(String path,String source,{required EncryptedObjectStore expectedStore})async{
    await trigger(path);return super.saveNewNoteQueued(path,source,expectedStore:expectedStore);
  }
}
Future<(VaultController,_ConcurrentSync,TrainingService)> fixture()async{
  final dir=await Directory.systemTemp.createTemp('vellum-training-');
  addTearDown(()=>dir.delete(recursive:true));
  final vault=VaultController();
  await vault.initializeStoreForTesting(EncryptedObjectStore(rootDirectory:dir));
  final sync=_ConcurrentSync(vault);sync.configure(null);addTearDown(sync.dispose);
  return(vault,sync,TrainingService(vault,sync.saveNote));
}
final at=DateTime(2026,12,24,12,30);
const path='Areas/Health/Traning/2026-12-24/bike.md';
void main(){
  setUpAll(()=>initializeDateFormatting('ru'));
  test('missing heart rate leaves estimated workout load unknown instead of reporting improvement',()async{
    final (vault,_,service)=await fixture();
    await service.create(date:at,sportKey:'bike',metrics:{'duration':30});
    final note=vault.index.byPath(path)!;
    final assessment=note.frontmatter['assessment'] as Map;
    expect(assessment['trimp'],isNull);
    expect(assessment['load'],isNull);
    expect(assessment['recovery_hours'],isNull);
    expect(assessment['cardio'],isNot('improving'));
    expect((note.frontmatter['metrics'] as Map)['duration'],30);
  });
  test('a competing workout filename is preserved rather than overwritten',()async{
    final (vault,sync,service)=await fixture();
    sync.race=true;
    await service.create(date:at,sportKey:'bike',metrics:{'duration':30,'avg_hr':120});
    expect((await vault.read(path))!.text,'# Existing workout');
    expect(vault.index.byPath('Areas/Health/Traning/2026-12-24/bike-2.md')!.frontmatter['type'],'training-log');
  });
  test('invalid duration and unknown sport cannot create a record',()async{
    final (vault,_,service)=await fixture();
    await expectLater(service.create(date:at,sportKey:'bike',metrics:{'duration':-1}),throwsA(anything));
    await expectLater(service.create(date:at,sportKey:'../escape',metrics:{'duration':30}),throwsA(anything));
    expect(vault.index.notes,isEmpty);
  });
}
