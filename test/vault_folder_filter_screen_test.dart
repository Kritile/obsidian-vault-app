import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/app/providers.dart';
import 'package:pavel_vault/src/app/report_controller.dart';
import 'package:pavel_vault/src/app/session_controller.dart';
import 'package:pavel_vault/src/app/settings_controller.dart';
import 'package:pavel_vault/src/app/sync_controller.dart';
import 'package:pavel_vault/src/core/crypto/credential_store.dart';
import 'package:pavel_vault/src/core/crypto/encrypted_object_store.dart';
import 'package:pavel_vault/src/app/vault_controller.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';
import 'package:pavel_vault/src/features/vault/vault_browser_screen.dart';

class _LocalStore extends EncryptedObjectStore{
  final values=<String,Uint8List>{};
  @override Future<Uint8List?> read(String key)async=>values[key];
  @override Future<void> write(String key,Uint8List bytes)async{values[key]=Uint8List.fromList(bytes);}
  @override Future<void> remove(String key)async{values.remove(key);}
}
void main() {
  testWidgets('tag snapshot and source list disappear on session lock',(tester)async{
    final vault=VaultController()..ready=true..store=_LocalStore();
    vault.index.rebuild([VaultDocument(path:'Notes/Fixture.md',
      bytes:vault.parser.encode('---\ntags: [personal-fixture]\n---\n# Personal fixture'),modifiedAt:DateTime(2026,12,25))]);
    final credentials=CredentialStore(),sync=SyncController(vault);
    final settings=SettingsController(credentials,vault);
    final session=SessionController(credentials:credentials,vault:vault,sync:sync,
      settings:settings,reports:ReportController(vault))..activeProfileId=localWorkspaceId..initialized=true;
    await tester.pumpWidget(ProviderScope(overrides:[
      vaultControllerProvider.overrideWith((ref)=>vault),
      syncControllerProvider.overrideWith((ref)=>sync),
      sessionControllerProvider.overrideWith((ref)=>session),
    ],child:const MaterialApp(home:Scaffold(body:VaultBrowserScreen()))));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Теги'));await tester.pumpAndSettle();
    expect(find.widgetWithText(ListTile,'#personal-fixture'),findsOneWidget);
    session.lock();await tester.pumpAndSettle();
    expect(find.text('#personal-fixture'),findsNothing);
    expect(find.text('Personal fixture'),findsNothing);
    expect(find.byType(TextField),findsNothing);
    expect(tester.takeException(),isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('tag scope combines exact/nested tags with search and hides private discovery at 240px',(tester)async{
    final vault=VaultController();
    VaultDocument doc(String path,String content)=>VaultDocument(path:path,bytes:vault.parser.encode(content),modifiedAt:DateTime(2026,12,24));
    vault.index.rebuild([
      doc('Notes/Alpha.md','---\ntags: [work, work/frontend]\n---\n# Alpha'),
      doc('Notes/Beta.md','---\ntags: [work/backend]\n---\n# Beta'),
      doc('Notes/Gamma.md','---\ntags: [workshop]\n---\n# Gamma'),
      doc('Notes/Private.md','---\ntags: [secret, work, hidden-tag]\n---\n# Private fixture'),
      doc('Credentials/Hidden.md','---\ntags: [work, password-tag]\n---\n# Credential fixture'),
      doc('Notes/File.pdf',''),
    ]);
    await tester.binding.setSurfaceSize(const Size(240,1100));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(ProviderScope(overrides:[
      vaultControllerProvider.overrideWith((ref)=>vault),
    ],child:const MaterialApp(home:Scaffold(body:VaultBrowserScreen()))));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Теги'));await tester.pumpAndSettle();
    final search=find.widgetWithText(TextField,'Найти тег');
    await tester.enterText(search,'work');await tester.pumpAndSettle();
    final work=find.widgetWithText(ListTile,'#work');
    expect(work,findsOneWidget);
    expect(find.descendant(of:work,matching:find.text('1 точно · 2 с вложенными')),findsOneWidget);
    expect(find.text('#hidden-tag'),findsNothing);
    expect(find.text('#password-tag'),findsNothing);
    await tester.tap(work);await tester.pumpAndSettle();
    expect(find.text('Alpha'),findsOneWidget);
    expect(find.text('Beta'),findsNothing);
    expect(find.text('Gamma'),findsNothing);
    expect(find.text('Private fixture'),findsNothing);
    expect(find.text('File.pdf'),findsNothing);
    await tester.tap(find.byTooltip('Теги'));await tester.pumpAndSettle();
    await tester.tap(find.text('Включать вложенные теги'));await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField,'Найти тег'),'work');await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile,'#work'));await tester.pumpAndSettle();
    expect(find.text('Alpha'),findsOneWidget);
    expect(find.text('Beta'),findsOneWidget);
    expect(find.text('Gamma'),findsNothing);
    await tester.enterText(find.byType(SearchBar),'Beta');await tester.pumpAndSettle();
    expect(find.text('Alpha'),findsNothing);
    expect(find.descendant(of:find.byType(Card),matching:find.text('Beta')),findsOneWidget);
    await tester.enterText(find.byType(SearchBar),'');await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Очистить тег'));await tester.pumpAndSettle();
    expect(find.text('Gamma'),findsOneWidget);
    expect(tester.takeException(),isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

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
