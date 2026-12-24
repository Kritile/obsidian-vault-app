import 'dart:async';
import 'dart:io';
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
Future<int?> probe(WatchBridgeServer server)async{
  final client=HttpClient()..connectionTimeout=const Duration(seconds:3);
  try{
    final req=await client.postUrl(server.uri);
    req.headers.contentType=ContentType.json;req.write('{}');
    final response=await req.close().timeout(const Duration(seconds:3));await response.drain<void>().timeout(const Duration(seconds:3));return response.statusCode;
  } on SocketException {return null;}
  finally{client.close(force:true);}
}

void main(){
  testWidgets('covered Watch bridge screen refuses requests and stays stopped when reopened',(tester)async{
    final vault=VaultController()..ready=true..store=_Store();
    final credentials=CredentialStore(),sync=SyncController(vault);
    final settings=SettingsController(credentials,vault);
    final session=SessionController(credentials:credentials,vault:vault,sync:sync,settings:settings,reports:ReportController(vault))
      ..initialized=true..activeProfileId=localWorkspaceId;
    final started=Completer<WatchBridgeServer>();
    await tester.pumpWidget(ProviderScope(overrides:[
      vaultControllerProvider.overrideWith((ref)=>vault),
      syncControllerProvider.overrideWith((ref)=>sync),
      settingsControllerProvider.overrideWith((ref)=>settings),
      sessionControllerProvider.overrideWith((ref)=>session),
    ],child:MaterialApp(home:WatchBridgeScreen(androidAvailable:true,
      startServer:({required backend,required token})async{
        final server=await WatchBridgeServer.start(backend:backend,token:token,port:0);
        started.complete(server);return server;
      }))));
    await tester.pumpAndSettle();
    final server=await tester.runAsync(()async{
      await tester.tap(find.text('Запустить'));
      return started.future.timeout(const Duration(seconds:5));
    });
    expect(server,isNotNull);
    addTearDown(()async{try{await server!.close();}catch(_){}});
    await tester.pumpAndSettle();
    expect(await tester.runAsync(()=>probe(server!)),401);
    final navigator=Navigator.of(tester.element(find.byType(WatchBridgeScreen)));
    unawaited(navigator.push<void>(MaterialPageRoute(builder:(_)=>const Scaffold(body:Text('Другой экран')))));
    await tester.pumpAndSettle();
    final result=await tester.runAsync(()=>probe(server!));
    expect(result==null||result==503,isTrue,reason:'hidden bridge must not accept even an unauthenticated request');
    navigator.pop();await tester.pumpAndSettle();
    expect(find.text('Локальное подключение остановлено'),findsOneWidget);
    expect(tester.takeException(),isNull);
  });
}
