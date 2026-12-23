import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/core/markdown/obsidian_parser.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';
import 'package:pavel_vault/src/core/vault/workspace_navigation.dart';
import 'package:pavel_vault/src/features/command_center/command_palette.dart';

void main() {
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
