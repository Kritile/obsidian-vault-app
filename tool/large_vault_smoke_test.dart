import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:pavel_vault/src/app/providers.dart';
import 'package:pavel_vault/src/app/sync_controller.dart';
import 'package:pavel_vault/src/app/task_controller.dart';
import 'package:pavel_vault/src/app/vault_controller.dart';
import 'package:pavel_vault/src/core/editor/note_editing_controller.dart';
import 'package:pavel_vault/src/core/tasks/task_models.dart';
import 'package:pavel_vault/src/core/tasks/task_notification_service.dart';
import 'package:pavel_vault/src/core/vault/life_hub.dart';
import 'package:pavel_vault/src/core/vault/music_duplicates.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';
import 'package:pavel_vault/src/core/vault/vault_tags.dart';
import 'package:pavel_vault/src/core/vault/workspace_navigation.dart';
import 'package:pavel_vault/src/features/tasks/tasks_screen.dart';

class _Notifications implements TaskNotificationScheduler {
  @override Future<void> initialize(void Function(String) onOpen) async {}
  @override Future<void> reconcile(Iterable<TaskDefinition> tasks) async {}
  @override void dispose(){}
}
VaultDocument _doc(VaultController vault,String path,String text)=>VaultDocument(
  path:path,bytes:vault.parser.encode(text),modifiedAt:DateTime.utc(2026,12,25));
void _timed(String name,VoidCallback action){
  final clock=Stopwatch()..start();action();clock.stop();debugPrint('SYNTHETIC CI | $name | ${clock.elapsedMilliseconds} ms');
}
void main(){
  setUpAll(()=>initializeDateFormatting('ru'));
  test('large synthetic vault exact tag counts, workspace search and music candidates',(){
    final vault=VaultController();
    final body=List.filled(20,'Synthetic fixture content; no personal records.').join('\n');
    final documents=[
      for(var i=0;i<1800;i++)_doc(vault,'Notes/Fixture-$i.md',
        '---\ntags: [work, work/group${i%12}]\n---\n# Fixture $i\n$body${i==1799?' UniqueMarkerZZ':''}'),
      for(var i=0;i<200;i++)_doc(vault,'Archive/Fixture-$i.md','---\ntags: [work, hidden]\n---\n# Archive fixture $i'),
      for(var i=0;i<100;i++)_doc(vault,'Notes/Private-$i.md','---\ntags: [secret, work, hidden]\n---\n# Private fixture $i'),
      for(var i=0;i<800;i++)_doc(vault,'$musicFolder/Треки/manual-$i.md',lifeMarkdown({
        'type':'music-track','track_id':'manual-$i','title':'Song $i','artist':'Artist ${i%20}','album':'Album ${i%10}',
      },'Song $i')),
      _doc(vault,musicSnapshotPath,jsonEncode({'version':1,'tracks':[
        for(var i=0;i<500;i++)['snapshot-$i','Imported $i','Artist ${i%20}','','Album','','','','','FLAC',180,'','','','']
      ]})),
    ];
    _timed('index ${documents.length} synthetic documents',()=>vault.index.rebuild(documents));
    _timed('tag facets and exact/nested counts over ${vault.index.notes.length} notes',(){
      final facets=VaultTagFilter.facets(vault.index.notes);
      final work=facets.singleWhere((value)=>value.tag=='work');
      expect(work.exactCount,1800);expect(work.nestedCount,1800);
      expect(facets.any((value)=>value.tag=='hidden'),isFalse);
      expect(vault.index.notes.where(const VaultTagFilter('work/group3').matches).length,150);
    });
    _timed('local unique marker search',(){
      expect(vault.index.search('UniqueMarkerZZ').single.document.path,'Notes/Fixture-1799.md');
    });
    _timed('ranked workspace search',(){
      final result=WorkspaceNavigation(vault.index.notes,vault.index.documents).search('#work UniqueMarkerZZ');
      expect(result.single.note.document.path,'Notes/Fixture-1799.md');
    });
    _timed('music metadata load and matching 1300 titles',(){
      final tracks=loadMusicLibrary(vault.index.documents,vault.index.notes);
      expect(tracks,hasLength(1300));
      expect(musicMatches(tracks,title:'Song 799',artist:'Artist 19',album:'Album 9').single.track.id,'manual-799');
    });
  });
  test('large Unicode literal note search uses original offsets and cached ranges',(){
    final source=List.filled(12000,'İ😀 marker and source\n').join();
    final editor=NoteEditingController(path:'Notes/Large.md',source:source,baseHash:null,store:null);
    addTearDown(editor.dispose);
    _timed('literal find over ${source.length} UTF16 code units',(){
      expect(editor.searchMatches('marker'),hasLength(12000));
      expect(editor.searchMatches('marker').first.start,source.indexOf('marker'));
      expect(editor.searchMatches('marker').last.start,source.lastIndexOf('marker'));
    });
    _timed('100 next matches using cached ranges',(){
      editor.text.selection=const TextSelection.collapsed(offset:0);
      for(var i=0;i<100;i++){editor.findNext('marker');}
      expect(editor.searchCurrentIndex('marker'),100);
      expect(editor.dirty,isFalse);expect(editor.canUndo,isFalse);
    });
  });
  testWidgets('new project filters remain usable with a short Fold viewport',(tester)async{
    final vault=VaultController();
    final task=TaskController(vault,SyncController(vault),_Notifications());
    vault.index.rebuild([_doc(vault,'Tasks/Sample.md','---\ntype: task\nid: sample\nstatus: todo\npriority: high\n---\n# Sample')]);
    await tester.binding.setSurfaceSize(const Size(240,420));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(ProviderScope(overrides:[
      vaultControllerProvider.overrideWith((ref)=>vault),taskControllerProvider.overrideWith((ref)=>task),
    ],child:const MaterialApp(home:Scaffold(body:TasksScreen()))));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Поиск задач'));await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField),'Sample');await tester.pumpAndSettle();
    expect(find.text('Найдено: 1'),findsOneWidget);
    expect(tester.takeException(),isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('large synthetic task list still filters exact single result on compact width',(tester)async{
    final vault=VaultController();
    final documents=[
      for(var i=0;i<1200;i++)_doc(vault,'Tasks/Fixture-$i.md',
        '---\ntype: task\nid: fixture-$i\nstatus: todo\nproject: ${i%4==0?'':'Project-${i%8}'}\npriority: high\n---\n# Fixture-$i'),
    ];
    vault.index.rebuild(documents);
    final task=TaskController(vault,SyncController(vault),_Notifications());
    await tester.binding.setSurfaceSize(const Size(240,800));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    final clock=Stopwatch()..start();
    await tester.pumpWidget(ProviderScope(overrides:[
      vaultControllerProvider.overrideWith((ref)=>vault),taskControllerProvider.overrideWith((ref)=>task),
    ],child:const MaterialApp(home:Scaffold(body:TasksScreen()))));
    await tester.pumpAndSettle();
    debugPrint('SYNTHETIC CI | render 1200-task workspace | ${clock.elapsedMilliseconds} ms');
    await tester.tap(find.byTooltip('Поиск задач'));await tester.pumpAndSettle();
    clock.reset();
    await tester.enterText(find.byType(TextField),'Fixture-1196');await tester.pumpAndSettle();
    debugPrint('SYNTHETIC CI | compact exact task search | ${clock.elapsedMilliseconds} ms');
    expect(find.text('Найдено: 1'),findsOneWidget);
    expect(find.descendant(of:find.byType(Card),matching:find.text('Fixture-1196')),findsOneWidget);
    expect(tester.takeException(),isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
