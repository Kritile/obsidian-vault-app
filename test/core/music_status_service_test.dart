import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/app/sync_controller.dart';
import 'package:pavel_vault/src/app/vault_controller.dart';
import 'package:pavel_vault/src/core/crypto/encrypted_object_store.dart';
import 'package:pavel_vault/src/core/vault/life_hub.dart';
import 'package:pavel_vault/src/core/vault/music_status_service.dart';

class _PartialSync extends SyncController {
  _PartialSync(super.vault);
  int attempts=0;
  int? failAt;
  @override
  Future<String> saveNewNoteQueued(String path,String source,{required EncryptedObjectStore expectedStore})async{
    attempts++;
    if(attempts==failAt)throw StateError('Test failure');
    return super.saveNewNoteQueued(path,source,expectedStore:expectedStore);
  }
}
Future<(VaultController,_PartialSync,MusicStatusService)> fixture()async{
  final dir=await Directory.systemTemp.createTemp('vellum-music-status-');
  addTearDown(()=>dir.delete(recursive:true));
  final vault=VaultController();
  await vault.initializeStoreForTesting(EncryptedObjectStore(rootDirectory:dir));
  for(final id in ['a','b','c']){
    await vault.saveLocal('$musicFolder/Треки/$id.md',lifeMarkdown({
      'type':'music-track','track_id':id,'title':'Track $id','artist':'Artist',
      'album':'Album','downloaded':false,
    },'Track $id'));
  }
  final sync=_PartialSync(vault);sync.configure(null);addTearDown(sync.dispose);
  return(vault,sync,MusicStatusService(vault,sync));
}
List<MusicTrack> tracks(VaultController vault)=>loadMusicLibrary(vault.index.documents,vault.index.notes);
void main(){

  test('partial music batch retry changes only the remaining metadata',()async{
    final (vault,sync,service)=await fixture();
    sync.failAt=2;
    final result=await service.record(selected:tracks(vault),downloaded:true,expectedStore:vault.store);
    expect(result.completed.length,1);
    expect(result.remaining.length,2);
    expect(result.error,isNotNull);
    final first=tracks(vault).singleWhere((t)=>t.id==result.completed.single);
    final firstSource=(await vault.read(musicStatusPath(first)))!.text;
    sync.failAt=null;
    final retry=await service.record(selected:tracks(vault).where((t)=>result.remaining.contains(t.id)).toList(),
      downloaded:true,expectedStore:vault.store);
    expect(retry.remaining,isEmpty);
    expect(tracks(vault).every((t)=>t.downloaded),isTrue);
    expect((await vault.read(musicStatusPath(first)))!.text,firstSource);
  });

  test('batch marks only selected music metadata as downloaded and avoids a duplicate status write',()async{
    final (vault,_,service)=await fixture();
    final selected=tracks(vault).where((t)=>t.id!='c').toList();
    final first=await service.record(selected:selected,downloaded:true,expectedStore:vault.store);
    expect(first.completed.toSet(),{'a','b'});
    expect(first.remaining,isEmpty);
    expect(tracks(vault).where((t)=>t.downloaded).map((t)=>t.id).toSet(),{'a','b'});
    expect(tracks(vault).singleWhere((t)=>t.id=='c').downloaded,isFalse);
    final path=musicStatusPath(selected.first);
    final before=(await vault.read(path))!.text;
    final second=await service.record(selected:selected,downloaded:true,expectedStore:vault.store);
    expect(second.completed.toSet(),{'a','b'});
    expect((await vault.read(path))!.text,before);
  });
  test('duplicate or reused music ID refuses all selected targets before changing metadata',()async{
    final (vault,_,service)=await fixture();
    final selected=tracks(vault).take(2).toList();
    await expectLater(service.record(selected:[selected.first,selected.first],downloaded:true,expectedStore:vault.store),throwsStateError);
    final track=selected.last;
    await vault.saveLocal('$musicFolder/Треки/${track.id}.md',lifeMarkdown({
      'type':'music-track','track_id':track.id,'title':'Different song','artist':'Different artist','downloaded':false,
    },'Different song'));
    await expectLater(service.record(selected:selected,downloaded:true,expectedStore:vault.store),throwsStateError);
    expect(tracks(vault).every((t)=>!t.downloaded),isTrue);
  });
}
