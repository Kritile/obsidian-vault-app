import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pavel_vault/src/app/providers.dart';
import 'package:pavel_vault/src/app/session_controller.dart';
import 'package:pavel_vault/src/app/sync_controller.dart';
import 'package:pavel_vault/src/app/report_controller.dart';
import 'package:pavel_vault/src/app/settings_controller.dart';
import 'package:pavel_vault/src/core/crypto/credential_store.dart';
import 'package:pavel_vault/src/core/crypto/encrypted_object_store.dart';
import 'package:pavel_vault/src/app/vault_controller.dart';
import 'package:pavel_vault/src/core/vault/life_hub.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';
import 'package:pavel_vault/src/features/life_hub/care_batch_dialog.dart';

class _LocalVault extends VaultController {
  final files=<String,VaultDocument>{};
  @override
  Future<VaultDocument?> read(String path) async => files[path];
}
class _RecordingSync extends SyncController {
  _RecordingSync(super.vault);
  final writes=<String,String>{};
  @override
  Future<String> saveEditedNote(String path,String source,{
    required String expectedHash,required EncryptedObjectStore expectedStore,
  }) async {writes[path]=source;return 'new-revision';}
}

void main(){
  testWidgets('group action has no default selection and logs only confirmed targets in original profile',(tester)async{
    final vault=_LocalVault()..ready=true..store=EncryptedObjectStore();
    final notes=<ParsedNote>[];
    for(final id in ['A','B']){
      final path='Areas/Паукообразные/Животные/$id.md';
      final doc=VaultDocument(path:path,bytes:vault.parser.encode('---\ntype: specimen\nid: $id\nspecies: Test\n---\n# $id'),
        modifiedAt:DateTime(2026,12,24),contentHash:'hash-$id');
      vault.files[path]=doc;notes.add(vault.parser.parse(doc));
    }
    const source='# Care\n\n| Дата | Особь | Событие | Результат | Комментарий |\n| --- | --- | --- | --- | --- |\n';
    vault.files[careJournalPath]=VaultDocument(path:careJournalPath,bytes:vault.parser.encode(source),
      modifiedAt:DateTime(2026,12,24),contentHash:'journal-hash');
    final credential=CredentialStore();
    final sync=_RecordingSync(vault);
    final session=SessionController(credentials:credential,vault:vault,sync:sync,
      settings:SettingsController(credential,vault),reports:ReportController(vault))
      ..activeProfileId=localWorkspaceId;
    await tester.binding.setSurfaceSize(const Size(320,800));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(ProviderScope(overrides:[
      vaultControllerProvider.overrideWith((ref)=>vault),
      syncControllerProvider.overrideWith((ref)=>sync),
      sessionControllerProvider.overrideWith((ref)=>session),
    ],child:MaterialApp(home:Consumer(builder:(context,ref,_)=>Scaffold(
      body:FilledButton(onPressed:()=>showBatchCare(context,ref,notes),child:const Text('Групповой уход')),
    )))));
    Future<void> select() async {
      await tester.tap(find.text('Групповой уход').first);
      await tester.pumpAndSettle();
      expect(tester.widgetList<CheckboxListTile>(find.byType(CheckboxListTile)).every((tile)=>tile.value!=true),isTrue);
      final save=find.widgetWithText(FilledButton,'Записать уход');
      expect(tester.widget<FilledButton>(save).onPressed,isNull);
      await tester.tap(find.widgetWithText(CheckboxListTile,'A'));
      await tester.pumpAndSettle();
      final dropdown=find.byType(DropdownButtonFormField<String>);
      await tester.ensureVisible(dropdown);await tester.tap(dropdown);await tester.pumpAndSettle();
      await tester.tap(find.text('Корм принят').last);await tester.pumpAndSettle();
      await tester.ensureVisible(save);
      expect(tester.widget<FilledButton>(save).onPressed,isNotNull);
    }
    await select();
    await tester.tap(find.text('Записать уход'));
    await tester.pumpAndSettle();
    expect(sync.writes.keys,[careJournalPath]);
    expect(readCareJournal(sync.writes[careJournalPath]!).single.path,notes.first.document.path);
    sync.writes.clear();
    await select();
    session.activeProfileId='another-profile';
    await tester.tap(find.text('Записать уход'));await tester.pumpAndSettle();
    expect(sync.writes,isEmpty);
    expect(tester.takeException(),isNull);
  });
}
