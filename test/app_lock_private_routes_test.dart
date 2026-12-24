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

class _Session extends SessionController{
  _Session(VaultController vault,CredentialStore store,SettingsController settings,SyncController sync):
    super(credentials:store,vault:vault,sync:sync,settings:settings,reports:ReportController(vault));
  @override
  Future<bool> unlock({String? pin})async{
    if(pin!='1234')return false;
    markUnlocked();return true;
  }
}
class _Sync extends SyncController{
  _Sync(super.vault);
  void showPrivateProgress(bool show){
    progress=show?const SyncProgress(message:'Private filename',completed:1,total:2):null;
    operationNotice=show?'Private notice':null;notifyListeners();
  }
}

void main(){
  setUpAll(()=>initializeDateFormatting('ru'));
  testWidgets('cold locked start mounts only PIN surface, not private app shell',(tester)async{
    final vault=VaultController(),store=CredentialStore();
    final settings=SettingsController(store,vault),sync=_Sync(vault);
    final session=_Session(vault,store,settings,sync)..initialized=true..activeProfileId=localWorkspaceId..locked=true;
    sync.showPrivateProgress(true);
    await tester.pumpWidget(ProviderScope(overrides:[
      vaultControllerProvider.overrideWith((ref)=>vault),
      settingsControllerProvider.overrideWith((ref)=>settings),
      syncControllerProvider.overrideWith((ref)=>sync),
      sessionControllerProvider.overrideWith((ref)=>session),
    ],child:const PavelVaultApp()));
    await tester.pumpAndSettle();
    expect(find.byType(AppLockScreen),findsOneWidget);
    expect(find.byType(AppShell,skipOffstage:false),findsNothing);
    expect(find.text('Private filename'),findsNothing);
    sync.showPrivateProgress(false);await tester.pump();
    await tester.enterText(find.byType(TextField),'1234');
    await tester.tap(find.text('Разблокировать'));await tester.pumpAndSettle();
    expect(find.byType(AppShell),findsOneWidget);
    expect(tester.takeException(),isNull);
  });
  testWidgets('PIN covers pushed private routes and sync messages without losing the draft',(tester)async{
    final vault=VaultController(),store=CredentialStore();
    final settings=SettingsController(store,vault),sync=_Sync(vault);
    final session=_Session(vault,store,settings,sync)..initialized=true..activeProfileId=localWorkspaceId;
    final draft=TextEditingController();addTearDown(draft.dispose);
    await tester.pumpWidget(ProviderScope(overrides:[
      vaultControllerProvider.overrideWith((ref)=>vault),
      settingsControllerProvider.overrideWith((ref)=>settings),
      syncControllerProvider.overrideWith((ref)=>sync),
      sessionControllerProvider.overrideWith((ref)=>session),
    ],child:const PavelVaultApp()));
    await tester.pump();
    final nav=Navigator.of(tester.element(find.byType(AppShell)));
    unawaited(nav.push<void>(MaterialPageRoute(builder:(_)=>Scaffold(body:Column(children:[
      const Text('Private note'),TextField(controller:draft),
    ])))));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField),'Unsaved draft');
    await tester.testTextInput.receiveAction(TextInputAction.done);await tester.pump();
    sync.showPrivateProgress(true);await tester.pump();
    session.lock();await tester.pumpAndSettle();
    expect(find.byType(AppLockScreen),findsOneWidget);
    expect(find.text('Private note'),findsNothing);
    expect(find.text('Private filename'),findsNothing);
    expect(find.text('Private notice'),findsNothing);
    expect(find.byType(SyncProgressOverlay),findsNothing);
    await tester.binding.handlePopRoute();await tester.pumpAndSettle();
    expect(find.byType(AppLockScreen),findsOneWidget);
    sync.showPrivateProgress(false);await tester.pump();
    await tester.enterText(find.byType(TextField),'1234');
    await tester.tap(find.text('Разблокировать'));await tester.pumpAndSettle();
    expect(session.locked,isFalse);
    expect(find.text('Private note'),findsOneWidget);
    expect(find.text('Unsaved draft'),findsOneWidget);
    expect(tester.takeException(),isNull);
  });
}
