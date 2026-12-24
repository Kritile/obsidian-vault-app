import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/app/vault_controller.dart';
import 'package:pavel_vault/src/core/vault/care_check_plan.dart';
import 'package:pavel_vault/src/core/vault/life_hub.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';
import 'package:pavel_vault/src/features/life_hub/care_check_dialog.dart';

void main() {
  testWidgets('plan editor requires explicit valid interval and date, and returns only on save', (tester) async {
    final vault = VaultController();
    final note = vault.parser.parse(VaultDocument(
      path: 'Areas/Паукообразные/Животные/A.md',
      bytes: vault.parser.encode('---\ntype: specimen\n---\n# A'),
      modifiedAt: DateTime(2026,12,24),
    ));
    final section=lifeSections.firstWhere((s)=>s.key=='arachnids');
    CareCheckPlan? result;
    await tester.binding.setSurfaceSize(const Size(240,720));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(home:Scaffold(
      body:Builder(builder:(context)=>FilledButton(onPressed:() async {
        result=await showDialog<CareCheckPlan>(context:context,
          builder:(_)=>CareCheckPlanEditor(section:section,target:note,action:'Вода проверена'));
      },child:const Text('Открыть'))),
    )));
    await tester.tap(find.text('Открыть'));
    await tester.pumpAndSettle();
    final interval=find.byWidgetPredicate((w)=>w is TextField && w.decoration?.labelText=='Интервал, дней');
    final first=find.byWidgetPredicate((w)=>w is TextField && w.decoration?.labelText=='Первая проверка');
    expect(tester.widget<TextField>(interval).controller!.text,isEmpty);
    expect(tester.widget<TextField>(first).controller!.text,isEmpty);
    await tester.tap(find.text('Сохранить план'));
    await tester.pumpAndSettle();
    expect(result,isNull);
    expect(find.textContaining('Укажите интервал'),findsOneWidget);
    await tester.ensureVisible(interval);
    await tester.enterText(interval,'7');
    await tester.ensureVisible(first);
    await tester.enterText(first,'2026-02-31');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Сохранить план'));
    await tester.pumpAndSettle();
    expect(result,isNull);
    await tester.enterText(first,'2026-12-24');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Сохранить план'));
    await tester.pumpAndSettle();
    expect(result?.intervalDays,7);
    expect(result?.firstCheck,'2026-12-24');
    expect(result?.paused,isFalse);
    expect(tester.takeException(),isNull);

    await tester.tap(find.text('Открыть'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Отмена'));
    await tester.pumpAndSettle();
    expect(result,isNull);
  });
}
