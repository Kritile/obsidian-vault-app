import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/core/markdown/obsidian_parser.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';
import 'package:pavel_vault/src/core/vault/workspace_navigation.dart';
import 'package:pavel_vault/src/features/command_center/command_palette.dart';

void main() {
  testWidgets('physical keyboard selects the second exact result and Enter opens it',(tester)async{
    final parser=ObsidianParser();
    VaultDocument doc(String path)=>VaultDocument(path:path,bytes:parser.encode('# Plan'),modifiedAt:DateTime.utc(2026));
    final documents=[doc('A/Plan.md'),doc('B/Plan.md')];
    final nav=WorkspaceNavigation(documents.map(parser.parse),documents);
    WorkspaceSelection? selection;
    await tester.pumpWidget(MaterialApp(home:Builder(builder:(context)=>Scaffold(body:TextButton(onPressed:()async{
      selection=await showCommandPalette(context,navigation:nav,pins:WorkspacePins([]),onPinsChanged:(_)async=>true);
    },child:const Text('Open'))))));
    await tester.tap(find.text('Open'));await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField),'Plan');await tester.pumpAndSettle(const Duration(milliseconds:200));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);await tester.pumpAndSettle();
    final selected=tester.widgetList<ListTile>(find.byType(ListTile)).where((tile)=>tile.selected);
    expect(selected.single.subtitle,isA<Text>().having((text)=>text.data,'path','B/Plan.md'));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);await tester.pumpAndSettle();
    expect(selection?.notePath,'B/Plan.md');
    expect(tester.takeException(),isNull);
  });

  testWidgets('command palette fits narrow Fold screen and opens an exact note', (tester) async {
    await tester.binding.setSurfaceSize(const Size(240, 720));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final document = VaultDocument(path: 'Notes/Plant.md',
      bytes: ObsidianParser().encode('# Monstera'), modifiedAt: DateTime.utc(2026));
    final nav = WorkspaceNavigation([ObsidianParser().parse(document)], [document]);
    WorkspaceSelection? selection;
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (context) =>
      Scaffold(body: TextButton(onPressed: () async {
        selection = await showCommandPalette(context,
          navigation: nav, pins: WorkspacePins([]),
          onPinsChanged: (_) async => true);
      }, child: const Text('Open'))))));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Monstera');
    await tester.pumpAndSettle(const Duration(milliseconds: 200));
    expect(tester.takeException(), isNull);
    final noteTile = find.widgetWithText(ListTile, 'Monstera');
    expect(noteTile, findsOneWidget);
    await tester.tap(noteTile);
    await tester.pumpAndSettle();
    expect(selection?.notePath, 'Notes/Plant.md');
  });
}
