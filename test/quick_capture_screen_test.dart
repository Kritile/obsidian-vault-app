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
import 'package:pavel_vault/src/core/sync/webdav_profile.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';
import 'package:pavel_vault/src/features/quick_capture/capture_routes.dart';

void main() {
  testWidgets('shared note opens editable preview and saves locally offline', (
    tester,
  ) async {
    final fixture = _Fixture();
    await tester.binding.setSurfaceSize(const Size(400, 720));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(fixture.app());
    await tester.tap(find.text('Capture'));
    await tester.pumpAndSettle();

    expect(find.text('Быстрая заметка'), findsOneWidget);
    expect(
      find.widgetWithText(TextFormField, 'Shared subject'),
      findsOneWidget,
    );
    expect(find.widgetWithText(TextFormField, 'External body'), findsOneWidget);
    expect(fixture.vault.files, isEmpty);
    await tester.enterText(
      find.widgetWithText(TextFormField, 'External body'),
      'Edited offline body',
    );
    final submit = find.widgetWithText(FilledButton, 'Сохранить');
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();

    expect(fixture.handled, isTrue);
    final file = fixture.vault.files.values.single;
    expect(file.path.startsWith('Входящие/'), isTrue);
    expect(file.text.contains('Edited offline body'), isTrue);
    expect(file.text.contains('capture_source: "android-share"'), isTrue);
    // Dispose providers before the SyncController's operation-notice timer.
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'locking the session defers capture and removes private draft UI',
    (tester) async {
      final fixture = _Fixture();
      await tester.pumpWidget(fixture.app());
      await tester.tap(find.text('Capture'));
      await tester.pumpAndSettle();
      fixture.session.lock();
      await tester.pumpAndSettle();

      expect(fixture.handled, isFalse);
      expect(find.text('External body'), findsNothing);
      expect(fixture.vault.files, isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}

class _Fixture {
  _Fixture() {
    final credentials = CredentialStore();
    session =
        SessionController(
            credentials: credentials,
            vault: vault,
            sync: sync,
            settings: SettingsController(credentials, vault),
            reports: ReportController(vault),
          )
          ..initialized = true
          ..activeProfileId = 'test'
          ..webDavProfiles = [
            WebDavProfile(
              id: 'test',
              name: 'Test',
              baseUrl: Uri.parse('https://example.test/vault/'),
              username: 'test',
              password: 'test',
            ),
          ];
    // Exercise the real offline save path without generating periodic reports.
    sync.onVaultChanged = null;
  }

  final vault = _MemoryVault();
  late final sync = SyncController(vault);
  late final SessionController session;
  bool? handled;

  Widget app() => ProviderScope(
    overrides: [
      vaultControllerProvider.overrideWith((ref) => vault),
      syncControllerProvider.overrideWith((ref) => sync),
      sessionControllerProvider.overrideWith((ref) => session),
    ],
    child: MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              handled = await showQuickNote(
                context,
                initialTitle: 'Shared subject',
                initialText: 'External body',
                shared: true,
              );
            },
            child: const Text('Capture'),
          ),
        ),
      ),
    ),
  );
}

class _MemoryVault extends VaultController {
  final files = <String, VaultDocument>{};

  @override
  Future<VaultDocument?> read(String path) async => files[path];

  @override
  Future<void> saveLocal(String path, String source) async {
    files[path] = VaultDocument(
      path: path,
      bytes: parser.encode(source),
      modifiedAt: DateTime(2026, 12, 23),
    );
  }
}
