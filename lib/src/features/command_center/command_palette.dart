import 'dart:async';

import 'package:flutter/material.dart';
import '../../core/vault/workspace_navigation.dart';

enum WorkspaceCommand {
  note, task, daily, training, collections, lifeLog, analytics, music,
  watch, scan, sync, diagnostics, settings,
}

class WorkspaceSelection {
  const WorkspaceSelection.note(this.notePath) : command = null;
  const WorkspaceSelection.command(this.command) : notePath = null;
  final String? notePath;
  final WorkspaceCommand? command;
}

class _Command {
  const _Command(this.id, this.title, this.subtitle, this.icon);
  final WorkspaceCommand id;
  final String title, subtitle;
  final IconData icon;
}

const _commands = <_Command>[
  _Command(WorkspaceCommand.note, 'Новая заметка', 'Входящие · создать', Icons.note_add_outlined),
  _Command(WorkspaceCommand.task, 'Новая задача', 'Задачи · создать', Icons.add_task),
  _Command(WorkspaceCommand.daily, 'Ежедневник', 'Открыть дневную заметку', Icons.today_outlined),
  _Command(WorkspaceCommand.training, 'Новая тренировка', 'Спорт · записать', Icons.fitness_center),
  _Command(WorkspaceCommand.collections, 'Личные коллекции', 'Растения, пауки, книги, фильмы', Icons.collections_bookmark_outlined),
  _Command(WorkspaceCommand.lifeLog, 'Лог жизни', 'Хронология событий и действий', Icons.timeline),
  _Command(WorkspaceCommand.analytics, 'Аналитика жизни', 'Графики по журналам', Icons.insights_outlined),
  _Command(WorkspaceCommand.music, 'Музыка', 'Музыкальная библиотека', Icons.library_music_outlined),
  _Command(WorkspaceCommand.watch, 'Vellum Watch', 'Часы и импорт здоровья', Icons.watch_outlined),
  _Command(WorkspaceCommand.scan, 'Сканировать QR', 'Открыть карточку по QR-ссылке', Icons.qr_code_scanner),
  _Command(WorkspaceCommand.sync, 'Синхронизация', 'Очередь и конфликты WebDAV', Icons.sync),
  _Command(WorkspaceCommand.diagnostics, 'Диагностика Vault', 'Ссылки, файлы и состояние синхронизации', Icons.health_and_safety_outlined),
  _Command(WorkspaceCommand.settings, 'Настройки', 'Хранилища и параметры', Icons.settings_outlined),
];

Future<WorkspaceSelection?> showCommandPalette(
  BuildContext context, {
  required WorkspaceNavigation navigation,
  required WorkspacePins pins,
  required Future<bool> Function(WorkspacePins) onPinsChanged,
}) => showDialog<WorkspaceSelection>(
  context: context,
  builder: (context) => _CommandPalette(
    navigation: navigation, pins: pins, onPinsChanged: onPinsChanged,
  ),
);

class _CommandPalette extends StatefulWidget {
  const _CommandPalette({required this.navigation, required this.pins,
    required this.onPinsChanged});
  final WorkspaceNavigation navigation;
  final WorkspacePins pins;
  final Future<bool> Function(WorkspacePins) onPinsChanged;

  @override
  State<_CommandPalette> createState() => _CommandPaletteState();
}

class _CommandPaletteState extends State<_CommandPalette> {
  final _query = TextEditingController();
  Timer? _debounce;
  late WorkspacePins _pins = widget.pins;
  String _value = '';
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _debounce?.cancel();
    _query.dispose();
    super.dispose();
  }

  List<_Command> get _matchedCommands {
    final terms = _value.trim().toLowerCase().split(RegExp(r'\s+'))
      .where((part) => part.isNotEmpty).toList();
    return _commands.where((c) => terms.every((t) =>
      '${c.title} ${c.subtitle}'.toLowerCase().contains(t))).toList();
  }

  void _changed(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 110), () {
      if (mounted) setState(() => _value = value);
    });
  }

  void _submit(String text) {
    _debounce?.cancel();
    _value = text;
    final hits = widget.navigation.search(text);
    final commands = _matchedCommands;
    if (hits.isNotEmpty) {
      Navigator.pop(context, WorkspaceSelection.note(hits.first.note.document.path));
    } else if (commands.length == 1) {
      Navigator.pop(context, WorkspaceSelection.command(commands.single.id));
    } else {
      setState(() {});
    }
  }

  Future<void> _togglePin(String path) async {
    if (_saving) return;
    final next = _pins.toggle(path);
    setState(() { _saving = true; _error = null; });
    var ok = false;
    try {
      ok = await widget.onPinsChanged(next);
    } catch (_) {
      ok = false;
    }
    if (!mounted) return;
    setState(() {
      if (ok) { _pins = next; } else { _error = 'Не удалось сохранить избранное'; }
      _saving = false;
    });
  }

  Widget _noteRow(WorkspaceHit hit) {
    final note = hit.note, path = hit.note.document.path;
    final pinned = _pins.paths.contains(path);
    return ListTile(
      leading: Icon(pinned ? Icons.push_pin_outlined : Icons.description_outlined),
      title: Text(note.title, maxLines: 2, overflow: TextOverflow.ellipsis),
      subtitle: Text(hit.context.isEmpty ? path : '$path\n${hit.context}',
          maxLines: 2, overflow: TextOverflow.ellipsis),
      trailing: IconButton(
        tooltip: pinned ? 'Убрать из избранного' : 'В избранное',
        icon: Icon(pinned ? Icons.star : Icons.star_border),
        onPressed: _saving ? null : () => _togglePin(path),
      ),
      onTap: () => Navigator.pop(context, WorkspaceSelection.note(path)),
    );
  }

  Widget _heading(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 12, 12, 2),
    child: Text(text, style: Theme.of(context).textTheme.labelLarge),
  );

  @override
  Widget build(BuildContext context) {
    final narrow = MediaQuery.sizeOf(context).width < 440;
    final hits = _value.trim().isEmpty
      ? [for (final path in _pins.paths)
          if (widget.navigation.noteAt(path) != null)
            WorkspaceHit(widget.navigation.noteAt(path)!, 0, '')]
      : widget.navigation.search(_value);
    final commands = _matchedCommands;
    final rows = <Widget>[
      if (hits.isNotEmpty) _heading(_value.trim().isEmpty ? 'Избранное' : 'Заметки'),
      ...hits.map(_noteRow),
      if (commands.isNotEmpty) _heading('Команды'),
      for (final c in commands)
        ListTile(
          leading: Icon(c.icon),
          title: Text(c.title, maxLines: 2, overflow: TextOverflow.ellipsis),
          subtitle: Text(c.subtitle, maxLines: 2, overflow: TextOverflow.ellipsis),
          onTap: () => Navigator.pop(context, WorkspaceSelection.command(c.id)),
        ),
      if (hits.isEmpty && commands.isEmpty)
        const Padding(padding: EdgeInsets.all(24),
          child: Center(child: Text('Ничего не найдено'))),
    ];
    return Dialog(
      insetPadding: EdgeInsets.symmetric(horizontal: narrow ? 8 : 32, vertical: 16),
      child: SizedBox(
        width: 680, height: 620,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 8, 4),
              child: Row(children: [
                Expanded(child: Text('Командный центр',
                  style: Theme.of(context).textTheme.titleLarge,
                  maxLines: 2)),
                IconButton(tooltip: 'Закрыть', icon: const Icon(Icons.close),
                  onPressed: () => Navigator.pop(context)),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
              child: TextField(
                controller: _query,
                autofocus: !narrow,
                textInputAction: TextInputAction.search,
                onChanged: _changed,
                onSubmitted: _submit,
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  hintText: 'Заметка или команда',
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Text('Локальный поиск · #тег · path:папка',
                maxLines: 2,
                style: Theme.of(context).textTheme.bodySmall),
            ),
            if (_error != null)
              Padding(padding: const EdgeInsets.all(8), child: Text(_error!)),
            const Divider(height: 12),
            Expanded(child: ListView.builder(itemCount: rows.length,
              itemBuilder: (_, index) => rows[index])),
          ],
        ),
      ),
    );
  }
}
