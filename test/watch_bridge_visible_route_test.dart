import 'dart:async';
import 'dart:typed_data';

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
import 'package:pavel_vault/src/core/watch/watch_bridge_server.dart';
import 'package:pavel_vault/src/features/watch/watch_bridge_screen.dart';

class _Store extends EncryptedObjectStore{
  final values=<String,Uint8List>{};
  @override Future<Uint8List?> read(String key)async=>values[key];
  @override Future<void> write(String key,Uint8List bytes)async{values[key]=Uint8List.fromList(bytes);}
  @override Future<void> remove(String key)async{values.remove(key);}
}

void main(){
  testWidgets('covered Watch bridge screen revokes the exact backend capability during startup',(tester)async{
    final vault=VaultController()..ready=true..store=_Store();
    final credentials=CredentialStore(),sync=SyncController(vault);
    final settings=SettingsController(credentials,vault);
    final session=SessionController(credentials:credentials,vault:vault,sync:sync,settings:settings,reports:ReportController(vault))
      ..initialized=true..activeProfileId=localWorkspaceId;
    final gate=Completer<WatchBridgeServer>();
    WatchBridgeBackend? captured;
    await tester.pumpWidget(ProviderScope(overrides:[
      vaultControllerProvider.overrideWith((ref)=>vault),
      syncControllerProvider.overrideWith((ref)=>sync),
      settingsControllerProvider.overrideWith((ref)=>settings),
      sessionControllerProvider.overrideWith((ref)=>session),
    ],child:MaterialApp(home:WatchBridgeScreen(androidAvailable:true,
      startServer:({required backend,required token})async{
        captured=backend;return gate.future;
      }))));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Запустить'));await tester.pumpAndSettle();
    expect(captured,isNotNull);
    expect(captured!.available,isTrue);
    final navigator=Navigator.of(tester.element(find.byType(WatchBridgeScreen)));
    unawaited(navigator.push<void>(MaterialPageRoute(builder:(_)=>const Scaffold(body:Text('Другой экран')))));
    await tester.pumpAndSettle();
    // Complete the test starter so no pending I/O or timer can outlive the route.
    final availableWhileCovered=captured!.available;
    gate.completeError(StateError('fixture ends startup'));
    await tester.pumpAndSettle();
    expect(availableWhileCovered,isFalse);
    navigator.pop();await tester.pumpAndSettle();
    expect(find.text('Локальное подключение остановлено'),findsOneWidget);
    expect(find.textContaining('Не удалось запустить'),findsNothing);
    expect(tester.takeException(),isNull);
  });
}
