import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/app/sync_controller.dart';
import 'package:pavel_vault/src/app/vault_controller.dart';
import 'package:pavel_vault/src/core/crypto/encrypted_object_store.dart';
import 'package:pavel_vault/src/core/vault/project_service.dart';
import 'package:pavel_vault/src/core/vault/project_note_definition.dart';

class RaceSync extends SyncController {
  RaceSync(this.vault):super(vault);
  final VaultController vault;
  String? racePath,raceSource;
  Future<void> race(String path)async{
    if(path==racePath){
      final value=raceSource!;
      racePath=null;
      await vault.saveLocal(path,value);
    }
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
  Future<String> saveEditedNote(String path,String source,{required String expectedHash,required EncryptedObjectStore expectedStore})async{
    await race(path);
    return super.saveEditedNote(path,source,expectedHash:expectedHash,expectedStore:expectedStore);
  }
}
Future<(VaultController,RaceSync,ProjectService)> fixture()async{
  final dir=await Directory.systemTemp.createTemp('vellum-project-cas-');
  addTearDown(()=>dir.delete(recursive:true));
  final vault=VaultController();
  await vault.initializeStoreForTesting(EncryptedObjectStore(rootDirectory:dir));
  final sync=RaceSync(vault);sync.configure(null);addTearDown(sync.dispose);
  return (vault,sync,ProjectService(vault,sync));
}
void main(){
  test('built-in fallback creates all expected material sections without an external vault',()async{
    final (vault,_,service)=await fixture();
    for(final definition in projectNoteDefinitions){
      final path=await service.createNote(project:'Parallel',title:definition.label,noteType:definition.key);
      final note=vault.index.byPath(path)!;
      expect(note.frontmatter['note_type'],definition.key);
      for(final section in definition.sections){
        expect(note.document.text,contains('## ${section.heading}'));
      }
    }
  });
  test('project creation never overwrites a project created during save',()async{
    final (vault,sync,service)=await fixture();
    const path='Projects/Parallel/_Project.md';
    sync.racePath=path;sync.raceSource='# Existing project';
    await expectLater(service.createProject(title:'Parallel',status:'active'),throwsA(anything));
    expect((await vault.read(path))!.text,'# Existing project');
  });
  test('material creation retries an exclusive filename collision without losing earlier note',()async{
    final (vault,sync,service)=await fixture();
    const path='Projects/Parallel/Meeting.md';
    await vault.saveLocal('Projects/Parallel/_Project.md','---\ntype: project\nproject: Parallel\nstatus: active\n---\n# Parallel');
    sync.racePath=path;sync.raceSource='# Earlier note';
    final created=await service.createNote(project:'Parallel',title:'Meeting',noteType:'meeting');
    expect(created,'Projects/Parallel/Meeting-2.md');
    expect((await vault.read(path))!.text,'# Earlier note');
    expect((await vault.read(created))!.text,contains('# Meeting'));
  });
  test('archiving rejects a concurrent project edit at save boundary',()async{
    final (vault,sync,service)=await fixture();
    const path='Projects/Parallel/_Project.md';
    const original='---\ntype: project\nproject: Parallel\nstatus: active\narchived: false\n---\n# Parallel';
    await vault.saveLocal(path,original);
    final project=vault.index.byPath(path)!;
    sync.racePath=path;sync.raceSource='$original\nConcurrent work';
    await expectLater(service.setArchived(project,true),throwsA(anything));
    expect((await vault.read(path))!.text,contains('Concurrent work'));
    expect(vault.index.byPath(path)!.frontmatter['archived'],isFalse);
  });
}
