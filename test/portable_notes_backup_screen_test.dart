import 'dart:io';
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
import 'package:pavel_vault/src/features/settings/settings_screen.dart';

void main() {
  testWidgets('portable notes export requires explicit plain ZIP consent', (tester) async {
    final vault = VaultController();
    final root = await tester.runAsync(() async {
      final directory = await Directory.systemTemp.createTemp('vellum-backup-ui-');
      await vault.initializeStoreForTesting(EncryptedObjectStore(rootDirectory: directory));
      await vault.saveLocal('Note.md', '# Test');
      return directory;
    });
    addTearDown(() => root!.delete(recursive: true));
    final credential = CredentialStore();
    final settings = SettingsController(credential, vault);
    final sync = SyncController(vault);
    final session = SessionController(credentials: credential, vault: vault,
        sync: sync, settings: settings, reports: ReportController(vault));
    await tester.binding.setSurfaceSize(const Size(400, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(ProviderScope(overrides: [
      vaultControllerProvider.overrideWith((ref) => vault),
      settingsControllerProvider.overrideWith((ref) => settings),
      syncControllerProvider.overrideWith((ref) => sync),
      sessionControllerProvider.overrideWith((ref) => session),
    ], child: const MaterialApp(home: SettingsScreen())));
    await tester.pump();
    await tester.scrollUntilVisible(find.text('Экспорт локальных заметок'), 200,
      scrollable: find.byType(Scrollable).first);
    await tester.tap(find.text('Экспорт локальных заметок'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('ZIP без шифрования'), findsOneWidget);
    expect(find.textContaining('вложения'), findsWidgets);
    await tester.tap(find.text('Отмена'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('ZIP без шифрования'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
