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
import 'package:pavel_vault/src/features/settings/connect_screen.dart';

void main() {
  testWidgets('explicit import fills only safe connection metadata, clears old password, preserves PIN and never connects', (tester) async {
    final vault=VaultController();
    final credential=CredentialStore();
    final sync=SyncController(vault);
    final settings=SettingsController(credential,vault);
    final session=SessionController(credentials:credential,vault:vault,sync:sync,settings:settings,reports:ReportController(vault));
    var clipboard='{"version":1,"base_url":"https://cloud.example.test/My%20Vault/","username":"user@example.test","offline_mode":"hybrid"}';
    await tester.binding.setSurfaceSize(const Size(400,900));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(ProviderScope(overrides:[
      sessionControllerProvider.overrideWith((ref)=>session),
    ],child:MaterialApp(home:ConnectScreen(readTemplate:() async=>clipboard))));
    Finder field(String label)=>find.byWidgetPredicate((w)=>w is TextField && w.decoration?.labelText==label);
    await tester.enterText(field('WebDAV URL'),'https://old.example.test/');
    await tester.enterText(field('Логин'),'old');
    await tester.enterText(field('Пароль WebDAV'),'old-secret');
    await tester.enterText(field('PIN приложения'),'1234');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Вставить настройки (без пароля)'));
    await tester.tap(find.text('Вставить настройки (без пароля)'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(field('WebDAV URL')).controller!.text,'https://cloud.example.test/My%20Vault/');
    expect(tester.widget<TextField>(field('Логин')).controller!.text,'user@example.test');
    expect(tester.widget<TextField>(field('Пароль WebDAV')).controller!.text,isEmpty);
    expect(tester.widget<TextField>(field('PIN приложения')).controller!.text,'1234');
    expect(session.webDavProfiles,isEmpty);
    clipboard='{"version":1,"base_url":"https://other.example.test/","username":"other","password":"do-not-show"}';
    await tester.tap(find.text('Вставить настройки (без пароля)'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(field('Логин')).controller!.text,'user@example.test');
    expect(find.textContaining('Некорректный шаблон'),findsOneWidget);
    expect(find.textContaining('do-not-show'),findsNothing);
    expect(session.webDavProfiles,isEmpty);
    expect(tester.takeException(),isNull);
  });
}
