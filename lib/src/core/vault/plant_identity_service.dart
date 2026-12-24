import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';

import '../../app/sync_controller.dart';
import '../../app/vault_controller.dart';
import '../crypto/encrypted_object_store.dart';
import 'life_hub.dart';
import 'vault_models.dart';

/// Explicitly assigns an opaque, durable ID only to a plant that has none.
class PlantIdentityService {
  PlantIdentityService(this.vault,this.sync,{String Function()? generateId})
    : _generate=generateId??_randomId;
  final VaultController vault;
  final SyncController sync;
  final String Function() _generate;

  static String _randomId(){
    final random=Random.secure();
    return 'PL-${List.generate(4,(_)=>random.nextInt(256).toRadixString(16).padLeft(2,'0')).join().toUpperCase()}';
  }

  Future<String> assign(ParsedNote note,{required EncryptedObjectStore expectedStore})async{
    void current(){
      if(!vault.ready||!identical(vault.store,expectedStore))throw StateError('Хранилище было переключено');
    }
    current();
    final section=lifeSections.firstWhere((s)=>s.key=='plants');
    if(!section.includes(note)||lifeText(note.frontmatter['id']).trim().isNotEmpty){
      throw StateError('Назначение доступно только растениям без ID');
    }
    final document=await vault.read(note.document.path);
    current();
    if(document==null||document.metadataOnly||document.remoteOnly||document.text!=note.document.text){
      throw StateError('Карточка растения изменилась');
    }
    final ids=vault.index.notes.where(section.includes).map((n)=>lifeText(n.frontmatter['id'])).toSet();
    String? selected;
    for(var attempt=0;attempt<100;attempt++){
      final id=_generate();
      if(validCollectionLabelId(id)&&!ids.contains(id)){
        selected=id;break;
      }
    }
    if(selected==null)throw StateError('Не удалось подобрать уникальный ID');
    final source=vault.parser.updateFrontmatter(document.text,['id'],selected);
    final hash=document.contentHash??base64UrlEncode((await Sha256().hash(document.bytes)).bytes);
    current();
    await sync.saveEditedNoteQueued(document.path,source,expectedHash:hash,expectedStore:expectedStore);
    return selected;
  }
}
