import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/app/providers.dart';
import 'package:pavel_vault/src/app/report_controller.dart';
import 'package:pavel_vault/src/app/session_controller.dart';
import 'package:pavel_vault/src/app/settings_controller.dart';
import 'package:pavel_vault/src/app/sync_controller.dart';
import 'package:pavel_vault/src/app/vault_controller.dart';
import 'package:pavel_vault/src/core/crypto/credential_store.dart';
import 'package:pavel_vault/src/core/crypto/encrypted_object_store.dart';
import 'package:pavel_vault/src/core/vault/life_hub.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';
import 'package:pavel_vault/src/features/life_hub/collections_hub_screen.dart';

class _FilmVault extends VaultController {
  _FilmVault(){ready=true;store=EncryptedObjectStore();}
  final files=<String,VaultDocument>{};
  void put(String path,String source){
    files[path]=VaultDocument(path:path,bytes:parser.encode(source),modifiedAt:DateTime.now());
    index.rebuild(files.values);notifyListeners();
  }
  @override
  Future<VaultDocument?> read(String path)async=>files[path];
}
class _FilmSync extends SyncController {
  _FilmSync(this.owner):super(owner);
  final _FilmVault owner;
  final writes=<String>[];
  @override
  Future<String> saveNewNoteQueued(String path,String source,{required EncryptedObjectStore expectedStore})async{
    if(!identical(owner.store,expectedStore))throw StateError('Switched');
    writes.add(path);owner.put(path,source);return 'hash';
  }
}
void main(){
  testWidgets('a film action dialog hides the film and cannot write after session lock',(tester)async{
    final vault=_FilmVault(),sync=_FilmSync(vault);
    final credential=CredentialStore();
    final session=SessionController(credentials:credential,vault:vault,sync:sync,
      settings:SettingsController(credential,vault),reports:ReportController(vault))
      ..activeProfileId=localWorkspaceId..initialized=true;
    vault.put('Areas/Фильмы/Private.md',lifeMarkdown({'title':'Synthetic private film','status':'planned'},'Synthetic private film'));
    await tester.pumpWidget(ProviderScope(overrides:[
      vaultControllerProvider.overrideWith((ref)=>vault),
      syncControllerProvider.overrideWith((ref)=>sync),
      sessionControllerProvider.overrideWith((ref)=>session),
    ],child:MaterialApp(home:LifeSectionScreen(section:lifeSections.firstWhere((s)=>s.key=='films')))));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('История просмотров'));await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Записать просмотр'));await tester.pumpAndSettle();
    expect(find.text('Записать'),findsOneWidget);
    session.lock();await tester.pumpAndSettle();
    expect(find.text('Synthetic private film'),findsNothing);
    expect(find.text('Записать'),findsNothing);
    expect(sync.writes,isEmpty);
    expect(tester.takeException(),isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('film workspace shows explicit plans, records watches only after confirmation, and updates history on Fold',(tester)async{
    final vault=_FilmVault(),sync=_FilmSync(vault);
    final credential=CredentialStore();
    final session=SessionController(credentials:credential,vault:vault,sync:sync,
      settings:SettingsController(credential,vault),reports:ReportController(vault))
      ..activeProfileId=localWorkspaceId..initialized=true;
    final now=DateTime.now(),past=lifeDay(now.subtract(const Duration(days:3)));
    const queue='Areas/Фильмы/Queue.md',old='Areas/Фильмы/Old.md',unknown='Areas/Фильмы/Unknown.md',rewatch='Areas/Фильмы/Rewatch.md';
    vault.put(queue,lifeMarkdown({'title':'Queue film','status':'planned'},'Queue film'));
    vault.put(old,lifeMarkdown({'title':'Previously watched','status':'watched','date_watched':past},'Previously watched'));
    vault.put(unknown,lifeMarkdown({'title':'Unknown film'},'Unknown film'));
    vault.put(rewatch,lifeMarkdown({'title':'Rewatch film','date_watched':past},'Rewatch film'));
    vault.put('$actionJournalFolder/plan.md',lifeMarkdown({
      'type':'vault-action','section':'films','target_path':rewatch,'target_title':'Rewatch film',
      'action':'В планах','day':lifeDay(now),'occurred_at':lifeLocalTime(now),'created':now.toUtc().toIso8601String(),
    },'В планах'));
    await tester.binding.setSurfaceSize(const Size(240,800));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(ProviderScope(overrides:[
      vaultControllerProvider.overrideWith((ref)=>vault),
      syncControllerProvider.overrideWith((ref)=>sync),
      sessionControllerProvider.overrideWith((ref)=>session),
    ],child:MaterialApp(home:LifeSectionScreen(section:lifeSections.firstWhere((s)=>s.key=='films')))));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('История просмотров'));await tester.pumpAndSettle();
    expect(find.text('К просмотру: 2'),findsOneWidget);
    expect(find.text('Queue film'),findsOneWidget);
    expect(find.text('Rewatch film'),findsOneWidget);
    expect(find.text('Previously watched'),findsNothing);
    final search=find.widgetWithText(TextField,'Поиск фильма');
    await tester.enterText(search,'Queue');await tester.pumpAndSettle();
    expect(find.text('Queue film'),findsOneWidget);
    expect(find.text('Rewatch film'),findsNothing);
    final record=find.byTooltip('Записать просмотр');
    await tester.ensureVisible(record);await tester.tap(record);await tester.pumpAndSettle();
    expect(find.text('Записать'),findsOneWidget);
    expect(sync.writes,isEmpty);
    await tester.tap(find.text('Отмена'));await tester.pumpAndSettle();
    expect(sync.writes,isEmpty);
    await tester.ensureVisible(record);await tester.tap(record);await tester.pumpAndSettle();
    await tester.tap(find.text('Записать'));await tester.pumpAndSettle();
    expect(sync.writes,hasLength(1));
    expect(find.text('К просмотру: 1'),findsOneWidget);
    expect(find.text('Queue film'),findsNothing);
    await tester.tap(find.text('История'));await tester.pumpAndSettle();
    expect(find.text('Queue film'),findsOneWidget);
    expect(find.textContaining('Последний просмотр:'),findsOneWidget);
    expect(tester.takeException(),isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
