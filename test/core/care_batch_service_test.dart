import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/app/sync_controller.dart';
import 'package:pavel_vault/src/app/vault_controller.dart';
import 'package:pavel_vault/src/core/crypto/encrypted_object_store.dart';
import 'package:pavel_vault/src/core/vault/care_batch_service.dart';
import 'package:pavel_vault/src/core/vault/life_hub.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';

const a='Areas/Паукообразные/Животные/A.md';
const b='Areas/Паукообразные/Животные/B.md';
const c='Areas/Паукообразные/Животные/C.md';
const journal='# Care\n\n| Дата | Особь | Событие | Результат | Комментарий |\n| --- | --- | --- | --- | --- |\n\nAfter table';

Future<VaultController> fixture() async {
  final dir=await Directory.systemTemp.createTemp('vellum-batch-care-');
  addTearDown(()=>dir.delete(recursive:true));
  final vault=VaultController();
  await vault.initializeStoreForTesting(EncryptedObjectStore(rootDirectory:dir));
  for(final (path,id) in [(a,'A'),(b,'B'),(c,'C')]){
    await vault.saveLocal(path,'---\ntype: specimen\nid: $id\nspecies: Test\n---\n# $id');
  }
  await vault.saveLocal(careJournalPath,journal);
  return vault;
}

class _RaceSync extends SyncController {
  _RaceSync(this.vault):super(vault);
  final VaultController vault;
  @override
  Future<String> saveEditedNoteQueued(String path,String source,{
    required String expectedHash,required EncryptedObjectStore expectedStore,
  }) async {
    final current=(await vault.read(path))!.text;
    await vault.saveLocal(path,appendCareJournal(current,path:c,id:'C',action:'Наблюдение',
      at:DateTime(2026,12,23,10)));
    return super.saveEditedNoteQueued(path,source,expectedHash:expectedHash,expectedStore:expectedStore);
  }
}

void main(){
  test('batch care records only explicitly selected individuals in one journal revision',() async {
    final vault=await fixture();final sync=SyncController(vault);sync.configure(null);addTearDown(sync.dispose);
    final service=CareBatchService(vault,sync);
    final count=await service.record(targets:[(path:a,id:'A'),(path:b,id:'B')],
      action:'Корм принят',at:DateTime(2026,12,23,18),expectedStore:vault.store,result:'таракан');
    expect(count,2);
    final text=(await vault.read(careJournalPath))!.text;
    final events=readCareJournal(text);
    expect(events.map((e)=>e.path).toSet(),{a,b});
    expect(events.length,2);
    expect(events.every((e)=>e.detail.contains('таракан')),isTrue);
    expect(text.endsWith('After table'),isTrue);
  });

  test('duplicate or replaced specimen ID refuses whole batch before writing',() async {
    final vault=await fixture();final sync=SyncController(vault);sync.configure(null);addTearDown(sync.dispose);
    final service=CareBatchService(vault,sync);
    await expectLater(service.record(targets:[(path:a,id:'A'),(path:a,id:'A')],
      action:'Наблюдение',at:DateTime(2026,12,23),expectedStore:vault.store),throwsA(isA<StateError>()));
    await vault.saveLocal(b,'---\ntype: specimen\nid: Replaced\n---\n# Replaced');
    await expectLater(service.record(targets:[(path:a,id:'A'),(path:b,id:'B')],
      action:'Наблюдение',at:DateTime(2026,12,23),expectedStore:vault.store),throwsA(isA<StateError>()));
    expect((await vault.read(careJournalPath))?.text,journal);
  });

  test('concurrent journal edit cannot be overwritten by batch care',() async {
    final vault=await fixture();final sync=_RaceSync(vault);sync.configure(null);addTearDown(sync.dispose);
    final service=CareBatchService(vault,sync);
    await expectLater(service.record(targets:[(path:a,id:'A'),(path:b,id:'B')],
      action:'Наблюдение',at:DateTime(2026,12,23),expectedStore:vault.store),throwsA(isA<NoteRevisionChanged>()));
    final events=readCareJournal((await vault.read(careJournalPath))!.text);
    expect(events.single.path,c);
  });
}
