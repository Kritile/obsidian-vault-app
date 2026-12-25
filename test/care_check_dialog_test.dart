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
import 'package:pavel_vault/src/core/vault/care_check_plan.dart';
import 'package:pavel_vault/src/core/vault/life_hub.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';
import 'package:pavel_vault/src/features/life_hub/care_check_dialog.dart';

class _LocalVault extends VaultController {
  final files=<String,VaultDocument>{};
  @override
  Future<VaultDocument?> read(String path) async => files[path];
}
class _RecordingSync extends SyncController {
  _RecordingSync(super.vault);
  final writes=<String,String>{};
  final newPaths=<String>[];
  int unsafeWrites=0;
  String? editedHash;
  EncryptedObjectStore? expectedStoreUsed;
  @override
  Future<void> saveNote(String path,String source) async { unsafeWrites++;writes[path]=source; }
  @override Future<String> saveNewNoteQueued(String path,String source,{required EncryptedObjectStore expectedStore})async{
    newPaths.add(path);expectedStoreUsed=expectedStore;writes[path]=source;return 'new-revision';
  }
  @override Future<String> saveEditedNoteQueued(String path,String source,{required String expectedHash,required EncryptedObjectStore expectedStore})async{
    editedHash=expectedHash;expectedStoreUsed=expectedStore;writes[path]=source;return 'edited-revision';
  }
}

void main() {
  testWidgets('plan saves only canonical note in the same unlocked profile, never a care event', (tester) async {
    final vault=_LocalVault()..ready=true..store=EncryptedObjectStore();
    const target='Areas/Паукообразные/Животные/A.md';
    final doc=VaultDocument(path:target,bytes:vault.parser.encode('---\ntype: specimen\n---\n# A'),
      modifiedAt:DateTime(2026,12,24));
    vault.files[target]=doc;
    final note=vault.parser.parse(doc);
    final section=lifeSections.firstWhere((s)=>s.key=='arachnids');
    final credential=CredentialStore();
    final sync=_RecordingSync(vault);
    final session=SessionController(credentials:credential,vault:vault,sync:sync,
      settings:SettingsController(credential,vault),reports:ReportController(vault))
      ..activeProfileId=localWorkspaceId;
    await tester.pumpWidget(ProviderScope(overrides:[
      vaultControllerProvider.overrideWith((ref)=>vault),
      syncControllerProvider.overrideWith((ref)=>sync),
      sessionControllerProvider.overrideWith((ref)=>session),
    ],child:MaterialApp(home:Consumer(builder:(context,ref,_)=>Scaffold(
      body:FilledButton(onPressed:()=>editCareCheckPlan(context,ref,section,note,'Вода проверена',[]),
        child:const Text('План')),
    )))));
    Future<void> fill() async {
      await tester.tap(find.text('План'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byWidgetPredicate((w)=>w is TextField && w.decoration?.labelText=='Интервал, дней'),'7');
      await tester.enterText(find.byWidgetPredicate((w)=>w is TextField && w.decoration?.labelText=='Первая проверка'),'2026-12-24');
      await tester.pumpAndSettle();
    }
    await fill();
    await tester.tap(find.text('Сохранить план'));
    await tester.pumpAndSettle();
    final expected=await carePlanPath(const CareCheckPlan(section:'arachnids',targetPath:target,
      action:'Вода проверена',intervalDays:7,firstCheck:'2026-12-24'));
    expect(sync.writes.keys,[expected]);
    expect(sync.newPaths,[expected]);
    expect(sync.unsafeWrites,0);
    expect(sync.expectedStoreUsed,same(vault.store));
    expect(sync.writes[expected],contains('care-check-plan'));
    expect(vault.files[target]?.text,doc.text);
    expect(sync.writes.containsKey(careJournalPath),isFalse);
    sync.writes.clear();
    await fill();
    session.activeProfileId='another-profile';
    await tester.tap(find.text('Сохранить план'));
    await tester.pumpAndSettle();
    expect(sync.writes,isEmpty);
    expect(tester.takeException(),isNull);
  });

  testWidgets('existing plan uses exact conditional queued revision when edited',(tester)async{
    final vault=_LocalVault()..ready=true..store=EncryptedObjectStore();
    const target='Areas/Паукообразные/Животные/A.md';
    final doc=VaultDocument(path:target,bytes:vault.parser.encode('---\ntype: specimen\n---\n# A'),
      modifiedAt:DateTime(2026,12,24));
    vault.files[target]=doc;
    final note=vault.parser.parse(doc);
    final section=lifeSections.firstWhere((s)=>s.key=='arachnids');
    const plan=CareCheckPlan(section:'arachnids',targetPath:target,action:'Вода проверена',
      intervalDays:7,firstCheck:'2026-12-24');
    final path=await carePlanPath(plan);
    final planDoc=VaultDocument(path:path,bytes:vault.parser.encode(serializeCareCheckPlan(plan)),
      modifiedAt:DateTime(2026,12,24),contentHash:'exact-base-revision');
    vault.files[path]=planDoc;
    vault.index.rebuild([doc,planDoc]);
    final credential=CredentialStore(),sync=_RecordingSync(vault);
    final session=SessionController(credentials:credential,vault:vault,sync:sync,
      settings:SettingsController(credential,vault),reports:ReportController(vault))
      ..activeProfileId=localWorkspaceId;
    await tester.pumpWidget(ProviderScope(overrides:[
      vaultControllerProvider.overrideWith((ref)=>vault),
      syncControllerProvider.overrideWith((ref)=>sync),
      sessionControllerProvider.overrideWith((ref)=>session),
    ],child:MaterialApp(home:Consumer(builder:(context,ref,_)=>Scaffold(
      body:FilledButton(onPressed:()=>editCareCheckPlan(context,ref,section,note,plan.action,[(vault.parser.parse(planDoc),plan)]),
        child:const Text('Редактировать')),
    )))));
    await tester.tap(find.text('Редактировать'));await tester.pumpAndSettle();
    await tester.enterText(find.byWidgetPredicate((w)=>w is TextField&&w.decoration?.labelText=='Интервал, дней'),'9');
    await tester.tap(find.text('Сохранить план'));await tester.pumpAndSettle();
    expect(sync.unsafeWrites,0);
    expect(sync.editedHash,'exact-base-revision');
    expect(sync.expectedStoreUsed,same(vault.store));
    expect(sync.writes.keys,[path]);
    expect(sync.writes[path],contains('interval_days: 9'));
    expect(tester.takeException(),isNull);
  });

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
