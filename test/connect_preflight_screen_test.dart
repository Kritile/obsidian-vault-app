import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/app/providers.dart';
import 'package:pavel_vault/src/app/pavel_vault_app.dart';
import 'package:pavel_vault/src/shared/app_lock_screen.dart';
import 'package:pavel_vault/src/app/report_controller.dart';
import 'package:pavel_vault/src/app/session_controller.dart';
import 'package:pavel_vault/src/app/settings_controller.dart';
import 'package:pavel_vault/src/app/sync_controller.dart';
import 'package:pavel_vault/src/app/vault_controller.dart';
import 'package:pavel_vault/src/core/crypto/credential_store.dart';
import 'package:pavel_vault/src/features/settings/connect_screen.dart';

void main() {
  testWidgets('connection form has safe area, a separate probe and explicit password visibility', (tester) async {
    final vault = VaultController();
    final credential = CredentialStore();
    final session = SessionController(credentials: credential, vault: vault,
        sync: SyncController(vault), settings: SettingsController(credential, vault),
        reports: ReportController(vault));
    await tester.binding.setSurfaceSize(const Size(400, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(ProviderScope(overrides: [
      sessionControllerProvider.overrideWith((ref) => session),
    ], child: const MaterialApp(home: ConnectScreen())));
    await tester.pump();
    expect(find.byType(SafeArea), findsWidgets);
    final field = find.byWidgetPredicate((widget) => widget is TextField &&
      widget.decoration?.labelText == 'Пароль WebDAV');
    expect(tester.widget<TextField>(field).obscureText, isTrue);
    await tester.ensureVisible(find.byTooltip('Показать пароль'));
    await tester.tap(find.byTooltip('Показать пароль'));
    await tester.pump();
    expect(tester.widget<TextField>(field).obscureText, isFalse);
    await tester.tap(find.byTooltip('Скрыть пароль'));
    await tester.pump();
    expect(tester.widget<TextField>(field).obscureText, isTrue);
    await tester.ensureVisible(find.text('Проверить сервер'));
    await tester.tap(find.text('Проверить сервер'));
    await tester.pump();
    expect(find.text('Укажи корректный URL WebDAV без логина, пароля, параметров и #фрагмента'), findsOneWidget);
    expect(session.busy, isFalse);
    expect(session.webDavProfiles, isEmpty);
  });

  testWidgets('existing PIN remains required when no WebDAV profile exists', (tester) async {
    final vault = VaultController();
    final credential = CredentialStore();
    final settings = SettingsController(credential, vault);
    final sync = SyncController(vault);
    final session = SessionController(credentials: credential, vault: vault,
        sync: sync, settings: settings, reports: ReportController(vault))
      ..initialized = true
      ..locked = true;
    await tester.pumpWidget(ProviderScope(overrides: [
      vaultControllerProvider.overrideWith((ref) => vault),
      settingsControllerProvider.overrideWith((ref) => settings),
      syncControllerProvider.overrideWith((ref) => sync),
      sessionControllerProvider.overrideWith((ref) => session),
    ], child: const PavelVaultApp()));
    await tester.pump();
    expect(find.byType(AppLockScreen), findsOneWidget);
    expect(find.byType(ConnectScreen), findsNothing);
  });
}
