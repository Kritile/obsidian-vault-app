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
import 'package:pavel_vault/src/core/cache/storage_models.dart';
import 'package:pavel_vault/src/core/crypto/encrypted_object_store.dart';
import 'package:pavel_vault/src/core/sync/attachment_policy.dart';
import 'package:pavel_vault/src/core/sync/webdav_profile.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';
import 'package:pavel_vault/src/core/vault/encrypted_cached_repository.dart';
import 'package:pavel_vault/src/features/settings/settings_screen.dart';

class _LocalPolicySync extends SyncController {
  _LocalPolicySync(super.vault);
  int changes = 0;
  @override
  Future<AttachmentPolicy> readAttachmentPolicy() async =>
    const AttachmentPolicy(mode:AttachmentOfflineMode.onDemand);
  @override
  Future<void> setAttachmentPolicy(AttachmentPolicy policy) async { changes++; }
}

class _Catalogue extends EncryptedCachedRepository {
  _Catalogue(super.store,this.items);
  final List<VaultFileMetadata> items;
  @override
  Future<List<VaultFileMetadata>> listMetadata() async => items;
}

class _UsageSettings extends SettingsController {
  _UsageSettings(super.credentials, super.vault);
  @override
  Future<StorageUsage> storageUsage() async => const StorageUsage(currentVaultBytes:0,inactiveVaultBytes:0,imageBytes:0);
}

void main() {
  testWidgets('offline settings preview cloud download volume without saving or connecting', (tester) async {
    final vault = VaultController();
    final root = await tester.runAsync(() async {
      final directory = await Directory.systemTemp.createTemp('vellum-offline-plan-');
      await vault.initializeStoreForTesting(EncryptedObjectStore(rootDirectory:directory));
      await vault.cache.rememberRemoteOnly(const VaultFileMetadata(path:'Books/a.pdf',
          contentHash:null,size:1024*1024,remoteOnly:true));
      await vault.cache.rememberRemoteOnly(const VaultFileMetadata(path:'Images/b.png',
          contentHash:null,size:null,remoteOnly:true));
      await vault.refreshIndex();
      final metadata=await vault.cache.listMetadata();
      vault.cache=_Catalogue(vault.store,metadata);
      return directory;
    });
    addTearDown(()=>root!.delete(recursive:true));
    final credential=CredentialStore();
    final settings=_UsageSettings(credential,vault);
    final sync=_LocalPolicySync(vault);
    final profile=WebDavProfile(id:'profile-test',name:'Test',
      baseUrl:Uri.parse('https://example.invalid'),username:'test',password:'test');
    sync.activeProfile=profile;
    final session=SessionController(credentials:credential,vault:vault,sync:sync,
      settings:settings,reports:ReportController(vault))
      ..activeProfileId=profile.id..webDavProfiles=[profile];
    await tester.binding.setSurfaceSize(const Size(400,900));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(ProviderScope(overrides:[
      vaultControllerProvider.overrideWith((ref)=>vault),
      settingsControllerProvider.overrideWith((ref)=>settings),
      syncControllerProvider.overrideWith((ref)=>sync),
      sessionControllerProvider.overrideWith((ref)=>session),
    ], child:const MaterialApp(home:SettingsScreen())));
    await tester.pump(); await tester.pump(const Duration(milliseconds: 350));
    await tester.scrollUntilVisible(find.text('Офлайн-доступ'),200,scrollable:find.byType(Scrollable).first);
    await tester.tap(find.text('Офлайн-доступ'));
    await tester.pump(); await tester.pump(const Duration(milliseconds: 350));
    expect(find.textContaining('Выбрано к загрузке: 0'),findsOneWidget);
    final dialog=find.byType(AlertDialog);
    final dropdown=find.descendant(of:dialog,matching:find.byType(DropdownButtonFormField<AttachmentOfflineMode>));
    await tester.tap(dropdown);
    await tester.pump(); await tester.pump(const Duration(milliseconds: 350));
    await tester.tap(find.text('Все вложения офлайн').last);
    await tester.pump(); await tester.pump(const Duration(milliseconds: 350));
    expect(find.textContaining('Выбрано к загрузке: 2'),findsOneWidget);
    expect(find.textContaining('1.0 МБ'),findsOneWidget);
    expect(find.textContaining('Без известного размера: 1'),findsOneWidget);
    expect(sync.changes,0);
    await tester.tap(find.text('Отмена'));
    await tester.pump(); await tester.pump(const Duration(milliseconds: 350));
    expect(sync.changes,0);
    expect(tester.takeException(),isNull);
  });
}
