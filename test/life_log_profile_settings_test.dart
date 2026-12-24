import 'dart:async';
import 'dart:convert';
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
import 'package:pavel_vault/src/features/life_hub/life_log_screen.dart';

class _LogStore extends EncryptedObjectStore {
  _LogStore(this.limit,{this.gate,this.compact=false,this.writeGate});
  final Completer<void>? writeGate;
  final writeStarted=Completer<void>();
  final int limit;
  final bool compact;
  final Completer<void>? gate;
  final started=Completer<void>();
  final writes=<String>[];
  @override
  Future<Uint8List?> read(String key) async {
    if (!started.isCompleted) started.complete();
    await gate?.future;
    return Uint8List.fromList(utf8.encode(jsonEncode({'limit':limit,'exclude':[],'compact':compact})));
  }
  @override
  Future<void> write(String key,Uint8List clearBytes) async {if(!writeStarted.isCompleted)writeStarted.complete();await writeGate?.future;writes.add(utf8.decode(clearBytes));}
}
class _Vault extends VaultController {
  void changeStore(EncryptedObjectStore value) {
    store=value;
    ready=true;
    notifyListeners();
  }
}
class _Harness {
  _Harness(_LogStore old) {
    vault.changeStore(old);
    sync=SyncController(vault);
    settings=SettingsController(credential,vault);
    session=SessionController(credentials:credential,vault:vault,sync:sync,
      settings:settings,reports:ReportController(vault))..activeProfileId='old';
  }
  final vault=_Vault();
  final credential=CredentialStore();
  late final SyncController sync;
  late final SettingsController settings;
  late final SessionController session;
  void change(_LogStore store) {session.activeProfileId='new';vault.changeStore(store);}
  Widget app()=>ProviderScope(overrides:[
    vaultControllerProvider.overrideWith((ref)=>vault),
    settingsControllerProvider.overrideWith((ref)=>settings),
    syncControllerProvider.overrideWith((ref)=>sync),
    sessionControllerProvider.overrideWith((ref)=>session),
  ],child:const MaterialApp(home:LifeLogScreen()));
}

void main() {
  testWidgets('life log settings retain draft on failed save and block density during pending write',(tester)async{
    final old=_LogStore(30,writeGate:Completer<void>()),h=_Harness(old);
    await tester.pumpWidget(h.app());await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Исключения и настройки'));await tester.pumpAndSettle();
    final field=find.byWidgetPredicate((w)=>w is TextField&&w.decoration?.labelText=='Исключения');
    await tester.enterText(field,'Areas/Private');
    await tester.tap(find.text('Сохранить'));await tester.pump();
    expect(old.writeStarted.isCompleted,isTrue);
    expect(tester.widget<IconButton>(find.byWidgetPredicate((w)=>w is IconButton&&w.tooltip=='Компактный журнал',skipOffstage:false)).onPressed,isNull);
    old.writeGate!.completeError(StateError('write failed'));
    await tester.pumpAndSettle();
    expect(find.text('Настройки лога'),findsOneWidget);
    expect(tester.widget<TextField>(field).controller!.text,'Areas/Private');
    expect(find.textContaining('Не удалось сохранить'),findsOneWidget);
    expect(old.writes,isEmpty);
    await tester.tap(find.text('Отмена'));await tester.pumpAndSettle();
    expect(tester.takeException(),isNull);
  });


  testWidgets('compact log density is stored only for current workspace and restored on switch',(tester)async{
    final old=_LogStore(30,compact:true),fresh=_LogStore(20,compact:false);
    final h=_Harness(old);
    await tester.pumpWidget(h.app());await tester.pumpAndSettle();
    expect(find.byTooltip('Развёрнутый журнал'),findsOneWidget);
    await tester.tap(find.byTooltip('Развёрнутый журнал'));await tester.pumpAndSettle();
    expect(find.byTooltip('Компактный журнал'),findsOneWidget);
    expect(jsonDecode(old.writes.single)['compact'],false);
    expect(fresh.writes,isEmpty);
    h.change(fresh);await tester.pumpAndSettle();
    expect(find.byTooltip('Компактный журнал'),findsOneWidget);
    await tester.tap(find.byTooltip('Компактный журнал'));await tester.pumpAndSettle();
    expect(jsonDecode(fresh.writes.single)['compact'],true);
    expect(old.writes.length,1);
    expect(tester.takeException(),isNull);
  });

  testWidgets('late log preference load cannot overwrite newly selected profile settings', (tester) async {
    final old=_LogStore(100,gate:Completer<void>()),fresh=_LogStore(20);
    final h=_Harness(old);
    await tester.pumpWidget(h.app());
    await tester.pump();
    expect(old.started.isCompleted,isTrue);
    h.change(fresh);
    await tester.pumpAndSettle();
    old.gate!.complete();
    await tester.pumpAndSettle();
    expect(find.byWidgetPredicate((w)=>w is DropdownButton<int> && w.value==20),findsOneWidget);
  });

  testWidgets('log settings dialog opened in old profile does not write into a new profile', (tester) async {
    final old=_LogStore(30),fresh=_LogStore(20);
    final h=_Harness(old);
    await tester.pumpWidget(h.app());
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Исключения и настройки'));
    await tester.pumpAndSettle();
    final field=find.byWidgetPredicate((w)=>w is TextField && w.decoration?.labelText=='Исключения');
    await tester.enterText(field,'Areas/Private');
    h.change(fresh);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Сохранить'));
    await tester.pumpAndSettle();
    expect(old.writes,isEmpty);
    expect(fresh.writes,isEmpty);
    expect(tester.takeException(),isNull);
  });
}
