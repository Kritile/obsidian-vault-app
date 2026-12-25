import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:intl/intl.dart';

import '../../app/sync_controller.dart';
import '../../app/vault_controller.dart';
import '../crypto/encrypted_object_store.dart';
import 'vault_models.dart';
import 'tomorrow_plan.dart';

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

  static String canonicalPath(DateTime date) =>
      'Daily/${DateFormat('dd MMMM yyyy', 'en').format(date)}.md';

  static bool matchesDate(ParsedNote note, DateTime date) {
    if (note.type != VaultEntityType.daily) return false;
    final value = note.date;
    if (value != null) {
      return value.year == date.year && value.month == date.month &&
          value.day == date.day;
    }
    final rawDate = note.frontmatter['date'] ?? note.frontmatter['created'];
    return (rawDate == null || rawDate.toString().trim().isEmpty) &&
        note.document.path == canonicalPath(date);
  }

  /// Include an occupied canonical path even when its metadata disagrees.
  /// Never create another file or edit an arbitrary candidate in that case.
  static List<ParsedNote> candidatesForDate(Iterable<ParsedNote> notes, DateTime date) =>
      notes.where((note) => note.document.path == canonicalPath(date) ||
          matchesDate(note,date)).toList(growable:false);

  static String metricValue(ParsedNote note, String key) =>
      note.frontmatter[key]?.toString().trim() ?? '';

  static const metricLabels = <String,String>{
    'step':'Шаги', 'sleep':'Сон, часы', 'calories':'Калории',
  };

  static String? metricError(String key, String input) {
    final value = input.trim();
    if (value.isEmpty) return null;
    if (key == 'sleep') {
      final hours = double.tryParse(value.replaceAll(',','.'));
      if (hours == null || !hours.isFinite || hours < 0 || hours > 24) {
        return 'Введите число от 0 до 24';
      }
    } else {
      final number = int.tryParse(value);
      if (number == null || number < 0) return 'Введите неотрицательное целое число';
    }
    return null;
  }

  static Object? _metricTyped(String key, String value) {
    if (value.trim().isEmpty) return null;
    return key == 'sleep'
        ? double.parse(value.trim().replaceAll(',','.'))
        : int.parse(value.trim());
  }

  static bool _sameMetric(String key, String a, String b) {
    if (a == b) return true;
    if (metricError(key,a) != null || metricError(key,b) != null) return false;
    return _metricTyped(key,a) == _metricTyped(key,b);
  }

  /// Keep changes outside the selected plan section on a revision race.
  Future<void> updateTomorrowPlan({
    required DateTime date,
    required ParsedNote original,
    required String body,
    required EncryptedObjectStore expectedStore,
    void Function()? ensureAvailable,
  })async{
    if(!matchesDate(original,date))throw StateError('Дата заметки не совпадает');
    final path=original.document.path;
    final initial=tomorrowPlanSection(original.document.text);
    if(initial.problem!=null)throw StateError(initial.problem!);
    final desired=normalizeTomorrowBody(body);
    final error=tomorrowBodyError(desired,initial.level);
    if(error!=null)throw ArgumentError(error);
    void guard(){
      _store(expectedStore);ensureAvailable?.call();
      final candidates=candidatesForDate(vault.index.notes,date);
      if(candidates.length!=1||candidates.single.document.path!=path||!matchesDate(candidates.single,date)){
        throw StateError('Ежедневная заметка не определена однозначно');
      }
    }
    guard();
    if(desired==initial.text)return;
    for(var attempt=0;attempt<5;attempt++){
      guard();
      final live=await vault.read(path);
      guard();
      if(live==null||live.remoteOnly||live.metadataOnly)throw StateError('Сначала загрузите ежедневную заметку');
      if(!matchesDate(vault.parser.validate(live),date))throw StateError('Дата заметки изменилась');
      final current=tomorrowPlanSection(live.text);
      if(current.problem!=null)throw StateError(current.problem!);
      if(current.text==desired)return;
      if(!initial.sameRevision(current)){
        throw StateError('План на завтра уже изменился. Откройте форму заново.');
      }
      final source=writeTomorrowPlan(live.text,current,desired);
      if(source==live.text)return;
      final hash=live.contentHash??base64UrlEncode((await Sha256().hash(live.bytes)).bytes);
      guard();
      try{
        await sync.saveEditedNoteQueued(path,source,expectedHash:hash,expectedStore:expectedStore);
        return;
      }on NoteRevisionChanged{
        // Re-read and compare only the exact target section before retry.
      }
    }
    throw StateError('Ежедневник меняется на другом устройстве. Повторите запись позже.');
  }

  /// Direct checkbox completion in the unique, exact daily plan section.
  Future<void> toggleTomorrowTask({
    required DateTime date,required ParsedNote original,required TomorrowPlanTask task,
    required bool completed,required EncryptedObjectStore expectedStore,void Function()? ensureAvailable,
  })async{
    if(!matchesDate(original,date))throw StateError('Дата заметки не совпадает');
    final path=original.document.path;
    final initial=tomorrowPlanSection(original.document.text);
    final desired=toggleTomorrowPlanTask(original.document.text,initial,task,completed);
    final desiredSection=tomorrowPlanSection(desired);
    void guard(){
      _store(expectedStore);ensureAvailable?.call();
      final candidates=candidatesForDate(vault.index.notes,date);
      if(candidates.length!=1||candidates.single.document.path!=path||!matchesDate(candidates.single,date)){
        throw StateError('Ежедневная заметка не определена однозначно');
      }
    }
    guard();
    if(desired==original.document.text)return;
    for(var attempt=0;attempt<5;attempt++){
      guard();
      final live=await vault.read(path);
      guard();
      if(live==null||live.remoteOnly||live.metadataOnly)throw StateError('Сначала загрузите ежедневную заметку');
      if(!matchesDate(vault.parser.validate(live),date))throw StateError('Дата заметки изменилась');
      final current=tomorrowPlanSection(live.text);
      if(current.problem!=null)throw StateError(current.problem!);
      if(desiredSection.sameRevision(current))return;
      if(!initial.sameRevision(current))throw StateError('План изменился. Проверьте пункты заново.');
      final source=toggleTomorrowPlanTask(live.text,current,task,completed);
      final hash=live.contentHash??base64UrlEncode((await Sha256().hash(live.bytes)).bytes);
      guard();
      try{
        await sync.saveEditedNoteQueued(path,source,expectedHash:hash,expectedStore:expectedStore);
        return;
      }on NoteRevisionChanged{
        // Only a still-identical target section can be retried after a race.
      }
    }
    throw StateError('Ежедневник меняется на другом устройстве. Повторите запись позже.');
  }

  /// Only explicitly changed fields are patched. An unrelated newer edit
  /// (including work text or imported metrics) survives a revision race.
  Future<void> updateMetrics({
    required DateTime date,
    required ParsedNote original,
    required Map<String,String> changes,
    required EncryptedObjectStore expectedStore,
    void Function()? ensureAvailable,
  }) async {
    final patch = <String,Object?>{};
    for (final entry in changes.entries) {
      if (!metricLabels.containsKey(entry.key)) throw ArgumentError('Неизвестный показатель');
      final error = metricError(entry.key,entry.value);
      if (error != null) throw ArgumentError(error);
      if (!_sameMetric(entry.key,metricValue(original,entry.key),entry.value.trim())) {
        patch[entry.key] = _metricTyped(entry.key,entry.value);
      }
    }
    if (!matchesDate(original,date)) throw StateError('Дата заметки не совпадает');
    final path = original.document.path;
    void guard() {
      _store(expectedStore);
      ensureAvailable?.call();
      final candidates = candidatesForDate(vault.index.notes,date);
      if (candidates.length != 1 || candidates.single.document.path != path ||
          !matchesDate(candidates.single,date)) {
        throw StateError('Ежедневная заметка не определена однозначно');
      }
    }
    guard();
    if (patch.isEmpty) return;
    for (var attempt=0;attempt<5;attempt++) {
      guard();
      final live = await vault.read(path);
      guard();
      if (live == null || live.remoteOnly || live.metadataOnly) {
        throw StateError('Сначала загрузите ежедневную заметку');
      }
      final current = vault.parser.validate(live);
      if (!matchesDate(current,date)) throw StateError('Дата заметки изменилась');
      var source = live.text;
      for (final entry in patch.entries) {
        final key = entry.key;
        final currentValue = metricValue(current,key);
        final desired = entry.value?.toString() ?? '';
        if (_sameMetric(key,currentValue,desired)) continue;
        if (!_sameMetric(key,currentValue,metricValue(original,key))) {
          throw StateError('${metricLabels[key]}: значение уже изменилось. Откройте форму заново.');
        }
        source = vault.parser.updateFrontmatter(source,[key],entry.value);
      }
      if (source == live.text) return;
      final hash = live.contentHash ?? base64UrlEncode((await Sha256().hash(live.bytes)).bytes);
      guard();
      try {
        await sync.saveEditedNoteQueued(path,source,expectedHash:hash,expectedStore:expectedStore);
        return;
      } on NoteRevisionChanged {
        // Retry only after comparing edited fields against the original.
      }
    }
    throw StateError('Ежедневник меняется на другом устройстве. Повторите запись позже.');
  }

  Future<void> updateWorkEntry({
    required WorkEntry original,
    required String description,
    required double hours,
    required List<String> projects,
    required EncryptedObjectStore expectedStore,
    void Function()? ensureAvailable,
  }) async {
    final name=description.trim();
    final tags=projects.map((item)=>item.trim().replaceAll(' ','-')).toList();
    if(name.isEmpty || RegExp(r'[\r\n]').hasMatch(name) ||
        !hours.isFinite || hours<=0 || hours>1000000000 ||
        double.parse(hours.toStringAsFixed(2))!=hours ||
        tags.any((tag)=>!RegExp(r'^[\p{L}\p{N}_-]+$',unicode:true).hasMatch(tag))) {
      throw ArgumentError('Укажите описание, положительные часы (до двух знаков) и корректные теги проектов');
    }
    final path=original.sourcePath;
    final codec=vault.workCodec;
    if(!codec.canEdit(original)) throw StateError('Откройте исходную заметку для правки этой записи');
    final raw=original.sourceLine!;
    final encoded=codec.encode(name,hours,tags);
    final parsed=codec.parse(encoded,path:path,date:original.date);
    if(parsed==null || parsed.description!=name || parsed.hours!=hours ||
        parsed.projects.join('\u0000')!=tags.join('\u0000')) {
      throw ArgumentError('Описание и теги должны однозначно читаться как запись о работе');
    }
    final prefix=raw.substring(0,raw.length-raw.trimLeft().length);
    final suffix=raw.substring(raw.trimRight().length);
    final replacement='$prefix$encoded$suffix';
    void guard(){
      _store(expectedStore);
      ensureAvailable?.call();
      final note=vault.index.byPath(path);
      if(note==null || !matchesDate(note,original.date)) {
        throw StateError('Исходная ежедневная заметка изменилась');
      }
    }
    for(var attempt=0;attempt<5;attempt++){
      guard();
      final live=await vault.read(path);
      guard();
      if(live==null || live.remoteOnly || live.metadataOnly) throw StateError('Сначала загрузите заметку');
      if(!matchesDate(vault.parser.validate(live),original.date)) throw StateError('Дата заметки изменилась');
      final source=vault.parser.replaceUniqueSectionLine(live.text,'Что было сделано',raw,replacement);
      if(source==live.text) return;
      final hash=live.contentHash??base64UrlEncode((await Sha256().hash(live.bytes)).bytes);
      guard();
      try{
        await sync.saveEditedNoteQueued(path,source,expectedHash:hash,expectedStore:expectedStore);
        return;
      } on NoteRevisionChanged {
        // Re-read and retry only if the exact original line is still unique.
      }
    }
    throw StateError('Запись меняется на другом устройстве. Повторите позже.');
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

  String _path(DateTime date) => canonicalPath(date);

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
