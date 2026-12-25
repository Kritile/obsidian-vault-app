import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/core/markdown/obsidian_parser.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';
import 'package:pavel_vault/src/core/vault/workspace_navigation.dart';
import 'package:pavel_vault/src/features/command_center/command_palette.dart';

void main() {
  testWidgets('recent notes appear after favorites without duplicates and can be cleared at Fold width',(tester)async{
    await tester.binding.setSurfaceSize(const Size(240,800));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    final parser=ObsidianParser();
    VaultDocument doc(String path,String title)=>VaultDocument(path:path,bytes:parser.encode('# $title'),modifiedAt:DateTime.utc(2026));
    final documents=[doc('A/One.md','Favorite'),doc('B/Two.md','Recently opened'),doc('Archive/Old.md','Archive note')];
    final nav=WorkspaceNavigation(documents.map(parser.parse),documents);
    var clears=0;
    await tester.pumpWidget(MaterialApp(home:Builder(builder:(context)=>Scaffold(body:TextButton(onPressed:()async{
      await Function.apply(showCommandPalette,[context],{
        #navigation:nav,#pins:WorkspacePins(['A/One.md']),#onPinsChanged:(_)async=>true,
        #recentPaths:['A/One.md','B/Two.md','Archive/Old.md','Missing.md'],
        #onClearRecents:()async{clears++;return true;},
      }) as Future<WorkspaceSelection?>;
    },child:const Text('Open history'))))));
    await tester.tap(find.text('Open history'));await tester.pumpAndSettle();
    expect(find.text('Избранное'),findsOneWidget);
    expect(find.text('Недавно открыты'),findsOneWidget);
    expect(find.text('Favorite'),findsOneWidget);
    expect(find.text('Recently opened'),findsOneWidget);
    expect(find.text('Archive note'),findsNothing);
    expect(find.text('Missing.md'),findsNothing);
    await tester.tap(find.byTooltip('Очистить историю открытий'));await tester.pumpAndSettle();
    expect(clears,1);
    expect(find.text('Favorite'),findsOneWidget);
    expect(find.text('Recently opened'),findsNothing);
    expect(tester.takeException(),isNull);
  });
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
