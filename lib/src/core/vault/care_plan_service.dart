import 'dart:convert';

import 'package:cryptography/cryptography.dart';

import '../../app/sync_controller.dart';
import '../../app/vault_controller.dart';
import '../crypto/encrypted_object_store.dart';
import 'care_check_plan.dart';
import 'life_hub.dart';
import 'vault_models.dart';

/// The plan is a separate canonical Markdown note. Save an exclusive new
/// note or compare-and-set the exact latest revision, never blind overwrite.
class CarePlanService {
  CarePlanService(this.vault,this.sync);
  final VaultController vault;
  final SyncController sync;

  Future<String> save(CareCheckPlan plan,{
    required ParsedNote target,
    required EncryptedObjectStore expectedStore,
    required bool Function() current,
    ParsedNote? expectedPlan,
  })async{
    void guard(){
      if(!current()||!vault.ready||!identical(vault.store,expectedStore)){
        throw StateError('Хранилище было переключено');
      }
    }
    guard();
    if(!validCareCheckPlan(plan)||target.document.path!=plan.targetPath||
        target.document.remoteOnly||target.document.metadataOnly){
      throw ArgumentError('Некорректный план ухода');
    }
    final section=lifeSections.firstWhere((s)=>s.key==plan.section);
    bool sameIdentity(CareCheckPlan other)=>other.section==plan.section&&
        other.targetPath==plan.targetPath&&other.action==plan.action;
    if(!section.includes(target))throw ArgumentError('План не соответствует карточке');
    final path=await carePlanPath(plan);
    guard();
    if(expectedPlan!=null){
      final old=parseCareCheckPlan(expectedPlan);
      if(expectedPlan.document.path!=path||old==null||!sameIdentity(old)){
        throw StateError('План изменился или его путь не соответствует карточке');
      }
    }
    final liveTarget=await vault.read(target.document.path);
    guard();
    if(liveTarget==null||liveTarget.remoteOnly||liveTarget.metadataOnly||
        liveTarget.text!=target.document.text||!section.includes(vault.parser.validate(liveTarget))){
      throw StateError('Карточка изменилась или недоступна');
    }
    final matching=vault.index.notes.where((note){
      final existing=parseCareCheckPlan(note);
      return existing!=null&&sameIdentity(existing);
    }).toList(growable:false);
    if(matching.length>1||matching.any((note)=>note.document.path!=path)){
      throw StateError('Есть несколько планов или несовпадающий путь. Сначала проверьте записи.');
    }
    final livePlan=await vault.read(path);
    guard();
    final source=serializeCareCheckPlan(plan);
    if(expectedPlan==null){
      if(livePlan!=null)throw const NoteRevisionChanged();
      await sync.saveNewNoteQueued(path,source,expectedStore:expectedStore);
    }else{
      if(livePlan==null||livePlan.remoteOnly||livePlan.metadataOnly||
          livePlan.text!=expectedPlan.document.text){
        throw const NoteRevisionChanged();
      }
      final hash=livePlan.contentHash??base64UrlEncode((await Sha256().hash(livePlan.bytes)).bytes);
      guard();
      await sync.saveEditedNoteQueued(path,source,expectedHash:hash,expectedStore:expectedStore);
    }
    return path;
  }
}
