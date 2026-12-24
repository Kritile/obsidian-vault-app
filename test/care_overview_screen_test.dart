import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/app/providers.dart';
import 'package:pavel_vault/src/app/vault_controller.dart';
import 'package:pavel_vault/src/core/vault/life_hub.dart';
import 'package:pavel_vault/src/core/vault/care_check_plan.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';
import 'package:pavel_vault/src/features/life_hub/collections_hub_screen.dart';

void main() {
  testWidgets('only configured due checks show in due filter without fictitious journal events', (tester) async {
    final vault = VaultController();
    final now=DateTime.now();
    const a='Areas/Паукообразные/Животные/A.md';
    const b='Areas/Паукообразные/Животные/B.md';
    final plan=CareCheckPlan(section:'arachnids',targetPath:a,action:'Корм предложен',
      intervalDays:7,firstCheck:lifeDay(DateTime(now.year,now.month,now.day-1)));
    VaultDocument doc(String path, String content) => VaultDocument(
      path:path,bytes:vault.parser.encode(content),modifiedAt:now);
    vault.index.rebuild([
      doc(a,'---\ntype: specimen\nid: A\n---\n# A'),
      doc(b,'---\ntype: specimen\nid: B\n---\n# B'),
      doc(await carePlanPath(plan),serializeCareCheckPlan(plan)),
    ]);
    await tester.binding.setSurfaceSize(const Size(240,720));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(ProviderScope(overrides:[
      vaultControllerProvider.overrideWith((ref)=>vault),
    ],child:MaterialApp(home:CareOverviewScreen(section:lifeSections.firstWhere((s)=>s.key=='arachnids')))));
    await tester.pumpAndSettle();
    expect(find.textContaining('Просрочено'),findsOneWidget);
    expect(find.text('Нет записи'),findsNWidgets(2));
    expect(find.text('К проверке: 1'),findsOneWidget);
    await tester.tap(find.text('К проверке: 1'));
    await tester.pumpAndSettle();
    expect(find.text('A'),findsOneWidget);
    expect(find.text('B'),findsNothing);
    expect(tester.takeException(),isNull);
  });

  testWidgets('care overview is reachable on Fold cover width and shows real/missing dates', (tester) async {
    final vault = VaultController();
    final now=DateTime.now();
    final a='Areas/Паукообразные/Животные/A.md';
    final b='Areas/Паукообразные/Животные/B.md';
    VaultDocument doc(String path, String content) => VaultDocument(
      path:path,bytes:vault.parser.encode(content),modifiedAt:now);
    var journal='# Care\n\n| Дата | Особь | Событие | Результат | Комментарий |\n| --- | --- | --- | --- | --- |\n';
    journal=appendCareJournal(journal,path:a,id:'A',action:'Корм предложен',
      at:DateTime(now.year,now.month,now.day-3,12));
    vault.index.rebuild([
      doc(a,'---\ntype: specimen\nid: A\n---\n# A'),
      doc(b,'---\ntype: specimen\nid: B\n---\n# B'),
      doc(careJournalPath,journal),
    ]);
    await tester.binding.setSurfaceSize(const Size(240,720));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(ProviderScope(overrides:[
      vaultControllerProvider.overrideWith((ref)=>vault),
    ],child:MaterialApp(home:LifeSectionScreen(section:lifeSections.firstWhere((s)=>s.key=='arachnids')))));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Контроль ухода'));
    await tester.pumpAndSettle();
    expect(find.text('Нет записи'),findsOneWidget);
    expect(find.textContaining('3 дн. назад'),findsOneWidget);
    expect(tester.takeException(),isNull);
  });
}
