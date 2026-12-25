import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/app/sync_controller.dart';
import 'package:pavel_vault/src/app/vault_controller.dart';
import 'package:pavel_vault/src/core/crypto/encrypted_object_store.dart';
import 'package:pavel_vault/src/core/vault/life_hub.dart';
import 'package:pavel_vault/src/core/vault/music_duplicates.dart';
import 'package:pavel_vault/src/core/vault/music_metadata_service.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';

const path='$musicFolder/Треки/manual-a.md';
String source({String title='Track',String artist='Artist',String album='Album',
  String genre='Rock',String body='Original body.'})=> '---\ntype: music-track\ntrack_id: manual-a\ntitle: $title\nartist: $artist\nalbum: $album\ngenre: $genre\ndownloaded: true\ncustom: preserve\n---\n$body\n';
Future<(VaultController,MusicMetadataService)> fixture()async{
  final dir=await Directory.systemTemp.createTemp('vellum-music-edit-');
  addTearDown(()=>dir.delete(recursive:true));
  final vault=VaultController();
  await vault.initializeStoreForTesting(EncryptedObjectStore(rootDirectory:dir));
  await vault.saveLocal(path,source());
  final sync=SyncController(vault);sync.configure(null);addTearDown(sync.dispose);
  return(vault,MusicMetadataService(vault,sync));
}
MusicTrack track(VaultController vault)=>loadMusicLibrary(vault.index.documents,vault.index.notes)
  .singleWhere((track)=>track.id=='manual-a');
void main(){
  test('preserves unrelated concurrent genre and body, custom YAML and downloaded state',()async{
    final (vault,service)=await fixture();
    final selected=track(vault);
    await vault.saveLocal(path,source(genre:'Metal',body:'Changed body.'));
    await service.save(selected,(title:'Correct',artist:'Artist',album:'Album',genre:'Rock'),
      expectedStore:vault.store,sessionCurrent:()=>true,confirmed:'');
    final note=vault.index.byPath(path)!;
    expect(note.frontmatter['title'],'Correct');
    expect(note.frontmatter['genre'],'Metal');
    expect(note.frontmatter['track_id'],'manual-a');
    expect(note.frontmatter['downloaded'],isTrue);
    expect(note.frontmatter['custom'],'preserve');
    expect(note.body,'Changed body.\n');
  });
  test('refuses stale changed field, a different workspace or nonmanual identity',()async{
    final(vault,service)=await fixture();
    final base=track(vault);
    final draft=(title:'Correct',artist:'Artist',album:'Album',genre:'Rock');
    await vault.saveLocal(path,source(title:'Concurrent'));
    await expectLater(service.save(base,draft,expectedStore:vault.store,sessionCurrent:()=>true,confirmed:''),
      throwsA(isA<NoteRevisionChanged>()));
    expect(track(vault).title,'Concurrent');
    expect(service.canEdit(const MusicTrack(id:'snapshot',title:'Track',artist:'Artist')),isFalse);
    await expectLater(service.save(track(vault),draft,expectedStore:vault.store,sessionCurrent:()=>false,confirmed:''),
      throwsStateError);
    expect(track(vault).title,'Concurrent');
  });
  test('identity change requires current duplicate confirmation, genre-only correction does not',()async{
    final(vault,service)=await fixture();
    final base=track(vault);
    await vault.saveLocal('$musicFolder/Треки/manual-b.md',lifeMarkdown({
      'type':'music-track','track_id':'manual-b','title':'Correct','artist':'Artist','album':'Album',
      'downloaded':false,
    },'Second'));
    final draft=(title:'Correct',artist:'Artist',album:'Album',genre:'Rock');
    await expectLater(service.save(base,draft,expectedStore:vault.store,sessionCurrent:()=>true,confirmed:''),
      throwsStateError);
    final matches=service.matches(base,draft);
    expect(matches.single.track.id,'manual-b');
    final token=musicMatchConfirmation(matches,title:draft.title,artist:draft.artist,album:draft.album);
    await service.save(base,draft,expectedStore:vault.store,sessionCurrent:()=>true,confirmed:token);
    final updated=track(vault);
    await service.save(updated,(title:updated.title,artist:updated.artist,album:updated.album,genre:'Metal'),
      expectedStore:vault.store,sessionCurrent:()=>true,confirmed:'');
    expect(track(vault).genre,'Metal');
  });
  test('untouched whitespace in an existing manual field is not normalized by a different correction',()async{
    final(vault,service)=await fixture();
    await vault.saveLocal(path,source(genre:'"  Rock  "'));
    final original=track(vault);
    await service.save(original,(title:'Correct',artist:original.artist,album:original.album,genre:original.genre),
      expectedStore:vault.store,sessionCurrent:()=>true,confirmed:'');
    expect(vault.index.byPath(path)!.frontmatter['genre'],'  Rock  ');
  });
  test('duplicate manual IDs prevent choosing either hidden or visible source',()async{
    final(vault,service)=await fixture();
    final original=track(vault);
    await vault.saveLocal('$musicFolder/Треки/renamed.md',source());
    expect(service.canEdit(original),isFalse);
    expect(service.canEdit(track(vault)),isFalse);
  });
}
