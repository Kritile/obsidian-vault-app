import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/services.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../app/providers.dart';
import '../../core/cache/storage_models.dart';
import '../../core/vault/portable_notes_backup.dart';
import '../../core/sync/webdav_client.dart';
import '../../core/sync/attachment_policy.dart';
import '../../core/sync/attachment_download_plan.dart';
import '../../core/vault/vault_models.dart';
import '../../core/sync/webdav_profile.dart';
import '../../core/sync/connection_template.dart';
import '../../shared/page_scaffold.dart';
import '../../shared/app_appearance.dart';
import '../../shared/app_motion.dart';
import '../../shared/build_identity_card.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  var _usageRevision = 0;
  var _exporting = false;
  late Future<StorageUsage> _usageFuture;
  final _sectionAnchors = <String, GlobalKey>{
    for (final section in ['WebDAV-хранилища','Безопасность','Задачи','Управление памятью','Оформление','Анимации','О Vellum'])
      section: GlobalKey(),
  };

  Future<void> _jumpToSection(String section) async {
    final target=_sectionAnchors[section]?.currentContext;
    if(!mounted||target==null)return;
    await Scrollable.ensureVisible(target,alignment:0,
      duration:motionDuration(context,ref.read(settingsControllerProvider).motionPreference),
      curve:Curves.easeOutCubic);
  }

  @override
  void initState() {
    super.initState();
    _usageFuture = Future.microtask(
      () => ref.read(settingsControllerProvider).storageUsage(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionControllerProvider);
    final settings = ref.watch(settingsControllerProvider);
    final vault = ref.watch(vaultControllerProvider);
    final sync = ref.watch(syncControllerProvider);
    final tasks=ref.watch(taskControllerProvider);
    final narrow = MediaQuery.sizeOf(context).width < 480;
    return PageScaffold(
      title: 'Настройки',
      subtitle: 'Хранилища, память и интерфейс',
      actions: [
        PopupMenuButton<String>(
          tooltip:'Разделы настроек',
          icon:const Icon(Icons.list_alt),
          onSelected:_jumpToSection,
          itemBuilder:(_)=>_sectionAnchors.keys.map((section)=>PopupMenuItem(value:section,child:Text(section))).toList(),
        ),
        FilledButton.icon(
          onPressed: () => _editProfile(),
          icon: const Icon(Icons.add),
          label: const Text('Хранилище'),
        ),
      ],
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(narrow ? 10 : 20, 0, narrow ? 10 : 20, 30),
        child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children: [
          _Header(key:_sectionAnchors['WebDAV-хранилища'], icon: Icons.cloud_outlined, title: 'WebDAV-хранилища'),
          const SizedBox(height: 8),
          Card(
            child: ListTile(
              leading: Icon(session.localWorkspaceActive ? Icons.folder_special : Icons.folder_outlined),
              title: const Text('Локальное хранилище'),
              subtitle: Text(session.localWorkspaceActive
                  ? 'Активно · заметки только на устройстве'
                  : 'Отдельные локальные заметки без автоматического слияния с облаком'),
              trailing: session.localWorkspaceActive ? const Chip(label: Text('Активно')) : const Icon(Icons.chevron_right),
              onTap: session.localWorkspaceActive || session.busy || sync.busy
                  ? null : _switchToLocal,
            ),
          ),
          ...session.webDavProfiles.map(
            (profile) => _ProfileCard(
              profile: profile,
              active: profile.id == session.activeProfileId,
              busy: session.busy,
              onSelect: () => _switch(profile),
              onOpenCache: () => _openCachedProfile(profile),
              onEdit: () => _editProfile(profile),
              onCopy: () => _copyProfileTemplate(profile),
              onDelete: () => _deleteProfile(profile),
            ),
          ),
          const SizedBox(height: 22),
          _Header(key:_sectionAnchors['Безопасность'], icon: Icons.lock_clock_outlined, title: 'Безопасность'),
          const SizedBox(height: 8),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: DropdownButtonFormField<Duration>(
                isExpanded: true,
                initialValue: session.autoLockDelay,
                decoration: const InputDecoration(
                  labelText: 'Блокировать после сворачивания',
                  prefixIcon: Icon(Icons.timer_outlined),
                ),
                items: const [
                  DropdownMenuItem(value: Duration.zero, child: Text('Сразу')),
                  DropdownMenuItem(
                    value: Duration(minutes: 1),
                    child: Text('Через 1 минуту'),
                  ),
                  DropdownMenuItem(
                    value: Duration(minutes: 5),
                    child: Text('Через 5 минут'),
                  ),
                  DropdownMenuItem(
                    value: Duration(minutes: 10),
                    child: Text('Через 10 минут'),
                  ),
                  DropdownMenuItem(
                    value: Duration(minutes: 30),
                    child: Text('Через 30 минут'),
                  ),
                ],
                onChanged: (value) {
                  if (value != null) session.setAutoLockDelay(value);
                },
              ),
            ),
          ),
          if(settings.screenPrivacy!=null)Card(child:Column(children:[
            SwitchListTile(
              title:const Text('Защита снимков экрана'),
              subtitle:const Text('Android блокирует снимки, трансляцию на незащищённые экраны и предпросмотр недавних приложений. Отключите для диагностики.'),
              value:settings.screenPrivacy!,
              onChanged:settings.screenPrivacyBusy?null:settings.setScreenPrivacy,
            ),
            if(settings.screenPrivacyError!=null)Padding(padding:const EdgeInsets.fromLTRB(12,0,12,12),
              child:Text(settings.screenPrivacyError!,style:TextStyle(color:Theme.of(context).colorScheme.error))),
          ])),
          const SizedBox(height: 22),
          _Header(key:_sectionAnchors['Задачи'], icon: Icons.notifications_outlined, title: 'Задачи'),
          const SizedBox(height: 8),
          if(tasks.notificationError!=null)Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text(tasks.notificationError!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
            TextButton.icon(onPressed:tasks.notificationsUpdating?null:tasks.retryNotifications,icon:const Icon(Icons.refresh),label:const Text('Повторить напоминания')),
          ]))),
          Card(
            child: Column(
              children: [
                SwitchListTile(
                  title: const Text('Системные напоминания'),
                  subtitle: const Text(
                    'Расписание восстанавливается из Markdown-задач',
                  ),
                  value: settings.taskNotificationsEnabled,
                  onChanged: settings.setTaskNotificationsEnabled,
                ),
                ListTile(
                  enabled: settings.taskNotificationsEnabled,
                  leading: const Icon(Icons.schedule),
                  title: const Text('Время по умолчанию'),
                  trailing: Text(
                    '${settings.taskReminderHour.toString().padLeft(2, '0')}:00',
                  ),
                  onTap: () async {
                    final value = await showTimePicker(
                      context: context,
                      initialTime: TimeOfDay(
                        hour: settings.taskReminderHour,
                        minute: 0,
                      ),
                    );
                    if (value != null) {
                      await settings.setTaskReminderHour(value.hour);
                    }
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 22),
          _Header(key:_sectionAnchors['Управление памятью'], icon: Icons.storage_outlined, title: 'Управление памятью'),
          const SizedBox(height: 8),
          Card(
            child: ListTile(
              leading: _exporting
                  ? const SizedBox.square(dimension: 24, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.archive_outlined),
              title: const Text('Экспорт локальных заметок'),
              subtitle: const Text('Markdown и Bases в переносимый ZIP, без сети'),
              onTap: !vault.ready || session.locked || session.busy || sync.busy || _exporting
                  ? null : _exportPortableNotes,
            ),
          ),
          if (!session.localWorkspaceActive) _OfflinePolicyCard(),
          FutureBuilder<StorageUsage>(
            key: ValueKey(_usageRevision),
            future: _usageFuture,
            builder: (context, snapshot) => _StorageCard(
              usage: snapshot.data,
              loading: snapshot.connectionState != ConnectionState.done,
              onClearImages: () => _clear(
                'Очистить кеш изображений?',
                'Сетевые изображения при необходимости загрузятся повторно.',
                settings.clearImageCache,
              ),
              onClearInactive: _clearInactive,
              onClearCurrent: session.localWorkspaceActive ? null : _clearCurrent,
            ),
          ),
          Card(
            child: ListTile(
              leading: const Icon(Icons.verified_outlined),
              title: const Text('Проверить целостность кеша'),
              subtitle: const Text(
                'Полная расшифровка и сверка manifest выполняется вручную',
              ),
              onTap: _verifyCache,
            ),
          ),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: TextFormField(
                initialValue: settings.attachmentFolder,
                decoration: const InputDecoration(
                  labelText: 'Папка вложений',
                  prefixIcon: Icon(Icons.attach_file),
                  helperText: 'По умолчанию: Attachments',
                ),
                onFieldSubmitted: settings.setAttachmentFolder,
              ),
            ),
          ),
          if (!session.localWorkspaceActive) Card(
            child: ListTile(
              leading: const Icon(Icons.cloud_download_outlined),
              title: const Text('Восстановить кеш с WebDAV'),
              subtitle: const Text(
                'Сначала создаётся и проверяется отдельная копия; текущий кеш сохраняется для отката',
              ),
              onTap: _recoverCache,
            ),
          ),
          const SizedBox(height: 10),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: DropdownButtonFormField<int>(
                isExpanded: true,
                initialValue: settings.imageCacheLimitBytes,
                decoration: const InputDecoration(
                  labelText: 'Лимит кеша изображений',
                  prefixIcon: Icon(Icons.photo_library_outlined),
                ),
                items: const [
                  DropdownMenuItem(
                    value: 100 * 1024 * 1024,
                    child: Text('100 МБ'),
                  ),
                  DropdownMenuItem(
                    value: 250 * 1024 * 1024,
                    child: Text('250 МБ'),
                  ),
                  DropdownMenuItem(
                    value: 500 * 1024 * 1024,
                    child: Text('500 МБ'),
                  ),
                  DropdownMenuItem(
                    value: 1000 * 1024 * 1024,
                    child: Text('1 ГБ'),
                  ),
                  DropdownMenuItem(value: 0, child: Text('Без ограничения')),
                ],
                onChanged: (value) async {
                  if (value == null) return;
                  await settings.setImageCacheLimit(value);
                  _refreshUsage();
                },
              ),
            ),
          ),
          const SizedBox(height: 22),
          _Header(key:_sectionAnchors['Оформление'], icon: Icons.palette_outlined, title: 'Оформление'),
          const SizedBox(height:8),
          Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(
            crossAxisAlignment:CrossAxisAlignment.start,children:[
              Text('Тема',style:Theme.of(context).textTheme.titleSmall),
              const SizedBox(height:8),
              Wrap(spacing:8,runSpacing:6,children:[
                for(final value in AppThemePreference.values)
                  ChoiceChip(label:Text(appThemeLabel(value)),
                    selected:settings.appTheme==value,
                    onSelected:(selected){if(selected)settings.setAppTheme(value);}),
              ]),
              const SizedBox(height:14),
              Text('Акцент',style:Theme.of(context).textTheme.titleSmall),
              const SizedBox(height:8),
              Wrap(spacing:8,runSpacing:6,children:[
                for(final value in AppAccentPreference.values)
                  ChoiceChip(avatar:CircleAvatar(radius:8,backgroundColor:appAccentColor(value)),
                    label:Text(appAccentLabel(value)),selected:settings.appAccent==value,
                    onSelected:(selected){if(selected)settings.setAppAccent(value);}),
              ]),
              const SizedBox(height:6),
              const Text('Настройки оформления сохраняются только на этом устройстве.'),
            ],
          ))),
          const SizedBox(height:22),
          _Header(key:_sectionAnchors['Анимации'], icon: Icons.animation, title: 'Анимации'),
          const SizedBox(height: 8),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: MotionPreference.values
                    .map(
                      (value) => ChoiceChip(
                        avatar: Icon(
                          value == MotionPreference.expressive
                              ? Icons.auto_awesome
                              : value == MotionPreference.balanced
                              ? Icons.motion_photos_auto_outlined
                              : Icons.motion_photos_off_outlined,
                          size: 18,
                        ),
                        label: Text(_motionLabel(value)),
                        selected: settings.motionPreference == value,
                        onSelected: (_) => settings.setMotionPreference(value),
                      ),
                    )
                    .toList(),
              ),
            ),
          ),
          const SizedBox(height:22),
          _Header(key:_sectionAnchors['О Vellum'], icon:Icons.info_outline,title:'О Vellum'),
          const SizedBox(height:8),
          const BuildIdentityCard(),
        ]),
      ),
    );
  }

  Future<void> _exportPortableNotes() async {
    final vault = ref.read(vaultControllerProvider);
    final session = ref.read(sessionControllerProvider);
    final sync = ref.read(syncControllerProvider);
    if (!vault.ready || session.locked || session.busy || sync.busy || _exporting) return;
    final store = vault.store;
    final profileId = session.activeProfileId;
    bool available() => mounted && vault.ready && identical(vault.store, store) &&
        !session.locked && !session.busy && session.activeProfileId == profileId;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Экспорт локальных заметок'),
        content: const Text(
          'ZIP без шифрования: сохранённые локальные Markdown и Bases. '
          'Файлы из облака по запросу, вложения, настройки приложения, '
          'скрытые папки и папки с учётными данными не включаются. '
          'Несохранённый текст редактора также не входит в копию. '
          'Храните ZIP в защищённом месте. Это не полная копия хранилища.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Выбрать файл ZIP'),
          ),
        ],
      ),
    );
    if (confirmed != true || !available() || sync.busy) return;
    setState(() => _exporting = true);
    try {
      final result = await compute(
        buildPortableNotesBackup,
        PortableNotesBackupInput(
          documents: [...vault.documents],
          createdAt: DateTime.now().toUtc(),
        ),
      );
      if (!available() || sync.busy || !mounted) return;
      final destination = await FilePicker.platform.saveFile(
        dialogTitle: 'Сохранить локальные заметки в ZIP',
        fileName: 'vellum-notes-${DateFormat('yyyyMMdd-HHmmss').format(DateTime.now())}.zip',
        type: FileType.custom,
        allowedExtensions: const ['zip'],
        bytes: result.bytes,
      );
      if (destination == null || !mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('ZIP сохранён: ${result.included} заметок/баз; исключено ${result.excluded} объектов.'),
      ));
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Экспорт не завершён: $error')),
      );
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _switchToLocal() async {
    final controller = ref.read(sessionControllerProvider);
    final sync = ref.read(syncControllerProvider);
    try {
      await controller.startLocalWorkspace(pin: '');
    } catch (error) {
      if (!mounted) return;
      if (controller.webDav == null || (sync.error == null && sync.conflicts.isEmpty)) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
        return;
      }
      final force = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Не удалось открыть с синхронизацией'),
          content: const Text(
            'Можно открыть отдельное локальное хранилище. '
            'Несинхронизированные данные WebDAV останутся в прежнем кеше.',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Остаться')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Переключить без синхронизации')),
          ],
        ),
      );
      if (force == true && mounted) {
        try {
          await controller.startLocalWorkspace(pin: '', syncCurrent: false);
        } catch (error) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
          }
        }
      }
    }
    _refreshUsage();
  }

  Future<void> _switch(WebDavProfile profile) async {
    final controller = ref.read(sessionControllerProvider);
    final original=controller.activeProfileId;
    try {
      await controller.switchWebDavProfile(profile.id);
    } catch (error) {
      if (!mounted) return;
      final force = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Не удалось синхронизировать'),
          content: Text(
            '$error\n\nМожно открыть локальный кеш, пропустив начальный сетевой обмен. Локальные изменения останутся в своём профиле; кеш выбранного профиля может быть неполным.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Остаться'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Открыть кеш'),
            ),
          ],
        ),
      );
      if (force == true && mounted && controller.activeProfileId==original) {
        await _openCachedProfile(profile);
      }
    }
    _refreshUsage();
  }

  Future<void> _openCachedProfile(WebDavProfile profile) async {
    final session=ref.read(sessionControllerProvider);
    if(session.locked||session.busy||session.activeProfileId==profile.id)return;
    try {
      await session.switchWebDavProfile(profile.id,syncCurrent:false);
      if(mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content:Text('Открыт локальный кеш. Начальный обмен пропущен; очередь отправки может повторяться в фоне.')));
      }
    } catch(error) {
      if(mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Не удалось открыть кеш: $error')));
    }
    if(mounted)_refreshUsage();
  }

  Future<void> _copyProfileTemplate(WebDavProfile selected) async {
    final session = ref.read(sessionControllerProvider);
    if (session.locked || session.busy) return;
    final profile = session.webDavProfiles.where((item)=>item.id==selected.id).firstOrNull;
    if (profile == null) return;
    final sync = ref.read(syncControllerProvider);
    try {
      final mode = sync.activeProfile?.id == profile.id ? sync.currentAttachmentPolicy?.mode : null;
      final template = ConnectionTemplate.fromProfile(profile,offlineMode:mode);
      await Clipboard.setData(ClipboardData(text:template.encode()));
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(
          content:Text('Адрес и логин скопированы. Пароль и PIN не включены.'),
        ));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(
          content:Text('Не удалось скопировать настройки подключения'),
        ));
      }
    }
  }

  Future<void> _editProfile([WebDavProfile? profile]) async {
    final result = await showDialog<_ProfileInput>(
      context: context,
      builder: (_) => _ProfileDialog(profile: profile),
    );
    if (result == null) return;
    try {
      await ref
          .read(sessionControllerProvider)
          .saveWebDavProfile(
            id: profile?.id,
            name: result.name,
            url: result.url,
            username: result.username,
            password: result.password,
            activate: profile == null,
            offlineMode: result.offlineMode,
          );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Не удалось сохранить профиль: $error')),
        );
      }
    }
    _refreshUsage();
  }

  Future<void> _deleteProfile(WebDavProfile profile) async {
    final action = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Удалить ${profile.name}?'),
        content: const Text(
          'Можно сохранить зашифрованный кеш для повторного подключения. Удаление с кешем разрешено только для подтверждённых сервером файлов без черновиков и очереди.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Отмена'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, 'keep'),
            child: const Text('Оставить кеш'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, 'delete'),
            child: const Text('Удалить с кешем'),
          ),
        ],
      ),
    );
    if (action == null) return;
    try {
      await ref
          .read(sessionControllerProvider)
          .deleteWebDavProfile(profile.id, deleteCache: action == 'delete');
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$error')));
      }
    }
    _refreshUsage();
  }

  Future<void> _clearCurrent() async {
    final session = ref.read(sessionControllerProvider);
    final vault = ref.read(vaultControllerProvider);
    final profile = session.activeProfile;
    if (profile == null || !vault.ready || session.locked) return;
    final store = vault.store;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Очистить текущую офлайн-копию?'),
        content: const Text(
          'Сначала будет выполнена синхронизация. Удаляются только файлы, '
          'которые совпадают с проверенной серверной версией. При черновиках, '
          'конфликтах или незавершённых операциях очистка отменяется.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Отмена')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Синхронизировать и очистить')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await session.clearCurrentOfflineCache(expectedProfileId: profile.id, expectedStore: store);
      _refreshUsage();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Очистка отменена: $error')));
      }
    }
  }

  Future<void> _clearInactive() async {
    final session = ref.read(sessionControllerProvider);
    final vault = ref.read(vaultControllerProvider);
    if (!vault.ready || session.locked || session.busy) return;
    final profileId = session.activeProfileId;
    final store = vault.store;
    await _clear('Очистить кеш неактивных хранилищ?',
      'Удаляются только файлы, подтверждённые сервером. При черновиках, неизвестных версиях или незавершённых операциях очистка отменяется.',
      ()=>session.clearInactiveOfflineCaches(expectedProfileId:profileId,expectedStore:store));
  }

  Future<void> _clear(
    String title,
    String message,
    Future<void> Function() action,
  ) async {
    final session = ref.read(sessionControllerProvider);
    final vault = ref.read(vaultControllerProvider);
    if(!vault.ready || session.locked || session.busy)return;
    final store=vault.store,profileId=session.activeProfileId;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Очистить'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    if (!mounted || session.locked || session.busy || session.activeProfileId != profileId || !identical(vault.store,store)) return;
    try {
      await action();
      _refreshUsage();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Очистка отменена: $error')));
      }
    }
  }

  Future<void> _verifyCache() async {
    await ref.read(settingsControllerProvider).verifyCurrentVaultCache();
    _refreshUsage();
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Проверка кеша завершена')));
  }

  Future<void> _recoverCache() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Восстановить кеш с WebDAV?'),
        content: const Text(
          'Несинхронизированные читаемые изменения будут перенесены в новую копию. Текущий кеш не удаляется.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Восстановить'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await ref.read(syncControllerProvider).recoverCacheFromWebDav();
      _refreshUsage();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Кеш восстановлен и проверен')),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Восстановление отменено: $error')),
      );
    }
  }

  void _refreshUsage() {
    if (mounted) {
      setState(() {
        _usageRevision++;
        _usageFuture = ref.read(settingsControllerProvider).storageUsage();
      });
    }
  }
}

class _Header extends StatelessWidget {
  const _Header({super.key,required this.icon, required this.title});
  final IconData icon;
  final String title;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      Icon(icon),
      const SizedBox(width: 9),
      Expanded(
        child: Text(
          title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.titleLarge,
        ),
      ),
    ],
  );
}

class _ProfileCard extends StatelessWidget {
  const _ProfileCard({
    required this.profile,
    required this.active,
    required this.busy,
    required this.onSelect,
    required this.onOpenCache,
    required this.onEdit,
    required this.onCopy,
    required this.onDelete,
  });
  final WebDavProfile profile;
  final bool active;
  final bool busy;
  final VoidCallback onSelect;
  final VoidCallback onOpenCache;
  final VoidCallback onEdit;
  final VoidCallback onCopy;
  final VoidCallback onDelete;
  @override
  Widget build(BuildContext context) => Card(
    child: ListTile(
      leading: AnimatedContainer(
        duration: const Duration(milliseconds: 400),
        width: 46,
        height: 46,
        decoration: BoxDecoration(
          color: active
              ? Theme.of(context).colorScheme.primaryContainer
              : Theme.of(context).colorScheme.surfaceContainerHighest,
          shape: BoxShape.circle,
        ),
        child: Icon(active ? Icons.cloud_done : Icons.cloud_outlined),
      ),
      title: Row(
        children: [
          Flexible(child: Text(profile.name)),
          if (active) ...[
            const SizedBox(width: 7),
            const Chip(label: Text('Активно')),
          ],
        ],
      ),
      subtitle: Text(
        '${profile.baseUrl.host}${profile.baseUrl.path}\n${profile.lastSyncAt == null ? 'Ещё не синхронизировано' : 'Синхронизация ${DateFormat('dd.MM.yyyy HH:mm').format(profile.lastSyncAt!.toLocal())}'}',
      ),
      isThreeLine: true,
      onTap: active || busy ? null : onSelect,
      trailing: PopupMenuButton<String>(
        enabled: !busy,
        onSelected: (value) {
          if (value == 'cache') { onOpenCache(); }
          else if (value == 'edit') { onEdit(); }
          else if (value == 'copy') { onCopy(); }
          else if (value == 'delete') { onDelete(); }
        },
        itemBuilder: (_) => [
          if(!active) const PopupMenuItem(value:'cache',child:Text('Открыть кеш без начальной синхронизации')),
          const PopupMenuItem(value: 'edit', child: Text('Изменить')),
          const PopupMenuItem(value: 'copy', child: Text('Копировать настройки (без пароля)')),
          const PopupMenuItem(value: 'delete', child: Text('Удалить')),
        ],
      ),
    ),
  );
}

class _StorageCard extends StatelessWidget {
  const _StorageCard({
    required this.usage,
    required this.loading,
    required this.onClearImages,
    required this.onClearInactive,
    required this.onClearCurrent,
  });
  final StorageUsage? usage;
  final bool loading;
  final VoidCallback onClearImages;
  final VoidCallback onClearInactive;
  final VoidCallback? onClearCurrent;
  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 380),
        child: loading || usage == null
            ? const SizedBox(
                height: 110,
                child: Center(child: CircularProgressIndicator()),
              )
            : Column(
                key: ValueKey(usage!.totalBytes),
                children: [
                  _UsageRow(
                    label: 'Текущий vault',
                    bytes: usage!.currentVaultBytes,
                    onClear: onClearCurrent,
                  ),
                  _UsageRow(
                    label: 'Изображения',
                    bytes: usage!.imageBytes,
                    onClear: onClearImages,
                  ),
                  _UsageRow(
                    label: 'Неактивные vault',
                    bytes: usage!.inactiveVaultBytes,
                    onClear: onClearInactive,
                  ),
                  const Divider(),
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Всего',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),
                      Text(
                        _size(usage!.totalBytes),
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                ],
              ),
      ),
    ),
  );
}

class _UsageRow extends StatelessWidget {
  const _UsageRow({
    required this.label,
    required this.bytes,
    required this.onClear,
  });
  final String label;
  final int bytes;
  final VoidCallback? onClear;
  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: EdgeInsets.zero,
    title: Text(label),
    subtitle: Text(_size(bytes)),
    trailing: IconButton(
      tooltip: 'Очистить',
      onPressed: bytes == 0 ? null : onClear,
      icon: const Icon(Icons.cleaning_services_outlined),
    ),
  );
}

class _ProfileInput {
  const _ProfileInput(
    this.name,
    this.url,
    this.username,
    this.password,
    this.offlineMode,
  );
  final String name;
  final Uri url;
  final String username;
  final String password;
  final AttachmentOfflineMode offlineMode;
}

class _ProfileDialog extends StatefulWidget {
  const _ProfileDialog({this.profile});
  final WebDavProfile? profile;
  @override
  State<_ProfileDialog> createState() => _ProfileDialogState();
}

class _ProfileDialogState extends State<_ProfileDialog> {
  late final TextEditingController name;
  late final TextEditingController url;
  late final TextEditingController username;
  late final TextEditingController password;
  String? error;
  bool _httpWarningAccepted = false;
  var _offlineMode = AttachmentOfflineMode.full;
  @override
  void initState() {
    super.initState();
    name = TextEditingController(text: widget.profile?.name ?? '');
    url = TextEditingController(text: widget.profile?.baseUrl.toString() ?? '');
    username = TextEditingController(text: widget.profile?.username ?? '');
    password = TextEditingController(text: widget.profile?.password ?? '');
  }

  @override
  void dispose() {
    name.dispose();
    url.dispose();
    username.dispose();
    password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(
      widget.profile == null ? 'Новое хранилище' : 'Изменить хранилище',
    ),
    content: SizedBox(
      width: 480,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: name,
              decoration: const InputDecoration(labelText: 'Название'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: url,
              onChanged: (_) => setState(() {
                _httpWarningAccepted = false;
                error = null;
              }),
              decoration: const InputDecoration(labelText: 'WebDAV URL'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: username,
              decoration: const InputDecoration(labelText: 'Логин'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: password,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Пароль'),
            ),
            if (widget.profile == null) ...[
              const SizedBox(height: 10),
              DropdownButtonFormField<AttachmentOfflineMode>(
                isExpanded: true,
                initialValue: _offlineMode,
                decoration: const InputDecoration(
                  labelText: 'Первичная загрузка',
                ),
                items: const [
                  DropdownMenuItem(
                    value: AttachmentOfflineMode.full,
                    child: Text('Все вложения офлайн'),
                  ),
                  DropdownMenuItem(
                    value: AttachmentOfflineMode.onDemand,
                    child: Text('Вложения по запросу'),
                  ),
                ],
                onChanged: (value) {
                  if (value != null) setState(() => _offlineMode = value);
                },
              ),
            ],
            if (error != null) ...[
              const SizedBox(height: 8),
              Text(
                error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Отмена'),
      ),
      FilledButton(
        onPressed: _finish,
        child: const Text('Проверить и сохранить'),
      ),
    ],
  );
  void _finish() {
    final uri = WebDavPathCodec.parseBaseUrl(url.text);
    if (uri == null || username.text.trim().isEmpty || password.text.isEmpty) {
      setState(
        () => error = uri == null
            ? 'Публичный WebDAV требует HTTPS'
            : 'Проверьте логин и пароль',
      );
      return;
    }
    final warning = WebDavPathCodec.securityWarning(uri);
    if (warning != null && !_httpWarningAccepted) {
      setState(() {
        _httpWarningAccepted = true;
        error = '$warning Нажмите «Проверить и сохранить» ещё раз.';
      });
      return;
    }
    Navigator.pop(
      context,
      _ProfileInput(
        name.text,
        uri,
        username.text.trim(),
        password.text,
        _offlineMode,
      ),
    );
  }
}

String _size(int bytes) {
  if (bytes < 1024) return '$bytes Б';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} КБ';
  if (bytes < 1024 * 1024 * 1024) {
    return '${(bytes / 1024 / 1024).toStringAsFixed(1)} МБ';
  }
  return '${(bytes / 1024 / 1024 / 1024).toStringAsFixed(2)} ГБ';
}

String _motionLabel(MotionPreference value) => switch (value) {
  MotionPreference.expressive => 'Выразительные',
  MotionPreference.balanced => 'Умеренные',
  MotionPreference.minimal => 'Минимальные',
};

class _OfflinePolicyCard extends ConsumerStatefulWidget {
  @override
  ConsumerState<_OfflinePolicyCard> createState() => _OfflinePolicyCardState();
}

class _OfflinePolicyCardState extends ConsumerState<_OfflinePolicyCard> {
  String? _profile;
  int _revision = -1;
  Future<AttachmentPolicy>? _policyFuture;

  String _modeLabel(AttachmentOfflineMode mode) => switch (mode) {
    AttachmentOfflineMode.full => 'Все вложения офлайн',
    AttachmentOfflineMode.onDemand => 'Заметки офлайн, вложения по запросу',
    AttachmentOfflineMode.hybrid => 'Гибридный режим по папкам',
  };

  @override
  Widget build(BuildContext context) {
    final sync = ref.watch(syncControllerProvider);
    final vault = ref.watch(vaultControllerProvider);
    final profile = sync.activeProfile?.id;
    if (_policyFuture == null ||
        profile != _profile ||
        _revision != sync.attachmentPolicyRevision) {
      _profile = profile;
      _revision = sync.attachmentPolicyRevision;
      _policyFuture = sync.readAttachmentPolicy();
    }
    final deferred = vault.documents.where((file) => file.remoteOnly).length;
    return FutureBuilder<AttachmentPolicy>(
      key: ValueKey(profile),
      future: _policyFuture,
      builder: (context, snapshot) {
        final policy = snapshot.data ?? const AttachmentPolicy();
        return Card(
          child: ListTile(
            leading: const Icon(Icons.offline_pin_outlined),
            enabled: profile != null && !sync.busy && snapshot.hasData,
            title: const Text('Офлайн-доступ'),
            subtitle: Text(
              '${_modeLabel(policy.mode)}\nВ облаке: $deferred · '
              'Закреплений: ${policy.pinnedPaths.length}',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: profile != null && !sync.busy && snapshot.hasData
                ? () => _edit(policy, profile)
                : null,
          ),
        );
      },
    );
  }

  Future<void> _edit(AttachmentPolicy initial, String profile) async {
    final vault = ref.read(vaultControllerProvider);
    final session = ref.read(sessionControllerProvider);
    final sync = ref.read(syncControllerProvider);
    if (!vault.ready || session.locked || sync.activeProfile?.id != profile) return;
    final store = vault.store;
    bool availableHere() => mounted && vault.ready && identical(vault.store, store) &&
        !session.locked && !session.busy && !sync.busy && sync.activeProfile?.id == profile;
    List<VaultFileMetadata> catalogue;
    try {
      catalogue = await vault.cache.listMetadata();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Не удалось прочитать локальный каталог вложений')));
      }
      return;
    }
    if (!mounted || !availableHere()) return;
    var mode = initial.mode;
    final folders = {...initial.offlineFolders};
    final paths = catalogue.map((file) => file.path);
    final available = <String>{...folders};
    for (final path in paths.where(AttachmentPolicy.isAttachment)) {
      final parts = path.split('/');
      for (var i = 1; i < parts.length; i++) {
        available.add(parts.take(i).join('/'));
      }
    }
    final ordered = available.toList()..sort();
    final selected = await showDialog<AttachmentPolicy>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: const Text('Офлайн-вложения'),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  DropdownButtonFormField<AttachmentOfflineMode>(
                    isExpanded: true,
                    initialValue: mode,
                    items: AttachmentOfflineMode.values
                        .map(
                          (value) => DropdownMenuItem(
                            value: value,
                            child: Text(
                              _modeLabel(value),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (value) {
                      if (value != null) update(() => mode = value);
                    },
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Уже скачанные файлы и несинхронизированные изменения '
                    'сохраняются. Политика применяется со следующей синхронизации.',
                  ),
                  const SizedBox(height: 12),
                  Builder(builder: (context) {
                    final plan = AttachmentDownloadPlan.fromCatalogue(
                      catalogue, initial.copyWith(mode: mode, offlineFolders: folders),
                    );
                    return Card(
                      margin: EdgeInsets.zero,
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Выбрано к загрузке: ${plan.selectedCloud}',
                              style: Theme.of(context).textTheme.titleSmall),
                            Text('Известный объём: ${_size(plan.knownBytes)}'),
                            if (plan.unknownSizes > 0) Text('Без известного размера: ${plan.unknownSizes}'),
                            Text('Уже офлайн: ${plan.alreadyLocal} · Останется в облаке: ${plan.remainingCloud}'),
                            const SizedBox(height: 4),
                            const Text('Оценка по локальному каталогу. Новые серверные файлы и служебный запас не учтены.'),
                          ],
                        ),
                      ),
                    );
                  }),
                  if (mode == AttachmentOfflineMode.hybrid) ...[
                    const SizedBox(height: 12),
                    const Text('Папки для офлайн-доступа:'),
                    if (ordered.isEmpty)
                      const Text('Сначала синхронизируйте каталог вложений.'),
                    for (final folder in ordered)
                      CheckboxListTile(
                        key: ValueKey(folder),
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(folder),
                        value: folders.contains(folder),
                        onChanged: (checked) => update(() {
                          if (checked == true) {
                            folders.add(folder);
                          } else {
                            folders.remove(folder);
                          }
                        }),
                      ),
                  ],
                  if (initial.pinnedPaths.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Text(
                      'Отдельно закреплено: ${initial.pinnedPaths.length}. '
                      'Управление — в карточках файлов.',
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Отмена'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(
                dialogContext,
                initial.copyWith(mode: mode, offlineFolders: folders),
              ),
              child: const Text('Сохранить'),
            ),
          ],
        ),
      ),
    );
    if (selected == null || !availableHere()) return;
    try {
      // Preserve pins potentially changed while the dialog was open.
      final current = await sync.readAttachmentPolicy();
      if (!availableHere()) return;
      await sync.setAttachmentPolicy(
        selected.copyWith(pinnedPaths: current.pinnedPaths),
      );
      if (!mounted) return;
      setState(() => _policyFuture = sync.readAttachmentPolicy());
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Политика сохранена, действует при следующей синхронизации',
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Не удалось сохранить политику: $error')),
      );
    }
  }
}
