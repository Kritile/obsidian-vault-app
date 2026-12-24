import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:pavel_vault/src/features/quick_capture/capture_bridge.dart';
import 'package:pavel_vault/src/features/quick_capture/capture_routes.dart';
import 'package:pavel_vault/src/app/app_shell.dart';
import 'package:pavel_vault/src/app/pavel_vault_app.dart';
import 'package:pavel_vault/src/app/providers.dart';
import 'package:pavel_vault/src/app/report_controller.dart';
import 'package:pavel_vault/src/app/session_controller.dart';
import 'package:pavel_vault/src/app/settings_controller.dart';
import 'package:pavel_vault/src/app/sync_controller.dart';
import 'package:pavel_vault/src/app/vault_controller.dart';
import 'package:pavel_vault/src/core/crypto/credential_store.dart';
import 'package:pavel_vault/src/features/settings/connect_screen.dart';
import 'package:pavel_vault/src/features/sync/sync_screen.dart';

class LocalSession extends SessionController {
  LocalSession(VaultController vault, CredentialStore credentials, SettingsController settings, SyncController sync)
      : super(credentials:credentials,vault:vault,sync:sync,settings:settings,reports:ReportController(vault));
  String? enteredPin;
  @override
  Future<void> startLocalWorkspace({required String pin,bool syncCurrent=true}) async {
    enteredPin=pin;
    activeProfileId=localWorkspaceId;
    notifyListeners();
  }
}

void main() {
  setUpAll(() => initializeDateFormatting('ru'));
  testWidgets('first-run local workspace can start without WebDAV credentials', (tester) async {
    final vault=VaultController();
    final credentials=CredentialStore();
    final settings=SettingsController(credentials,vault);
    final sync=SyncController(vault);
    final session=LocalSession(vault,credentials,settings,sync);
    await tester.binding.setSurfaceSize(const Size(400,900));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(ProviderScope(overrides:[
      sessionControllerProvider.overrideWith((ref)=>session),
    ], child:const MaterialApp(home:ConnectScreen())));
    await tester.pump();
    final pin=find.byWidgetPredicate((w)=>w is TextField && w.decoration?.labelText=='PIN приложения');
    await tester.ensureVisible(pin);
    await tester.enterText(pin,'1234');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    await tester.ensureVisible(find.text('Работать локально'));
    await tester.tap(find.text('Работать локально'));
    await tester.pump();
    expect(session.enteredPin,'1234');
    expect(session.webDavProfiles,isEmpty);
  });

  testWidgets('existing local workspace opens the app shell', (tester) async {
    final vault=VaultController();
    final credentials=CredentialStore();
    final settings=SettingsController(credentials,vault);
    final sync=SyncController(vault);
    final session=LocalSession(vault,credentials,settings,sync)
      ..initialized=true
      ..activeProfileId=localWorkspaceId;
    await tester.pumpWidget(ProviderScope(overrides:[
      vaultControllerProvider.overrideWith((ref)=>vault),
      settingsControllerProvider.overrideWith((ref)=>settings),
      syncControllerProvider.overrideWith((ref)=>sync),
      sessionControllerProvider.overrideWith((ref)=>session),
    ],child:const PavelVaultApp()));
    await tester.pump();
    expect(find.byType(AppShell),findsOneWidget);
    expect(find.byType(ConnectScreen),findsNothing);
  });

  testWidgets('standalone sync screen explains that WebDAV is disabled', (tester) async {
    final vault=VaultController();
    final credentials=CredentialStore();
    final settings=SettingsController(credentials,vault);
    final sync=SyncController(vault);
    final session=LocalSession(vault,credentials,settings,sync)
      ..initialized=true
      ..activeProfileId=localWorkspaceId;
    await tester.pumpWidget(ProviderScope(overrides:[
      sessionControllerProvider.overrideWith((ref)=>session),
      syncControllerProvider.overrideWith((ref)=>sync),
    ],child:const MaterialApp(home:SyncScreen())));
    await tester.pump();
    expect(find.text('Локальное хранилище'),findsOneWidget);
    expect(find.text('Синхронизировать'),findsNothing);
  });

  testWidgets('local shortcuts work, and QR for another vault asks before looking locally', (tester) async {
    final vault=VaultController();
    final credentials=CredentialStore();
    final sync=SyncController(vault);
    final settings=SettingsController(credentials,vault);
    final session=LocalSession(vault,credentials,settings,sync)
      ..initialized=true
      ..activeProfileId=localWorkspaceId;
    await tester.pumpWidget(ProviderScope(overrides:[
      vaultControllerProvider.overrideWith((ref)=>vault),
      sessionControllerProvider.overrideWith((ref)=>session),
      syncControllerProvider.overrideWith((ref)=>sync),
    ],child:MaterialApp(home:Consumer(builder:(context,ref,_)=>Scaffold(
      body:Column(children:[
        TextButton(onPressed:()=>showQuickActions(context,ref,QuickCaptureBridge()),child:const Text('Quick')),
        TextButton(onPressed:()=>openCollectionQr(context,ref,'obsidian://open?vault=other&file=Test'),child:const Text('Scan')),
      ]),
    )))));
    await tester.tap(find.text('Quick'));
    await tester.pumpAndSettle();
    expect(find.text('Быстрая заметка'),findsOneWidget);
    Navigator.of(tester.element(find.text('Быстрая заметка'))).pop();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Scan'));
    await tester.pumpAndSettle();
    expect(find.text('Другое имя хранилища'),findsOneWidget);
    expect(find.textContaining('Локальное хранилище'),findsOneWidget);
    await tester.tap(find.text('Отмена'));
    await tester.pumpAndSettle();
    expect(tester.takeException(),isNull);
  });
}
