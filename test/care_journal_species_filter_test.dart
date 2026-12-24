import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/app/providers.dart';
import 'package:pavel_vault/src/app/vault_controller.dart';
import 'package:pavel_vault/src/app/report_controller.dart';
import 'package:pavel_vault/src/app/session_controller.dart';
import 'package:pavel_vault/src/app/settings_controller.dart';
import 'package:pavel_vault/src/app/sync_controller.dart';
import 'package:pavel_vault/src/core/crypto/credential_store.dart';
import 'package:pavel_vault/src/core/crypto/encrypted_object_store.dart';
import 'package:pavel_vault/src/core/vault/life_hub.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';
import 'package:pavel_vault/src/features/life_hub/collections_hub_screen.dart';
import 'package:pavel_vault/src/features/vault/note_screen.dart';

VaultDocument doc(String path,String source)=>VaultDocument(
  path:path,modifiedAt:DateTime(2026,12,24),
  bytes:Uint8List.fromList(utf8.encode(source)));
void main(){
  testWidgets('care journal filters exact species and individual independently',(tester)async{
    const a='Areas/Паукообразные/Животные/A.md';
    const b='Areas/Паукообразные/Животные/B.md';
    const c='Areas/Паукообразные/Животные/C.md';
    var journal='# Care\n\n| Дата | Особь | Событие | Результат | Комментарий |\n| --- | --- | --- | --- | --- |\n';
    for(final item in [(a,'LP-01'),(b,'LP-02'),(c,'RB-01')]){
      journal=appendCareJournal(journal,path:item.$1,id:item.$2,
        action:'Наблюдение',at:DateTime(2026,12,24,9,15));
    }
    final vault=VaultController();
    vault.index.rebuild([
      doc(a,'---\ntype: specimen\nid: LP-01\nspecies: Lasiodora\n---\n# First'),
      doc(b,'---\ntype: specimen\nid: LP-02\nspecies: Lasiodora\n---\n# Second'),
      doc(c,'---\ntype: specimen\nid: RB-01\nspecies: Ranong\n---\n# Third'),
      doc(careJournalPath,journal),
    ]);
    await tester.binding.setSurfaceSize(const Size(240,900));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(ProviderScope(overrides:[
      vaultControllerProvider.overrideWith((ref)=>vault),
    ],child:MaterialApp(home:LifeSectionScreen(section:lifeSections.firstWhere((s)=>s.key=='arachnids')))));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Журнал'));
    await tester.pumpAndSettle();
    expect(find.text('3 событий'),findsOneWidget);
    await tester.tap(find.text('Все виды'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lasiodora').last);
    await tester.pumpAndSettle();
    expect(find.text('2 событий'),findsOneWidget);
    expect(find.textContaining('Наблюдение · RB-01'),findsNothing);
    await tester.tap(find.text('Все особи'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('LP-02 · Second').last);
    await tester.pumpAndSettle();
    expect(find.text('1 событий'),findsOneWidget);
    expect(find.text('Наблюдение · LP-02'),findsOneWidget);
    expect(find.text('Наблюдение · LP-01'),findsNothing);
    expect(find.textContaining('09:15'),findsOneWidget);
    final source=find.byTooltip('Открыть запись журнала');
    expect(source,findsOneWidget);
    await tester.tap(source);await tester.pumpAndSettle();
    expect(find.byType(NoteScreen),findsOneWidget);
    expect(tester.widget<NoteScreen>(find.byType(NoteScreen)).note.document.path,careJournalPath);
    // Let the test framework report the original render diagnostics rather
    // than consuming a FlutterError with takeException.
  });

  testWidgets('collection export uses the active filtered care journal snapshot',(tester)async{
    const a='Areas/Паукообразные/Животные/A.md';
    const b='Areas/Паукообразные/Животные/B.md';
    var journal='# Care\n\n| Дата | Особь | Событие | Результат | Комментарий |\n| --- | --- | --- | --- | --- |\n';
    journal=appendCareJournal(journal,path:a,id:'LP-01',action:'Наблюдение',at:DateTime(2026,12,24));
    journal=appendCareJournal(journal,path:b,id:'RB-01',action:'Наблюдение',at:DateTime(2026,12,24));
    final vault=VaultController()..ready=true..store=EncryptedObjectStore();
    vault.index.rebuild([
      doc(a,'---\ntype: specimen\nid: LP-01\nspecies: Lasiodora\n---\n# First'),
      doc(b,'---\ntype: specimen\nid: RB-01\nspecies: Ranong\n---\n# Second'),
      doc(careJournalPath,journal),
    ]);
    final credentials=CredentialStore(),sync=SyncController(vault);
    final settings=SettingsController(credentials,vault);
    final session=SessionController(credentials:credentials,vault:vault,sync:sync,
      settings:settings,reports:ReportController(vault))..activeProfileId=localWorkspaceId..initialized=true;
    await tester.pumpWidget(ProviderScope(overrides:[
      vaultControllerProvider.overrideWith((ref)=>vault),
      syncControllerProvider.overrideWith((ref)=>sync),
      sessionControllerProvider.overrideWith((ref)=>session),
    ],child:MaterialApp(home:LifeSectionScreen(section:lifeSections.firstWhere((s)=>s.key=='arachnids')))));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Журнал'));await tester.pumpAndSettle();
    await tester.tap(find.text('Все виды'));await tester.pumpAndSettle();
    await tester.tap(find.text('Lasiodora').last);await tester.pumpAndSettle();
    expect(find.text('1 событий'),findsOneWidget);
    await tester.tap(find.text('Экспорт CSV'));await tester.pumpAndSettle();
    expect(find.text('Экспорт журнала коллекции'),findsOneWidget);
    expect(find.text('Все по фильтру (1)'),findsOneWidget);
    await tester.tap(find.text('Отмена'));await tester.pumpAndSettle();
    expect(tester.takeException(),isNull);
  });
}
