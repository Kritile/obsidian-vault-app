import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../core/cache/storage_models.dart';
import '../core/crypto/credential_store.dart';
import '../core/crypto/encrypted_object_store.dart';
import '../core/vault/cache_clear_safety.dart';
import '../core/vault/encrypted_cached_repository.dart';
import '../core/sync/webdav_profile.dart';
import 'vault_controller.dart';
import 'task_controller.dart';

class SettingsController extends ChangeNotifier {
  SettingsController(this._credentials, this._vault, [this._tasks]);

  final CredentialStore _credentials;
  final VaultController _vault;
  final TaskController? _tasks;
  List<WebDavProfile> _profiles = const [];
  String? _activeProfileId;

  int imageCacheLimitBytes = 250 * 1024 * 1024;
  String attachmentFolder = 'Attachments';
  MotionPreference motionPreference = MotionPreference.expressive;
  AppThemePreference appTheme=AppThemePreference.system;
  AppAccentPreference appAccent=AppAccentPreference.original;
  Future<void> _appearanceTail=Future.value();
  bool initialized = false;
  bool taskNotificationsEnabled = true;
  int taskReminderHour = 9;
  static const _privacyChannel=MethodChannel('dev.pavelvault/privacy');
  bool? screenPrivacy;
  bool screenPrivacyBusy=false;
  String? screenPrivacyError;

  Future<void> initialize() async {
    imageCacheLimitBytes = await _credentials.readImageCacheLimit();
    attachmentFolder = await _credentials.readAttachmentFolder();
    motionPreference = await _credentials.readMotionPreference();
    appTheme=await _credentials.readAppTheme();
    appAccent=await _credentials.readAppAccent();
    taskNotificationsEnabled =
        await _credentials.readTaskNotificationsEnabled();
    taskReminderHour = await _credentials.readTaskReminderHour();
    if(!kIsWeb&&defaultTargetPlatform==TargetPlatform.android){
      try{screenPrivacy=await _privacyChannel.invokeMethod<bool>('getSecureWindow');}
      on PlatformException{screenPrivacy=null;}
      on MissingPluginException{screenPrivacy=null;}
    }
    await _tasks?.configureNotifications(taskNotificationsEnabled);
    initialized = true;
    notifyListeners();
  }

  Future<void> setScreenPrivacy(bool value)async{
    if(screenPrivacy==null||screenPrivacyBusy)return;
    screenPrivacyBusy=true;screenPrivacyError=null;notifyListeners();
    try{
      final actual=await _privacyChannel.invokeMethod<bool>('setSecureWindow',{'enabled':value});
      if(actual!=value)throw StateError('Android не подтвердил изменение защиты');
      screenPrivacy=actual;
    }catch(_){
      screenPrivacyError='Не удалось изменить защиту экрана';
    }finally{
      screenPrivacyBusy=false;notifyListeners();
    }
  }

  Future<void> setAttachmentFolder(String value) async {
    final normalized = value.trim().replaceAll(RegExp(r'^/+|/+$'), '');
    attachmentFolder = normalized.isEmpty ? 'Attachments' : normalized;
    await _credentials.saveAttachmentFolder(attachmentFolder);
    notifyListeners();
  }

  void configureProfiles(List<WebDavProfile> profiles, String? activeId) {
    _profiles = profiles;
    _activeProfileId = activeId;
  }

  Future<void> setImageCacheLimit(int value) async {
    imageCacheLimitBytes = value;
    await _credentials.saveImageCacheLimit(value);
    if (_vault.ready) await _vault.imageCache.setLimit(value);
    notifyListeners();
  }

  Future<void> _appearanceWrite(Future<void> Function() task){
    final operation=_appearanceTail.then((_)=>task());
    _appearanceTail=operation.then<void>((_){},onError:(Object _,StackTrace _){});
    return operation;
  }
  Future<void> setAppTheme(AppThemePreference value)=>_appearanceWrite(()async{
    await _credentials.saveAppTheme(value);
    appTheme=value;notifyListeners();
  });
  Future<void> setAppAccent(AppAccentPreference value)=>_appearanceWrite(()async{
    await _credentials.saveAppAccent(value);
    appAccent=value;notifyListeners();
  });

  Future<void> setMotionPreference(MotionPreference value) async {
    motionPreference = value;
    await _credentials.saveMotionPreference(value);
    notifyListeners();
  }

  Future<void> setTaskNotificationsEnabled(bool value) async {
    taskNotificationsEnabled = value;
    await _credentials.saveTaskNotificationsEnabled(value);
    await _tasks?.configureNotifications(value);
    notifyListeners();
  }

  Future<void> setTaskReminderHour(int value) async {
    taskReminderHour = value.clamp(0, 23);
    await _credentials.saveTaskReminderHour(taskReminderHour);
    notifyListeners();
  }

  Future<StorageUsage> storageUsage() async {
    if (!_vault.ready) {
      return const StorageUsage(
        currentVaultBytes: 0,
        inactiveVaultBytes: 0,
        imageBytes: 0,
      );
    }
    final currentTotal = await _vault.store.sizeBytes();
    var inactive = 0;
    for (final profile in _profiles.where(
      (item) => item.id != _activeProfileId,
    )) {
      final store = EncryptedObjectStore(namespace: profile.id);
      await store.initialize();
      inactive += await store.sizeBytes();
    }
    final images = _vault.imageCache.sizeBytes;
    return StorageUsage(
      currentVaultBytes: (currentTotal - images).clamp(0, currentTotal),
      inactiveVaultBytes: inactive,
      imageBytes: images,
    );
  }

  Future<void> clearImageCache() async {
    await _vault.imageCache.clear();
    notifyListeners();
  }

  Future<void> clearInactiveVaultCaches() async {
    final active = _activeProfileId;
    final plans = <(EncryptedCachedRepository, Map<String, String>)>[];
    for (final profile in _profiles.where((item) => item.id != active)) {
      final store = EncryptedObjectStore(namespace: profile.id);
      final repository = EncryptedCachedRepository(store);
      await repository.initialize();
      plans.add((repository, await verifiedDisposableRevisions(store, repository)));
    }
    if (_activeProfileId != active) throw StateError('Хранилище было переключено');
    for (final (repository, revisions) in plans) {
      if (_activeProfileId != active) throw StateError('Хранилище было переключено');
      await removeVerifiedCachePayloads(repository, revisions);
    }
    notifyListeners();
  }

  Future<void> clearCurrentVaultCache() async {
    if (_activeProfileId == localWorkspaceId) {
      throw StateError('Локальные заметки не являются восстанавливаемым кешем WebDAV');
    }
    await _vault.clearCurrent(imageCacheLimitBytes: imageCacheLimitBytes);
  }

  Future<void> verifyCurrentVaultCache() => _vault.verifyCacheIntegrity();
}
