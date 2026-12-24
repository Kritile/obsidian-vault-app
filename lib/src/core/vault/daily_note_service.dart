import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:intl/intl.dart';

import '../../app/sync_controller.dart';
import '../../app/vault_controller.dart';
import '../crypto/encrypted_object_store.dart';
import 'vault_models.dart';

import '../../shared/app_log.dart';
import 'vault_creation_support.dart';

final class DailyNoteService extends VaultCreationService {
  DailyNoteService(VaultController vault, this.sync) : super(vault,sync.saveNote);
  final SyncController sync;

  EncryptedObjectStore _store([EncryptedObjectStore? expected]) {
    if (!vault.ready || (expected != null && !identical(vault.store,expected))) {
      throw StateError('Хранилище было переключено');
    }
    return vault.store;
  }

  Future<void> addWorkEntry({
    required DateTime date,
    required String description,
    required double hours,
    required List<String> projects,
    EncryptedObjectStore? expectedStore,
  }) async {
    if (description.trim().isEmpty || !hours.isFinite || hours <= 0) {
      throw ArgumentError('Укажите выполненную работу и положительное количество часов');
    }
    final store = _store(expectedStore);
    final path = _path(date);
    final line = vault.workCodec.encode(description.trim().replaceAll(RegExp(r'[\r\n]+'), ' '), hours, projects);
    for (var attempt=0;attempt<5;attempt++) {
      _store(store);
      final current = await vault.read(path);
      _store(store);
      if (current?.remoteOnly == true || current?.metadataOnly == true) {
        throw StateError('Сначала загрузите ежедневную заметку');
      }
      var source = current?.text ?? await _templateFromVault(date);
      _store(store);
      final oldSection = vault.parser.readSection(source, 'Что было сделано');
      source = vault.parser.replaceSection(
        source, 'Что было сделано',
        '${oldSection.trimRight()}${oldSection.trim().isEmpty ? '' : '\n'}$line',
      );
      try {
        if (current == null) {
          await sync.saveNewNoteIfAbsent(path,source,expectedStore:store);
        } else {
          final hash = current.contentHash ?? base64UrlEncode((await Sha256().hash(current.bytes)).bytes);
          _store(store);
          await sync.saveEditedNote(path,source,expectedHash:hash,expectedStore:store);
        }
        return;
      } on NoteRevisionChanged {
        // This revision was not written. Re-read and append to the newer one.
      }
    }
    throw StateError('Ежедневник меняется на другом устройстве. Повторите запись позже.');
  }

  Future<String> create({
    required DateTime date,
    String steps = '',
    String sleep = '',
    String calories = '',
    String completed = '',
    String tomorrow = '',
    EncryptedObjectStore? expectedStore,
    void Function()? ensureAvailable,
  }) async {
    steps = _integerMetric(steps, 'Шаги');
    calories = _integerMetric(calories, 'Калории');
    final normalizedSleep = sleep.trim().replaceAll(',', '.');
    if (normalizedSleep.isNotEmpty) {
      final hours = double.tryParse(normalizedSleep);
      if (hours == null || !hours.isFinite || hours < 0 || hours > 24) {
        throw ArgumentError('Укажите длительность сна от 0 до 24 часов');
      }
      sleep = hours.toString();
    } else {
      sleep = '';
    }
    final store = _store(expectedStore);
    final path = _path(date);
    if (await vault.read(path) != null) {
      _store(store);
      if ([steps,sleep,calories,completed,tomorrow].any((value)=>value.trim().isNotEmpty)) {
        throw StateError('Ежедневная заметка уже существует; введённые данные не записаны');
      }
      return path;
    }
    var source = await _templateFromVault(date);
    _store(store);
    if (steps.trim().isNotEmpty) {
      source = vault.parser.updateFrontmatter(source, ['step'], steps.trim());
    }
    if (sleep.trim().isNotEmpty) {
      source = vault.parser.updateFrontmatter(source, ['sleep'], sleep.trim());
    }
    if (calories.trim().isNotEmpty) {
      source = vault.parser.updateFrontmatter(source, [
        'calories',
      ], calories.trim());
    }
    if (completed.trim().isNotEmpty) {
      source = vault.parser.replaceSection(
        source,
        'Что было сделано',
        completed.trim(),
      );
    }
    if (tomorrow.trim().isNotEmpty) {
      source = vault.parser.replaceSection(
        source,
        'Что нужно сделать завтра',
        tomorrow.trim(),
      );
    }
    ensureAvailable?.call();
    await sync.saveNewNoteIfAbsent(path,source,expectedStore:store);
    return path;
  }

  String _integerMetric(String value, String label) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return '';
    final number = int.tryParse(trimmed);
    if (number == null || number < 0) {
      throw ArgumentError('$label: укажите неотрицательное целое число');
    }
    return number.toString();
  }

  String _path(DateTime date) =>
      'Daily/${DateFormat('dd MMMM yyyy', 'en').format(date)}.md';

  Future<String> _templateFromVault(DateTime date) async {
    final template = await vault.read('Templates/Daily note.md');
    if (template == null) return _defaultTemplate(date);
    final body = template.text.replaceFirst(RegExp(r'^<%\*[\s\S]*?-%>\s*'), '');
    AppLog.debug('Daily', 'Использован шаблон Templates/Daily note.md');
    return '''---
tags: [Ежедневник]
created: ${DateFormat('yyyy-MM-dd').format(date)}
week: "${_isoWeek(date)}"
step:
sleep:
calories:
---

$body''';
  }

  String _defaultTemplate(DateTime date) =>
      '''---
tags:
  - Ежедневник
created: ${DateFormat('yyyy-MM-dd').format(date)}
week: "${_isoWeek(date)}"
step:
sleep:
calories:
---

# ${DateFormat('d MMMM yyyy', 'ru').format(date)}

### Что было сделано

### Что нужно сделать завтра

### Тренировки

```dataviewjs
await dv.view("Resources/Scripts/training-card");
```
''';

  String _isoWeek(DateTime date) {
    final thursday = date.add(Duration(days: 4 - date.weekday));
    final firstThursday = DateTime(thursday.year, 1, 4);
    final week =
        1 +
        thursday
                .difference(
                  firstThursday.subtract(
                    Duration(days: firstThursday.weekday - 1),
                  ),
                )
                .inDays ~/
            7;
    return '${thursday.year}-W${week.toString().padLeft(2, '0')}';
  }

}
