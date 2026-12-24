import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../core/vault/life_hub.dart';
import '../../core/vault/life_log_export.dart';

typedef LifeLogCsvSaver = Future<String?> Function(Uint8List bytes);
enum _ExportScope { visible, filtered }

Future<String?> _saveLocalCsv(Uint8List bytes) => FilePicker.platform.saveFile(
  dialogTitle: 'Сохранить Лог жизни',
  fileName: 'vellum-life-log.csv',
  type: FileType.custom,
  allowedExtensions: const ['csv'],
  bytes: bytes,
);

/// Only a user-selected, already-filtered snapshot is exported. There is no
/// automatic writing, sharing, syncing, or journal modification.
Future<void> showLifeLogExport(BuildContext context, Iterable<LifeEvent> events, {
  required int visibleCount, required bool Function() isCurrent,
  LifeLogCsvSaver? save,
}) async {
  final snapshot = events.toList(growable: false);
  if (snapshot.isEmpty || !isCurrent()) return;
  final visible = visibleCount.clamp(0, snapshot.length).toInt();
  final scope = await showDialog<_ExportScope>(
    context: context,
    builder: (context) => AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
      scrollable: true,
      title: const Text('Экспорт Лога жизни'),
      content: Text('CSV без шифрования может содержать личные заметки и пути файлов. '
        'Выберите локальное место сохранения.\n\n'
        '${snapshot.length} записей соответствует текущим фильтрам; на экране $visible.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Отмена')),
        if (visible > 0 && visible < snapshot.length)
          TextButton(onPressed: () => Navigator.pop(context, _ExportScope.visible),
            child: Text('Видимые ($visible)')),
        FilledButton(onPressed: () => Navigator.pop(context, _ExportScope.filtered),
          child: Text('Все по фильтру (${snapshot.length})')),
      ],
    ),
  );
  if (scope == null || !context.mounted || !isCurrent()) return;
  final selected = scope == _ExportScope.visible ? snapshot.take(visible) : snapshot;
  try {
    final bytes = Uint8List.fromList(utf8.encode('\uFEFF${lifeLogCsv(selected)}'));
    final destination = await (save ?? _saveLocalCsv)(bytes);
    if (destination != null && context.mounted && isCurrent()) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content: Text('CSV сохранён')));
    }
  } catch (error) {
    if (context.mounted && isCurrent()) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text('Не удалось сохранить CSV: $error')));
    }
  }
}
