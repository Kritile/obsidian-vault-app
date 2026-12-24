import 'dart:convert';

import 'package:cryptography/cryptography.dart';

import '../../app/sync_controller.dart';
import '../../app/vault_controller.dart';
import '../crypto/encrypted_object_store.dart';
import 'life_hub.dart';
import 'vault_models.dart';

class MusicBatchResult {
  const MusicBatchResult({required this.completed,required this.remaining,this.error});
  final List<String> completed,remaining;
  final String? error;
}

/// Only marks user-confirmed metadata. No file download or audio access.
class MusicStatusService {
  MusicStatusService(this.vault,this.sync);
  final VaultController vault;
  final SyncController sync;

  bool _current(EncryptedObjectStore store) => vault.ready && identical(vault.store,store);

  MusicTrack _resolve(MusicTrack selected, EncryptedObjectStore store) {
    if (!_current(store)) throw StateError('Хранилище было переключено');
    final tracks = loadMusicLibrary(vault.index.documents,vault.index.notes);
    final matches = tracks.where((track)=>track.id==selected.id).toList();
    final manual = vault.index.notes.where((note)=>note.document.path.startsWith('$musicFolder/Треки/') &&
      note.frontmatter['type']=='music-track' && lifeText(note.frontmatter['track_id'])==selected.id).length;
    final statuses = vault.index.notes.where((note)=>note.document.path.startsWith('$musicFolder/Статусы/') &&
      note.frontmatter['type']=='music-status' && lifeText(note.frontmatter['track_id'])==selected.id).toList();
    if (matches.length!=1 || manual>1 || statuses.length>1 ||
        (statuses.isNotEmpty && statuses.single.document.path!=musicStatusPath(selected))) {
      throw StateError('ID трека не найден или неоднозначен');
    }
    final current=matches.single;
    if(current.title!=selected.title || current.artist!=selected.artist || current.album!=selected.album) {
      throw StateError('Метаданные трека изменились. Обновите список.');
    }
    return current;
  }

  Future<void> _recordOne(MusicTrack track, bool downloaded, EncryptedObjectStore store) async {
    final current=_resolve(track,store);
    if(current.downloaded==downloaded)return;
    final path=musicStatusPath(current);
    final old=await vault.read(path);
    if(!_current(store))throw StateError('Хранилище было переключено');
    if(old!=null){
      final parsed=vault.parser.validate(old);
      if(parsed.frontmatter['type']!='music-status'||lifeText(parsed.frontmatter['track_id'])!=track.id){
        throw StateError('Файл статуса принадлежит другой записи');
      }
    }
    _resolve(track,store);
    final source=lifeMarkdown({
      'type':'music-status','track_id':current.id,'downloaded':downloaded,
      'title':current.title,'artist':current.artist,'album':current.album,
      'updated':DateTime.now().toUtc().toIso8601String(),
    },'Статус синхронизации');
    if (old==null) {
      await sync.saveNewNoteQueued(path,source,expectedStore:store);
    }else{
      final hash=old.contentHash??base64UrlEncode((await Sha256().hash(old.bytes)).bytes);
      if(!_current(store))throw StateError('Хранилище было переключено');
      await sync.saveEditedNote(path,source,expectedHash:hash,expectedStore:store);
    }
  }

  Future<MusicBatchResult> record({
    required List<MusicTrack> selected,required bool downloaded,
    required EncryptedObjectStore expectedStore,
    void Function(int completed,int total)? onProgress,
  })async{
    final items=List<MusicTrack>.of(selected);
    final ids=items.map((t)=>t.id).toList();
    if(!_current(expectedStore)||items.isEmpty||ids.toSet().length!=ids.length){
      throw StateError('Выберите уникальные треки в текущем хранилище');
    }
    for(final item in items){_resolve(item,expectedStore);musicStatusPath(item);}
    final completed=<String>[];
    for(final item in items){
      try{
        await _recordOne(item,downloaded,expectedStore);
        completed.add(item.id);
      }catch(_){
        if(_current(expectedStore)){
          try{
            if(_resolve(item,expectedStore).downloaded==downloaded)completed.add(item.id);
          }catch(_){}
        }
        return MusicBatchResult(completed:List.unmodifiable(completed),
          remaining:List.unmodifiable(ids.where((id)=>!completed.contains(id))),
          error:'Запись прервана. Проверьте оставшиеся треки перед повтором.');
      }
      onProgress?.call(completed.length,items.length);
    }
    return MusicBatchResult(completed:List.unmodifiable(completed),remaining:const[]);
  }
}
