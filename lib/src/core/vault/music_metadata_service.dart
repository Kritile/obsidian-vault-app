import 'dart:convert';

import 'package:cryptography/cryptography.dart';

import '../../app/sync_controller.dart';
import '../../app/vault_controller.dart';
import '../crypto/encrypted_object_store.dart';
import 'life_hub.dart';
import 'music_duplicates.dart';
import 'vault_models.dart';

typedef MusicMetadata = ({String title,String artist,String album,String genre});
MusicMetadata musicMetadata(MusicTrack track)=>(title:track.title,artist:track.artist,
  album:track.album,genre:track.genre);

Map<String,String> _fields(MusicMetadata value)=>{
  'title':value.title,'artist':value.artist,'album':value.album,'genre':value.genre,
};
MusicMetadata cleanMusicMetadata(MusicMetadata value)=>(
  title:value.title.trim(),artist:value.artist.trim(),album:value.album.trim(),genre:value.genre.trim(),
);

/// A manually created track is addressed exclusively by its canonical note
/// and unique ID. An imported player snapshot is not a writable track note.
class MusicMetadataService {
  MusicMetadataService(this.vault,this.sync);
  final VaultController vault;
  final SyncController sync;

  bool canEdit(MusicTrack track){
    final path=track.path;
    if(path==null||path!='$musicFolder/Треки/${track.id}.md')return false;
    try{musicStatusPath(track);}on FormatException{return false;}
    final index=vault.index;
    final manual=index.notes.where((note)=>note.document.path.startsWith('$musicFolder/Треки/')&&
      note.frontmatter['type']=='music-track'&&lifeText(note.frontmatter['track_id'])==track.id).toList();
    if(manual.length!=1||manual.single.document.path!=path||manual.single.document.remoteOnly||
      manual.single.document.metadataOnly||
      ['title','artist','album','genre'].any((key){final value=manual.single.frontmatter[key];return value!=null&&value is! String;})){return false;}
    return !loadMusicLibrary(index.documents,const []).any((value)=>value.id==track.id);
  }

  List<MusicMatch> matches(MusicTrack original,MusicMetadata draft){
    final value=cleanMusicMetadata(draft);
    // A non-identity correction (e.g. genre) should not demand the same
    // confirmation again for already-existing copies of this track.
    if(musicMatchText(value.title)==musicMatchText(original.title)&&
        musicMatchText(value.artist)==musicMatchText(original.artist)&&
        musicMatchText(value.album)==musicMatchText(original.album)){return const [];}
    final index=vault.index;
    return musicMatches(loadMusicLibrary(index.documents,index.notes).where((track)=>track.id!=original.id),
      title:value.title,artist:value.artist,album:value.album);
  }

  Future<void> save(MusicTrack original,MusicMetadata draft,{
    required EncryptedObjectStore expectedStore,
    required bool Function() sessionCurrent,
    required String confirmed,
  })async{
    final cleaned=cleanMusicMetadata(draft);
    if(cleaned.title.isEmpty||cleaned.artist.isEmpty||_fields(cleaned).values.any((text)=>
        text.length>1000||RegExp(r'[\r\n\x00]').hasMatch(text))){
      throw const FormatException('Введите название и исполнителя без перевода строки');
    }
    void verify(){
      if(!sessionCurrent()||!vault.ready||!identical(vault.store,expectedStore)||!canEdit(original)){
        throw StateError('Запись или хранилище изменились. Откройте трек заново.');
      }
      final token=musicMatchConfirmation(matches(original,cleaned),
        title:cleaned.title,artist:cleaned.artist,album:cleaned.album);
      if(token.isNotEmpty&&token!=confirmed)throw StateError('Подтвердите отдельную версию: совпадения изменились.');
    }
    verify();
    final baseline=_fields(musicMetadata(original)), values=_fields(cleaned);
    final rawDraft=_fields(draft);
    final changes=values.entries.where((entry)=>rawDraft[entry.key]!=baseline[entry.key]&&entry.value!=baseline[entry.key]).toList();
    if(changes.isEmpty)return;
    final path=original.path!;
    final old=await vault.read(path);
    verify();
    if(old==null||old.remoteOnly||old.metadataOnly)throw StateError('Трек недоступен локально');
    final parsed=vault.parser.validate(old);
    if(parsed.frontmatter['type']!='music-track'||lifeText(parsed.frontmatter['track_id'])!=original.id||
      ['title','artist','album','genre'].any((key){final value=parsed.frontmatter[key];return value!=null&&value is! String;})){
      throw StateError('ID трека изменился');
    }
    // Merge only fields the person explicitly changed; a concurrent edit to
    // a different field or the body remains exactly as it is in the source.
    for(final entry in changes){
      if(lifeText(parsed.frontmatter[entry.key])!=baseline[entry.key]){
        throw const NoteRevisionChanged();
      }
    }
    // Duplicate confirmation has to describe the actual resulting identity,
    // including any concurrently updated, untouched identity field.
    for(final key in ['title','artist','album']){
      if(!changes.any((entry)=>entry.key==key)&&lifeText(parsed.frontmatter[key])!=baseline[key]&&
          changes.any((entry)=>const ['title','artist','album'].contains(entry.key))){
        throw const NoteRevisionChanged();
      }
    }
    // Use the target file revision, not the in-memory list entry.
    final hash=old.contentHash??base64UrlEncode((await Sha256().hash(old.bytes)).bytes);
    verify();
    var source=old.text;
    for(final entry in changes){
      source=vault.parser.updateFrontmatter(source,[entry.key],entry.value);
    }
    await sync.saveEditedNoteQueued(path,source,expectedHash:hash,expectedStore:expectedStore);
  }
}
