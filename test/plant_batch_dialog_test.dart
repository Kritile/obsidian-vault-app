import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/app/vault_controller.dart';
import 'package:pavel_vault/src/core/vault/plant_care_batch_service.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';
import 'package:pavel_vault/src/features/life_hub/plant_batch_dialog.dart';

void main() {
  testWidgets('plant batch keeps only remaining targets selected after partial failure', (tester) async {
    final vault = VaultController();
    final notes = [for (final name in ['Monstera','Ficus','Philodendron'])
      vault.parser.parse(VaultDocument(path:'Areas/Растения/$name.md',
        bytes:vault.parser.encode('---\ntype: plant\n---\n# $name'),
        modifiedAt:DateTime(2026,12,23)))];
    final attempts = <List<String>>[];
    await tester.binding.setSurfaceSize(const Size(320,800));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:Builder(builder:(context)=>FilledButton(
      onPressed:()=>showDialog<int>(context:context,builder:(_)=>PlantBatchEditor(
        notes:notes,write:(selected,action,at,comment,progress) async {
          final paths=selected.map((n)=>n.document.path).toList();
          attempts.add(paths);
          expect(action,'Полил');
          if(attempts.length==1){
            progress(1,paths.length);
            return PlantBatchResult(completed:[paths.first],remaining:paths.skip(1).toList(),error:'Повторите оставшиеся');
          }
          return PlantBatchResult(completed:paths,remaining:const[]);
        })),child:const Text('Открыть'),
    )))));
    await tester.tap(find.text('Открыть'));await tester.pumpAndSettle();
    expect(tester.widgetList<CheckboxListTile>(find.byType(CheckboxListTile)).every((tile)=>tile.value!=true),isTrue);
    final save=find.widgetWithText(FilledButton,'Записать уход');
    expect(tester.widget<FilledButton>(save).onPressed,isNull);
    await tester.tap(find.widgetWithText(CheckboxListTile,'Monstera'));
    await tester.tap(find.widgetWithText(CheckboxListTile,'Ficus'));
    await tester.pumpAndSettle();
    final dropdown=find.byType(DropdownButtonFormField<String>);
    await tester.ensureVisible(dropdown);await tester.tap(dropdown);await tester.pumpAndSettle();
    await tester.tap(find.text('Полил').last);await tester.pumpAndSettle();
    await tester.tap(save);await tester.pumpAndSettle();
    expect(attempts.single,[notes[0].document.path,notes[1].document.path]);
    expect(find.text('Повторите оставшиеся'),findsOneWidget);
    final done=find.widgetWithText(CheckboxListTile,'Monstera');
    expect(tester.widget<CheckboxListTile>(done).onChanged,isNull);
    await tester.tap(find.text('Записать оставшиеся'));await tester.pumpAndSettle();
    expect(attempts.last,[notes[1].document.path]);
    expect(find.byType(PlantBatchEditor),findsNothing);
    expect(tester.takeException(),isNull);
  });
}
