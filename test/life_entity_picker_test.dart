import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/core/markdown/obsidian_parser.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';
import 'package:pavel_vault/src/features/life_hub/life_entity_picker.dart';

ParsedNote note(String id) {
  final parser=ObsidianParser();
  return parser.parse(VaultDocument(
    path:'Animals/$id.md',
    bytes:parser.encode('---\nid: $id\nspecies: Lasiodora parahybana\n---\n# Паук'),
    modifiedAt:DateTime.utc(2026,12,24),
  ));
}

void main(){
  test('search finds exact ID in case-insensitive species and multi-word input',(){
    final items=[note('LP-01'),note('LP-02')];
    expect(filterLifeEntities(items,'LASIODORA lp-02').single.document.path,
      'Animals/LP-02.md');
    expect(filterLifeEntities(items,'unknown'),isEmpty);
  });
  testWidgets('same-name specimens are distinguishable in searchable picker',(tester)async{
    await tester.binding.setSurfaceSize(const Size(240,720));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    ParsedNote? picked;
    await tester.pumpWidget(MaterialApp(home:Builder(builder:(context)=>Scaffold(
      body:TextButton(onPressed:()async{
        picked=await showLifeEntityPicker(context,title:'Пауки',
          notes:[note('LP-01'),note('LP-02')]);
      },child:const Text('Выбрать')),
    ))));
    await tester.tap(find.text('Выбрать'));await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField),'lp-02');await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('Animals/LP-01.md')),findsNothing);
    await tester.tap(find.byKey(const ValueKey('Animals/LP-02.md')));
    await tester.pumpAndSettle();
    expect(picked?.document.path,'Animals/LP-02.md');
    expect(tester.takeException(),isNull);
  });
}
