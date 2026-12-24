import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/app/providers.dart';
import 'package:pavel_vault/src/app/session_controller.dart';
import 'package:pavel_vault/src/app/sync_controller.dart';
import 'package:pavel_vault/src/app/report_controller.dart';
import 'package:pavel_vault/src/app/settings_controller.dart';
import 'package:pavel_vault/src/app/vault_controller.dart';
import 'package:pavel_vault/src/core/crypto/credential_store.dart';
import 'package:pavel_vault/src/core/crypto/encrypted_object_store.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';
import 'package:pavel_vault/src/features/life_hub/label_dialog.dart';


class _IdentityVault extends VaultController {
  _IdentityVault(){ready=true;store=EncryptedObjectStore();}
  final files=<String,VaultDocument>{};
  void add(String path,String source){
    files[path]=VaultDocument(path:path,bytes:parser.encode(source),modifiedAt:DateTime(2026,12,24),contentHash:'hash-${source.length}');
    index.rebuild(files.values.toList());notifyListeners();
  }
  @override
  Future<VaultDocument?> read(String path)async=>files[path];
  @override
  Future<String?> recordLifeFileEvent({required String type,required String path,String oldPath=''})async=>null;
  @override
  Future<String> saveLocalIfUnchanged(String path,String source,{required String? expectedHash,required EncryptedObjectStore expectedStore})async{
    if(!identical(expectedStore,store)||files[path]?.contentHash!=expectedHash)throw const NoteRevisionChanged();
    add(path,source);return files[path]!.contentHash!;
  }
}

void main() {

  testWidgets('explicit missing plant ID updates QR before export without altering body',(tester)async{
    final vault=_IdentityVault();
    const path='Areas/Растения/Monstera.md';
    vault.add(path,'---\ntype: plant\nlatin: Monstera\n---\n# Monstera\nKeep this');
    final credentials=CredentialStore(),sync=SyncController(vault);
    final session=SessionController(credentials:credentials,vault:vault,sync:sync,
      settings:SettingsController(credentials,vault),reports:ReportController(vault))..activeProfileId=localWorkspaceId;
    final exports=<String>[];
    await tester.binding.setSurfaceSize(const Size(400,900));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(ProviderScope(overrides:[
      vaultControllerProvider.overrideWith((ref)=>vault),syncControllerProvider.overrideWith((ref)=>sync),
      sessionControllerProvider.overrideWith((ref)=>session),
    ],child:MaterialApp(home:Consumer(builder:(context,ref,_)=>Scaffold(
      body:FilledButton(onPressed:()=>showLabels(context,ref,[vault.index.byPath(path)!],
        pdfExport:(notes,uris,current)async{exports.addAll(uris);return 'label.pdf';}),child:const Text('Бирка')),
    )))));
    await tester.tap(find.text('Бирка'));await tester.pumpAndSettle();
    await tester.enterText(find.byWidgetPredicate((w)=>w is TextField&&w.decoration?.labelText=='Имя Vault в Obsidian'),'pavel-vault');
    final assign=find.text('Назначить ID (1)');
    await tester.ensureVisible(assign);await tester.tap(assign);await tester.pumpAndSettle();
    final id=vault.index.byPath(path)!.frontmatter['id'] as String;
    expect(id,startsWith('PL-'));expect((await vault.read(path))!.text,contains('Keep this'));
    await tester.tap(find.text('PDF A4'));await tester.pumpAndSettle();
    expect(Uri.parse(exports.single).queryParameters['vellum_id'],id);
    expect(Uri.parse(exports.single).queryParameters['vellum_section'],'plants');
    expect(tester.takeException(),isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('A4 PDF and SVG stay separate, duplicate basename resolves exact note, stale profile cannot export', (tester) async {
    final vault=VaultController()..ready=true..store=EncryptedObjectStore();
    const target='Areas/Растения/Monstera.md';
    VaultDocument doc(String path) => VaultDocument(path:path,bytes:vault.parser.encode('---\ntype: plant\n---\n# Monstera'),modifiedAt:DateTime(2026,12,24));
    vault.index.rebuild([doc(target),doc('Archive/Monstera.md')]);
    final note=vault.index.byPath(target)!;
    final credential=CredentialStore();
    final sync=SyncController(vault);
    final session=SessionController(credentials:credential,vault:vault,sync:sync,
      settings:SettingsController(credential,vault),reports:ReportController(vault))..activeProfileId=localWorkspaceId;
    final exports=<List<String>>[];
    await tester.binding.setSurfaceSize(const Size(240,720));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(ProviderScope(overrides:[
      vaultControllerProvider.overrideWith((ref)=>vault),
      sessionControllerProvider.overrideWith((ref)=>session),
    ],child:MaterialApp(home:Consumer(builder:(context,ref,_)=>Scaffold(
      body:FilledButton(onPressed:()=>showLabels(context,ref,[note],pdfExport:(notes,uris,current) async {
        exports.add(uris);return 'labels.pdf';
      }),child:const Text('Бирка')),
    )))));
    await tester.tap(find.text('Бирка'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byWidgetPredicate((w)=>w is TextField && w.decoration?.labelText=='Имя Vault в Obsidian'),'pavel-vault');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('SVG A4'),findsOneWidget);
    expect(find.text('PDF A4'),findsOneWidget);
    expect(find.textContaining('100%'),findsOneWidget);
    await tester.tap(find.text('PDF A4'));
    await tester.pumpAndSettle();
    expect(exports,hasLength(1));
    expect(Uri.parse(exports.single.single).queryParameters['file'],'Areas/Растения/Monstera');
    session.activeProfileId='another-profile';
    await tester.tap(find.text('PDF A4'));
    await tester.pumpAndSettle();
    expect(exports,hasLength(1));
    await tester.tap(find.text('Закрыть'));
    await tester.pumpAndSettle();
    expect(tester.takeException(),isNull);
  });
  testWidgets('optional durable ID is encoded only when explicitly selected',(tester)async{
    final vault=VaultController()..ready=true..store=EncryptedObjectStore();
    const target='Areas/Паукообразные/Животные/A.md';
    final doc=VaultDocument(path:target,bytes:vault.parser.encode('---\ntype: specimen\nid: LP-01\nspecies: Test\n---\n# A'),modifiedAt:DateTime(2026,12,24));
    vault.index.rebuild([doc]);
    final note=vault.index.byPath(target)!;
    final credential=CredentialStore();
    final sync=SyncController(vault);
    final session=SessionController(credentials:credential,vault:vault,sync:sync,
      settings:SettingsController(credential,vault),reports:ReportController(vault))..activeProfileId=localWorkspaceId;
    final exports=<List<String>>[];
    await tester.binding.setSurfaceSize(const Size(400,900));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(ProviderScope(overrides:[
      vaultControllerProvider.overrideWith((ref)=>vault),sessionControllerProvider.overrideWith((ref)=>session),
    ],child:MaterialApp(home:Consumer(builder:(context,ref,_)=>Scaffold(
      body:FilledButton(onPressed:()=>showLabels(context,ref,[note],pdfExport:(notes,uris,current)async{
        exports.add(uris);return 'labels.pdf';
      }),child:const Text('Бирка')),
    )))));
    await tester.tap(find.text('Бирка'));await tester.pumpAndSettle();
    await tester.enterText(find.byWidgetPredicate((w)=>w is TextField&&w.decoration?.labelText=='Имя Vault в Obsidian'),'pavel-vault');
    await tester.testTextInput.receiveAction(TextInputAction.done);await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,isFalse);
    await tester.tap(find.text('PDF A4'));await tester.pumpAndSettle();
    expect(Uri.parse(exports.single.single).queryParameters['file'],'Areas/Паукообразные/Животные/A');
    expect(Uri.parse(exports.single.single).queryParameters.containsKey('vellum_id'),isFalse);
    await tester.ensureVisible(find.text('Устойчивый ID в Vellum'));
    await tester.tap(find.text('Устойчивый ID в Vellum'));await tester.pumpAndSettle();
    await tester.tap(find.text('PDF A4'));await tester.pumpAndSettle();
    final query=Uri.parse(exports.last.single).queryParameters;
    expect(query['vellum_id'],'LP-01');
    expect(query['vellum_section'],'arachnids');
    expect(tester.takeException(),isNull);
  });

}
