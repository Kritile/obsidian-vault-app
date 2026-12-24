import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../projects/project_forms.dart';
import '../vault/note_screen.dart';
import 'capture_bridge.dart';
import 'capture_model.dart';

/// Route returns true once the request is explicitly handled or dismissed.
/// A lock or profile change leaves external requests queued for later.
Future<bool> handleCaptureRequest(
  BuildContext context,
  WidgetRef ref,
  QuickCaptureBridge bridge,
  CaptureRequest request,
) async {
  if (!_canOpen(ref)) return false;
  switch (request.kind) {
    case CaptureKind.note:
      return showQuickNote(
        context,
        initialTitle: request.title,
        initialText: request.text,
        shared: request.title.isNotEmpty || request.text.isNotEmpty,
      );
    case CaptureKind.task:
      // Preserve the existing Android Process Text -> task composer behavior.
      final projects = ref
          .read(vaultControllerProvider)
          .index
          .projects
          .map((note) => note.frontmatter['project']?.toString() ?? note.title)
          .toList(growable: false);
      final active = ref.read(sessionControllerProvider).activeProfileId;
      return _pushGuarded(
        context,
        profileId: active,
        child: CreateTaskScreen(
          projects: projects,
          initialTitle: request.text.trim(),
        ),
      );
    case CaptureKind.scan:
      await openQrScanner(context, ref, bridge);
      return true;
    case CaptureKind.qr:
      return openCollectionQr(context, ref, request.text);
    case CaptureKind.error:
      _message(context, request.text);
      return true;
  }
}

bool _canOpen(WidgetRef ref) {
  final session = ref.read(sessionControllerProvider);
  return session.initialized &&
      !session.locked &&
      (session.activeProfile != null || session.localWorkspaceActive);
}

void _message(BuildContext context, String message) {
  if (!context.mounted) return;
  ScaffoldMessenger.maybeOf(
    context,
  )?.showSnackBar(SnackBar(content: Text(message)));
}

enum _QuickAction { note, scan, paste, command }

Future<bool> showQuickActions(
  BuildContext context,
  WidgetRef ref,
  QuickCaptureBridge bridge,
) async {
  if (!_canOpen(ref)) return false;
  final action = await showModalBottomSheet<_QuickAction>(
    context: context,
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: Wrap(
        children: [
          ListTile(
            leading: const Icon(Icons.search),
            title: const Text('Командный центр'),
            subtitle: const Text('Найти заметку или действие'),
            onTap: () => Navigator.pop(context, _QuickAction.command),
          ),
          ListTile(
            leading: const Icon(Icons.note_add_outlined),
            title: const Text('Быстрая заметка'),
            subtitle: const Text('Сохранить во входящие'),
            onTap: () => Navigator.pop(context, _QuickAction.note),
          ),
          if (bridge.available)
            ListTile(
              leading: const Icon(Icons.qr_code_scanner),
              title: const Text('Сканировать QR'),
              subtitle: const Text('Открыть карточку растения или паука'),
              onTap: () => Navigator.pop(context, _QuickAction.scan),
            ),
          ListTile(
            leading: const Icon(Icons.link),
            title: const Text('Ввести ссылку QR'),
            subtitle: const Text('Открытие карточки без камеры и интернета'),
            onTap: () => Navigator.pop(context, _QuickAction.paste),
          ),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );
  if (!context.mounted || !_canOpen(ref)) return false;
  switch (action) {
    case _QuickAction.note:
      await showQuickNote(context);
    case _QuickAction.scan:
      await openQrScanner(context, ref, bridge);
    case _QuickAction.paste:
      await _pasteQr(context, ref);
    case _QuickAction.command:
      return true;
    case null:
      return false;
  }
  return false;
}

Future<void> openQrScanner(
  BuildContext context,
  WidgetRef ref,
  QuickCaptureBridge bridge,
) async {
  if (!_canOpen(ref)) return;
  if (!bridge.available) {
    await _pasteQr(context, ref);
    return;
  }
  try {
    await bridge.startQrScanner();
  } on PlatformException catch (exception) {
    if (!context.mounted) return;
    _message(context, exception.message ?? 'Камера недоступна');
    await _pasteQr(context, ref);
  } on MissingPluginException {
    if (!context.mounted) return;
    await _pasteQr(context, ref);
  }
}

Future<void> _pasteQr(BuildContext context, WidgetRef ref) async {
  final controller = TextEditingController();
  try {
    final raw = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Ссылка QR'),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: TextInputType.url,
          decoration: const InputDecoration(hintText: 'obsidian://open?...'),
          onSubmitted: (value) => Navigator.pop(context, value),
        ),
        actions: [
          TextButton(
            onPressed: () async {
              final clipboard = await Clipboard.getData(Clipboard.kTextPlain);
              if (context.mounted && clipboard?.text != null) {
                controller.text = clipboard!.text!;
              }
            },
            child: const Text('Вставить'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: const Text('Открыть'),
          ),
        ],
      ),
    );
    if (raw != null && context.mounted && _canOpen(ref)) {
      await openCollectionQr(context, ref, raw);
    }
  } finally {
    controller.dispose();
  }
}

Future<bool> openCollectionQr(
  BuildContext context,
  WidgetRef ref,
  String raw,
) async {
  if (!_canOpen(ref)) return false;
  final target = parseObsidianQr(raw);
  if (target == null) {
    _message(context, 'Это не поддерживаемая локальная QR-метка Obsidian');
    return true;
  }
  final session = ref.read(sessionControllerProvider);
  final profile = session.activeProfile;
  final profileId = session.activeProfileId;
  final profileName = profile?.name ?? 'Локальное хранилище';
  final aliases = <String>{
    if (profile != null) ...[
      profile.name.toLowerCase(),
      ...profile.baseUrl.pathSegments
          .where((x) => x.isNotEmpty)
          .map((x) => x.toLowerCase()),
    ],
  };
  if (!aliases.contains(target.vault.toLowerCase())) {
    final accept = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Другое имя хранилища'),
        content: Text(
          'Метка указывает на «${target.vault}», сейчас открыто «$profileName». '
          'Искать эту карточку только в текущем хранилище?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Искать здесь'),
          ),
        ],
      ),
    );
    if (!context.mounted ||
        !_canOpen(ref) ||
        ref.read(sessionControllerProvider).activeProfileId != profileId) {
      return false;
    }
    if (accept != true) return true;
  }
  final result = resolveCollectionQr(
    target,
    ref.read(vaultControllerProvider).index.notes,
  );
  switch (result.status) {
    case QrLookupStatus.found:
      return _pushGuarded(
        context,
        profileId: profileId,
        child: NoteScreen(note: result.note!),
      );
    case QrLookupStatus.missing:
      _message(context, target.specimenId == null ? 'Карточка недоступна офлайн или перемещена' : 'Карточка с этим ID недоступна в хранилище');
    case QrLookupStatus.ambiguous:
      _message(
        context,
        target.specimenId == null ? 'Имя карточки не уникально. Создайте QR с полным путём.' : 'ID карточки не уникален. Проверьте идентификаторы особей.',
      );
    case QrLookupStatus.unsupported:
      _message(context, 'Метка не относится к карточкам растений или пауков');
  }
  return true;
}

Future<bool> _pushGuarded(
  BuildContext context, {
  required String? profileId,
  required Widget child,
}) async {
  final deferred = await Navigator.of(context).push<bool>(
    MaterialPageRoute(
      builder: (_) => _UnlockedCaptureRoute(profileId: profileId, child: child),
    ),
  );
  return deferred != false;
}

/// Never leave a newly introduced capture route displaying private content
/// while the app is locked or the selected vault has changed.
class _UnlockedCaptureRoute extends ConsumerWidget {
  const _UnlockedCaptureRoute({required this.profileId, required this.child});

  final String? profileId;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionControllerProvider);
    if (!session.locked && session.activeProfileId == profileId) return child;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (context.mounted && ModalRoute.of(context)?.isCurrent == true) {
        Navigator.of(context).pop(false);
      }
    });
    return const Scaffold(body: Center(child: Text('Хранилище заблокировано')));
  }
}

Future<bool> showQuickNote(
  BuildContext context, {
  String initialTitle = '',
  String initialText = '',
  bool shared = false,
}) async {
  final handled = await Navigator.of(context).push<bool>(
    MaterialPageRoute(
      builder: (_) => _QuickNoteScreen(
        initialTitle: initialTitle,
        initialText: initialText,
        shared: shared,
      ),
    ),
  );
  return handled != false;
}

class _QuickNoteScreen extends ConsumerStatefulWidget {
  const _QuickNoteScreen({
    required this.initialTitle,
    required this.initialText,
    required this.shared,
  });

  final String initialTitle;
  final String initialText;
  final bool shared;

  @override
  ConsumerState<_QuickNoteScreen> createState() => _QuickNoteScreenState();
}

class _QuickNoteScreenState extends ConsumerState<_QuickNoteScreen> {
  final _form = GlobalKey<FormState>();
  late final _title = TextEditingController(
    text: suggestCaptureTitle(widget.initialTitle, widget.initialText),
  );
  late final _body = TextEditingController(text: widget.initialText);
  late final _profile = ref.read(sessionControllerProvider).activeProfileId;
  DateTime? _created;
  String? _savedPath;
  var _saving = false;
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    if (!_canOpen(ref) ||
        ref.read(sessionControllerProvider).activeProfileId != _profile) {
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final draft = QuickNoteDraft(
        title: _title.text,
        body: _body.text,
        created: _created ??= DateTime.now(),
        shared: widget.shared,
      );
      final vault = ref.read(vaultControllerProvider);
      final sync = ref.read(syncControllerProvider);
      // A retry after a local save but a later sync/index failure uses the
      // same filename. Never overwrite another note with a colliding path.
      var path = _savedPath ?? draft.path;
      var existing = await vault.read(path);
      var suffix = 2;
      while (existing != null && existing.text != draft.markdown) {
        path = draft.path.replaceFirst(RegExp(r'\.md$'), '-${suffix++}.md');
        existing = await vault.read(path);
      }
      _savedPath = path;
      if (!mounted ||
          !_canOpen(ref) ||
          ref.read(sessionControllerProvider).activeProfileId != _profile) {
        return;
      }
      if (existing == null) await sync.saveNote(path, draft.markdown);
      if (mounted) Navigator.of(context).pop(true);
    } catch (exception) {
      if (mounted) {
        setState(() => _error = 'Не удалось сохранить заметку: $exception');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionControllerProvider);
    if (session.locked || session.activeProfileId != _profile) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_saving && ModalRoute.of(context)?.isCurrent == true) {
          Navigator.of(context).pop(false);
        }
      });
      return const Scaffold(
        body: Center(child: Text('Хранилище заблокировано')),
      );
    }
    return PopScope(
      canPop: !_saving,
      child: Scaffold(
        appBar: AppBar(title: const Text('Быстрая заметка')),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Form(
                    key: _form,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Входящие',
                          style: Theme.of(context).textTheme.labelLarge,
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _title,
                          enabled: !_saving,
                          autofocus: _title.text.isEmpty,
                          maxLength: quickNoteMaxTitle,
                          textInputAction: TextInputAction.next,
                          decoration: const InputDecoration(
                            labelText: 'Название',
                          ),
                          validator: (value) =>
                              normalizeCaptureTitle(value ?? '').isEmpty
                              ? 'Введите название'
                              : null,
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _body,
                          enabled: !_saving,
                          minLines: 5,
                          maxLines: 14,
                          decoration: const InputDecoration(
                            labelText: 'Текст заметки',
                            alignLabelWithHint: true,
                          ),
                        ),
                        if (widget.shared) ...[
                          const SizedBox(height: 8),
                          const Text(
                            'Полученный текст сохраняется буквально. '
                            'Скрипты и ссылки из других приложений не запускаются.',
                          ),
                        ],
                        if (_error != null) ...[
                          const SizedBox(height: 12),
                          Text(
                            _error!,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        ],
                        const SizedBox(height: 20),
                        FilledButton.icon(
                          onPressed: _saving ? null : _save,
                          icon: _saving
                              ? const SizedBox.square(
                                  dimension: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.save_outlined),
                          label: Text(_saving ? 'Сохранение…' : 'Сохранить'),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
