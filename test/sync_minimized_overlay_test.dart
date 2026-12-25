import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:pavel_vault/src/app/app_shell.dart';
import 'package:pavel_vault/src/app/pavel_vault_app.dart';
import 'package:pavel_vault/src/app/providers.dart';
import 'package:pavel_vault/src/app/report_controller.dart';
import 'package:pavel_vault/src/app/session_controller.dart';
import 'package:pavel_vault/src/app/settings_controller.dart';
import 'package:pavel_vault/src/app/sync_controller.dart';
import 'package:pavel_vault/src/app/vault_controller.dart';
import 'package:pavel_vault/src/core/crypto/credential_store.dart';
import 'package:pavel_vault/src/core/sync/sync_models.dart';
import 'package:pavel_vault/src/shared/app_lock_screen.dart';
import 'package:pavel_vault/src/shared/sync_progress_overlay.dart';

class _Sync extends SyncController{
  _Sync(super.vault);
  bool running=false;
  int stopped=0;
  @override bool get fullSyncActive=>running;
  @override void stopFullSync(){stopped++;notifyListeners();}
  void showBackground(){running=false;progress=const SyncProgress(message:'Private upload',completed:0,total:1);notifyListeners();}
  void show(bool value){running=value;progress=value?const SyncProgress(message:'Private file',completed:1,total:4):null;notifyListeners();}
}
class _Session extends SessionController{
  _Session(VaultController vault,CredentialStore store,SettingsController settings,SyncController sync):
    super(credentials:store,vault:vault,sync:sync,settings:settings,reports:ReportController(vault));
  @override Future<bool> unlock({String? pin})async=>false;
}

void main(){
  setUpAll(()=>initializeDateFormatting('ru'));
  testWidgets('point upload does not block navigation or input', (tester) async {
    final vault=VaultController(),store=CredentialStore();
    final settings=SettingsController(store,vault),sync=_Sync(vault);
    final session=_Session(vault,store,settings,sync)..initialized=true..activeProfileId=localWorkspaceId;
    var viewed=0;
    await tester.binding.setSurfaceSize(const Size(240,800));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(ProviderScope(overrides:[
      vaultControllerProvider.overrideWith((ref)=>vault),
      settingsControllerProvider.overrideWith((ref)=>settings),
      syncControllerProvider.overrideWith((ref)=>sync),
      sessionControllerProvider.overrideWith((ref)=>session),
    ],child:const PavelVaultApp()));
    await tester.pumpAndSettle();
    unawaited(Navigator.of(tester.element(find.byType(AppShell))).push<void>(MaterialPageRoute(builder:(_)=>
      Scaffold(body:Center(child:TextButton(onPressed:()=>viewed++,child:const Text('Локальная заметка')))))));
    await tester.pumpAndSettle();
    sync.showBackground();await tester.pump();
    expect(find.byType(SyncProgressOverlay),findsNothing);
    expect(find.text('Private upload'),findsNothing);
    await tester.tap(find.text('Локальная заметка'));expect(viewed,1);
    expect(tester.takeException(),isNull);
  });
  testWidgets('minimized full sync allows local viewing, restores controls, hides on lock and resets for next run',(tester)async{
    final vault=VaultController(),store=CredentialStore();
    final settings=SettingsController(store,vault),sync=_Sync(vault);
    final session=_Session(vault,store,settings,sync)..initialized=true..activeProfileId=localWorkspaceId;
    var viewed=0;
    await tester.binding.setSurfaceSize(const Size(240,800));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(ProviderScope(overrides:[
      vaultControllerProvider.overrideWith((ref)=>vault),
      settingsControllerProvider.overrideWith((ref)=>settings),
      syncControllerProvider.overrideWith((ref)=>sync),
      sessionControllerProvider.overrideWith((ref)=>session),
    ],child:const PavelVaultApp()));
    await tester.pumpAndSettle();
    unawaited(Navigator.of(tester.element(find.byType(AppShell))).push<void>(MaterialPageRoute(builder:(_)=>
      Scaffold(body:Center(child:TextButton(onPressed:()=>viewed++,child:const Text('Локальная заметка')))))));
    await tester.pumpAndSettle();
    sync.show(true);await tester.pumpAndSettle();
    expect(find.byType(SyncProgressOverlay),findsOneWidget);
    await tester.tap(find.text('Свернуть'));await tester.pumpAndSettle();
    expect(find.byType(SyncProgressOverlay),findsNothing);
    expect(find.text('Private file'),findsNothing);
    await tester.tap(find.text('Локальная заметка'));expect(viewed,1);
    expect(find.text('Подробно'),findsOneWidget);
    session.lock();await tester.pumpAndSettle();
    expect(find.byType(AppLockScreen),findsOneWidget);
    expect(find.text('Подробно'),findsNothing);
    session.markUnlocked();await tester.pumpAndSettle();
    await tester.tap(find.text('Подробно'));await tester.pumpAndSettle();
    expect(find.byType(SyncProgressOverlay),findsOneWidget);
    await tester.tap(find.text('Остановить после файла'));expect(sync.stopped,1);
    await tester.tap(find.text('Свернуть'));await tester.pumpAndSettle();
    sync.show(false);await tester.pumpAndSettle();
    expect(find.text('Подробно'),findsNothing);
    sync.show(true);await tester.pumpAndSettle();
    expect(find.byType(SyncProgressOverlay),findsOneWidget);
    expect(tester.takeException(),isNull);
  });
}
