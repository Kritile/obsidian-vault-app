import 'dart:convert';
import 'dart:typed_data';

import '../crypto/encrypted_object_store.dart';
import 'vault_models.dart';
import 'workspace_navigation.dart';

const workspaceRecentKey='__vellum_workspace_recent_v1__';

/// Bounded, exact-path, device-local navigation history.
class WorkspaceRecents {
  WorkspaceRecents(Iterable<String> paths)
      : paths=List.unmodifiable(paths.where(validPath).toSet().take(20));
  final List<String> paths;

  static bool validPath(String path)=>path.length<=2048 &&
      !path.contains('\\') && workspaceVisiblePath(path) &&
      (path.toLowerCase().endsWith('.md')||path.toLowerCase().endsWith('.base'));

  WorkspaceRecents opened(String path)=>validPath(path)
      ? WorkspaceRecents([path,...paths]) : this;
  Uint8List encode()=>Uint8List.fromList(utf8.encode(jsonEncode(paths)));

  static WorkspaceRecents decode(Uint8List? bytes){
    if(bytes==null||bytes.length>100000)return WorkspaceRecents([]);
    try{
      final decoded=jsonDecode(utf8.decode(bytes));
      return WorkspaceRecents(decoded is List?decoded.whereType<String>():const []);
    }catch(_){return WorkspaceRecents([]);}
  }
}

/// One serialized local lane per encrypted workspace. Neither notes nor the
/// WebDAV queue are changed. Old routes cannot write to a replacement store.
class WorkspaceRecentHistory {
  WorkspaceRecentHistory(this.store);
  final EncryptedObjectStore store;
  static final _tails=Expando<Future<void>>('recent-notes-per-store');

  Future<WorkspaceRecents> read()async{
    await _tails[store];
    return WorkspaceRecents.decode(await store.read(workspaceRecentKey));
  }

  Future<void> record(ParsedNote note,{required bool Function() current}){
    final path=note.document.path;
    if(!workspaceNoteVisible(note)||!WorkspaceRecents.validPath(path))return Future.value();
    return _enqueue(()async{
      if(!current())return;
      final previous=WorkspaceRecents.decode(await store.read(workspaceRecentKey));
      if(!current()||previous.paths.firstOrNull==path)return;
      await store.write(workspaceRecentKey,previous.opened(path).encode());
    });
  }

  Future<void> clear({required bool Function() current})=>_enqueue(()async{
    if(current())await store.remove(workspaceRecentKey);
  });

  Future<void> _enqueue(Future<void> Function() action){
    final pending=(_tails[store]??Future<void>.value()).then((_)=>action());
    _tails[store]=pending.then<void>((_){},onError:(Object _,StackTrace _){});
    return pending;
  }
}
