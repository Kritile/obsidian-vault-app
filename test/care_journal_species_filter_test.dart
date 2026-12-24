import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/app/providers.dart';
import 'package:pavel_vault/src/app/vault_controller.dart';
import 'package:pavel_vault/src/core/vault/life_hub.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';
import 'package:pavel_vault/src/features/life_hub/collections_hub_screen.dart';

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
        action:'Наблюдение',at:DateTime(2026,12,24));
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
    // Let the test framework report the original render diagnostics rather
    // than consuming a FlutterError with takeException.
  });
}
