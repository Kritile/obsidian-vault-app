import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/app/providers.dart';
import 'package:pavel_vault/src/app/vault_controller.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';
import 'package:pavel_vault/src/features/vault/vault_browser_screen.dart';

void main() {
  testWidgets('browse nested folders, see counts, select the current folder', (tester) async {
    final vault = VaultController();
    VaultDocument doc(String path) => VaultDocument(path:path,
      bytes:vault.parser.encode('# File'),modifiedAt:DateTime(2026,12,24));
    vault.index.rebuild([doc('Areas/Pets/Dog.md'),doc('Areas/Pets/Spiders/Spider.md'),
      doc('Areas/Pets2/Sibling.md')]);
    await tester.pumpWidget(ProviderScope(overrides:[
      vaultControllerProvider.overrideWith((ref)=>vault),
    ],child:const MaterialApp(home:Scaffold(body:VaultBrowserScreen()))));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Папка'));await tester.pumpAndSettle();
    await tester.tap(find.text('Areas'));await tester.pumpAndSettle();
    expect(find.text('2 объектов'),findsOneWidget);
    await tester.tap(find.text('Pets'));await tester.pumpAndSettle();
    expect(find.text('Areas/Pets'),findsOneWidget);
    expect(find.text('Spiders'),findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('vault-folder-select-current')));
    await tester.pumpAndSettle();
    expect(find.text('Areas/Pets'),findsOneWidget);
    expect(tester.takeException(),isNull);
  });
  testWidgets('folder filter includes descendants, excludes sibling prefix, combines with search and clears on 240px', (tester) async {
    final vault = VaultController();
    VaultDocument doc(String path, String content) => VaultDocument(
      path: path, bytes: vault.parser.encode(content), modifiedAt: DateTime(2026, 12, 24),
    );
    vault.index.rebuild([
      doc('Areas/Pets/Dog.md', '# Dog'),
      doc('Areas/Pets/Spiders/Spider.md', '# Spider'),
      doc('Areas/Pets2/Other.md', '# Other'),
      doc('Areas/Pets/Spiders/Care.pdf', ''),
      doc('Areas/Pets2/Outside.pdf', ''),
    ]);
    await tester.binding.setSurfaceSize(const Size(240, 1100));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(ProviderScope(overrides: [
      vaultControllerProvider.overrideWith((ref) => vault),
    ], child: const MaterialApp(home: Scaffold(body: VaultBrowserScreen()))));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Папка')); await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('vault-folder-search')), 'Pets');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Areas/Pets').last); await tester.pumpAndSettle();
    expect(find.text('Dog'), findsOneWidget);
    expect(find.text('Spider'), findsOneWidget);
    expect(find.text('Other'), findsNothing);
    expect(find.text('Outside.pdf'), findsNothing);
    await tester.enterText(find.byType(SearchBar), 'Care.pdf');
    await tester.pumpAndSettle();
    expect(find.descendant(of:find.byType(Card),matching:find.text('Care.pdf')), findsOneWidget);
    expect(find.text('Dog'), findsNothing);
    await tester.enterText(find.byType(SearchBar), '');
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Папка')); await tester.pumpAndSettle();
    await tester.tap(find.text('Все папки').last); await tester.pumpAndSettle();
    expect(find.text('Other'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
