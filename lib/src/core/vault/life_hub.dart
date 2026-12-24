import 'dart:convert';

import 'vault_models.dart';
import 'reading_progress.dart';

const careJournalPath = 'Areas/Паукообразные/Журнал ухода.md';
const actionJournalFolder = 'Resources/Журнал действий';
const lifeEventsFolder = 'Resources/Лог жизни/События';
const lifeTechnicalFolder = 'Resources/Лог жизни/Технические';
const musicFolder = 'Areas/Музыкальная библиотека';
const musicSnapshotPath = '$musicFolder/Echo Mini.json';

class LifeSection {
  const LifeSection(
    this.key,
    this.title,
    this.folder,
    this.groupKey,
    this.fields, [
    this.actions = const [],
  ]);
  final String key, title, folder, groupKey;
  final List<String> fields, actions;

  bool includes(ParsedNote note) {
    final path = note.document.path;
    if (!path.startsWith('$folder/') ||
        path.split('/').last.startsWith('00 — ') ||
        path.split('/').last.startsWith('_') ||
        note.frontmatter['type'] == 'collection-dashboard') {
      return false;
    }
    if (key == 'plants') {
      return note.frontmatter['type'] == 'plant' ||
          note.frontmatter['Латинское название'] != null ||
          note.frontmatter['latin'] != null;
    }
    if (key == 'arachnids') return note.frontmatter['type'] == 'specimen';
    if (key == 'training') return note.frontmatter['type'] == 'training-log';
    return true;
  }
}

const lifeSections = <LifeSection>[
  LifeSection(
    'arachnids',
    'Паукообразные',
    'Areas/Паукообразные/Животные',
    'species',
    ['id', 'species', 'sex', 'life_stage', 'size', 'status'],
  ),
  LifeSection(
    'plants',
    'Растения',
    'Areas/Растения',
    'status',
    [
      'species',
      'Латинское название',
      'latin',
      'status',
      'lighting',
      'location',
    ],
    ['Полил', 'Опрыскал', 'Удобрил', 'Пересадил', 'Наблюдение'],
  ),
  LifeSection(
    'books',
    'Книги',
    'Areas/Книги',
    'status',
    ['author', 'year', 'genres', 'status'],
    ['Начал читать', 'Прочитал', 'Отложил', 'Заметка'],
  ),
  LifeSection(
    'films',
    'Фильмы',
    'Areas/Фильмы',
    'status',
    ['year', 'genre', 'director', 'status'],
    ['Посмотрел', 'В планах', 'Заметка'],
  ),
  LifeSection(
    'tea',
    'Чай',
    'Areas/Чай',
    'category',
    ['category', 'origin', 'weight', 'taste'],
    ['Заварил', 'Попробовал', 'Пополнение', 'Заметка'],
  ),
  LifeSection(
    'recipes',
    'Рецепты',
    'Areas/Recipes',
    'difficulty',
    ['category', 'total_time', 'difficulty', 'servings', 'equipment'],
    ['Приготовил', 'Заметка'],
  ),
  LifeSection(
    'models',
    '3D-модели',
    'Areas/3D принтер/Модели',
    'archived',
    ['has_file', 'archived', 'created'],
    ['Напечатал', 'Тест посадки', 'Доработка', 'Заметка'],
  ),
  LifeSection('printing', '3D-печать', 'Areas/3D принтер', 'type', [
    'type',
    'created',
  ]),
  LifeSection(
    'spanish',
    'Испанский',
    'Areas/Languages/Español',
    'type',
    ['word', 'part_of_speech', 'status', 'type'],
    ['Повторил', 'Выучил', 'Заметка'],
  ),
  LifeSection('training', 'Тренировки', 'Areas/Health/Traning', 'sport', [
    'sport',
    'date',
    'metrics.duration',
    'assessment.load',
  ]),
  LifeSection('medicine', 'Аптечка', 'Areas/Аптечка', '', [
    'created',
    'updated',
    'tags',
  ]),
  LifeSection('pressure', 'Дневник давления', 'Areas/Давление/Дневник АД', '', [
    'morning_systolic',
    'morning_diastolic',
    'morning_pulse',
    'evening_systolic',
    'evening_diastolic',
    'evening_pulse',
  ]),
  LifeSection(
    'tools',
    'Инструменты',
    'Areas/Librays&App',
    'type',
    ['type', 'tags', 'created'],
    ['Использовал', 'Заметка'],
  ),
  LifeSection('reports', 'Отчёты', 'Resources/Reports', 'type', [
    'type',
    'date',
    'period',
  ]),
  LifeSection('inbox', 'Входящие', 'Входящие', '', ['created', 'tags']),
  LifeSection('health', 'Здоровье', 'Areas/Health/Health control', 'type', [
    'created',
    'type',
  ]),
];

const careActions = <String>[
  'Корм предложен',
  'Корм принят',
  'Отказ от корма',
  'Остатки корма удалены',
  'Долита вода',
  'Вода проверена',
  'Грунт увлажнён',
  'Опрыскивание',
  'Линька замечена',
  'Наблюдение',
  'Пересадка',
  'Крышка проверена',
  'Другое',
];

String lifeText(Object? value) => switch (value) {
  null => '',
  final List values => values.map(lifeText).join(', '),
  _ => value.toString(),
};

Object? lifeField(ParsedNote note, String key) {
  Object? value = note.frontmatter;
  for (final item in key.split('.')) {
    if (value is! Map) return null;
    value = value[item];
  }
  return value;
}

String lifeTitle(ParsedNote note) {
  for (final field in ['title', 'name', 'Название', 'word']) {
    final v = lifeText(note.frontmatter[field]).trim();
    if (v.isNotEmpty) return v;
  }
  return note.title;
}

String lifeDay(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
String lifeLocalTime(DateTime d) =>
    '${lifeDay(d)}T${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
String lifeMarkdown(
  Map<String, Object?> properties,
  String title, [
  String body = '',
]) =>
    '---\n${properties.entries.map((e) => '${e.key}: ${jsonEncode(e.value)}').join('\n')}\n---\n\n# $title\n\n$body\n';

String lifeNewId(DateTime now, {String prefix = ''}) =>
    '$prefix${now.microsecondsSinceEpoch.toRadixString(36)}';

String lifeUri(String vault, String path) =>
    'obsidian://open?vault=${Uri.encodeComponent(vault)}&file=${Uri.encodeComponent(path.replaceFirst(RegExp(r'\.md$', caseSensitive: false), ''))}';

bool validCollectionLabelId(String value) =>
    RegExp(r'^[A-Za-z0-9][A-Za-z0-9._-]{0,63}$').hasMatch(value);

({String collection, String id})? collectionLabelIdentity(ParsedNote note) {
  final id = lifeText(note.frontmatter['id']);
  if (!note.document.isMarkdown || !validCollectionLabelId(id)) return null;
  for (final section in lifeSections) {
    if ((section.key == 'arachnids' || section.key == 'plants') && section.includes(note)) {
      return (collection: section.key, id: id);
    }
  }
  return null;
}

/// Standard Obsidian path URI by default. Optional ID metadata is only
/// interpreted by Vellum; we keep the ordinary file path in either mode.
String lifeLabelUri(String vault, ParsedNote note, {bool stableId = false}) {
  final path = lifeUri(vault, note.document.path);
  if (!stableId) return path;
  final identity = collectionLabelIdentity(note);
  if (identity == null) return path;
  return '$path&vellum_id=${Uri.encodeComponent(identity.id)}&vellum_section=${identity.collection}';
}

class LifeEvent {
  const LifeEvent({
    required this.type,
    required this.title,
    required this.path,
    required this.date,
    this.hasTime = false,
    this.detail = '',
    this.recordPath,
    this.targetId,
  });
  final String type, title, path, detail;
  final String? recordPath;
  final String? targetId;
  final DateTime date;
  final bool hasTime;
  /// Actual Markdown record, as distinct from the object it describes.
  String get sourcePath => recordPath ?? path;
}

DateTime? _date(Object? x) {
  final s = lifeText(x).trim();
  final dot = RegExp(r'^(\d{2})\.(\d{2})\.(\d{4})$').firstMatch(s);
  final input = dot == null ? s : '${dot[3]}-${dot[2]}-${dot[1]}';
  final day=RegExp(r'^(\d{4})-(\d{2})-(\d{2})(?:$|[ T])').firstMatch(input);
  if(day==null)return null;
  final year=int.parse(day[1]!),month=int.parse(day[2]!),dayOfMonth=int.parse(day[3]!);
  final calendar=DateTime.utc(year,month,dayOfMonth);
  if(calendar.year!=year||calendar.month!=month||calendar.day!=dayOfMonth)return null;
  if(input.length>10){
    final clock=RegExp(r'^\d{4}-\d{2}-\d{2}[ T](\d{2}):(\d{2})(?::(\d{2})(?:[.,]\d+)?)?(?:\s*(?:[Zz]|[+-](\d{2})(?::?(\d{2}))?))?$').firstMatch(input);
    if(clock==null||int.parse(clock[1]!)>23||int.parse(clock[2]!)>59||
       int.parse(clock[3]??'0')>59||int.parse(clock[4]??'0')>23||
       int.parse(clock[5]??'0')>59){return null;}
  }
  return DateTime.tryParse(input.replaceFirst(' ', 'T'))?.toLocal();
}

bool _hasTime(Object? x) =>
    RegExp(r'^\d{4}-\d{2}-\d{2}[ T]\d{2}:\d{2}').hasMatch(lifeText(x));
LifeEvent? _event(
  String type,
  String title,
  String path,
  Object? when, [
  String detail = '',
  String? recordPath,
  String? targetId,
]) {
  final d = _date(when);
  return d == null
      ? null
      : LifeEvent(
          type: type,
          title: title,
          path: path,
          date: d,
          hasTime: _hasTime(when),
          detail: detail,
          recordPath: recordPath,
          targetId: targetId,
        );
}

bool lifeExcluded(String path, [Iterable<String> extra = const []]) {
  final normalized = path.toLowerCase();
  const blocked = [
    'archive/',
    '.obsidian/',
    '.git/',
    '.trash/',
    'templates/',
    'resources/scripts/',
    'resources/plugins/',
    'resources/media/',
    'resources/database/',
    'resources/zotero/',
    'resources/excalidraw/',
    'excalidraw/',
    'scripts/',
    'settings/',
  ];
  if (blocked.any(normalized.startsWith) ||
      RegExp(
        r'(^|/)(creditinals|credentials|secrets)(/|$)',
        caseSensitive: false,
      ).hasMatch(path)) {
    return true;
  }
  return extra.any((p) {
    final prefix = p.trim().toLowerCase().replaceFirst(RegExp(r'/+$'), '');
    return prefix.isNotEmpty &&
        (normalized == prefix || normalized.startsWith('$prefix/'));
  });
}

List<String>? lifeTableCells(String line) {
  final t = line.trim();
  if (!t.startsWith('|')) return null;
  final cells = <String>[];
  var cell = StringBuffer();
  var wiki = false;
  for (var i = 1; i < t.length; i++) {
    final c = t[i];
    if (c == r'\' && i < t.length - 1) {
      cell.write(c);
      cell.write(t[++i]);
      continue;
    }
    if (t.startsWith('[[', i)) {
      wiki = true;
      cell.write('[[');
      i++;
      continue;
    }
    if (t.startsWith(']]', i)) {
      wiki = false;
      cell.write(']]');
      i++;
      continue;
    }
    if (c == '|' && !wiki) {
      cells.add(cell.toString().trim());
      cell = StringBuffer();
      continue;
    }
    cell.write(c);
  }
  if (cell.toString().trim().isNotEmpty) cells.add(cell.toString().trim());
  return cells;
}

String _unescape(String s) =>
    s.replaceAllMapped(RegExp(r'\\([\\|\[\]<>*_~`])'), (m) => m[1]!).trim();
String _escape(String s) => s
    .replaceAll(RegExp(r'[\r\n]+'), ' · ')
    .replaceAllMapped(RegExp(r'[\\|\[\]<>*_~`]'), (m) => '\\${m[0]}')
    .trim();
int _journalStart(List<String> lines) {
  for (var i = 0; i < lines.length - 1; i++) {
    final a = lifeTableCells(lines[i]), b = lifeTableCells(lines[i + 1]);
    if (a?.length == 5 &&
        a![0] == 'Дата' &&
        a[2] == 'Событие' &&
        b?.length == 5 &&
        b!.every((x) => RegExp(r'^:?-{3,}:?$').hasMatch(x))) {
      return i;
    }
  }
  return -1;
}

List<LifeEvent> readCareJournal(String source) {
  final lines = source.split(RegExp(r'\r?\n'));
  final start = _journalStart(lines);
  if (start < 0) return [];
  final result = <LifeEvent>[];
  for (var i = start + 2; i < lines.length; i++) {
    final c = lifeTableCells(lines[i]);
    if (c?.length != 5) break;
    if (c![0].isEmpty || c[2].isEmpty) continue;
    final target = _unescape(c[1]);
    final match = RegExp(r'\[\[([^\]]+)\]\]').firstMatch(target);
    final ref = match?[1]?.split('|');
    final path = ref == null
        ? careJournalPath
        : (ref.first.endsWith('.md') ? ref.first : '${ref.first}.md');
    final details = [
      _unescape(c[3]),
      _unescape(c[4]),
    ].where((x) => x.isNotEmpty && x != '—').join(' · ');
    final event = _event(
      'care',
      '${_unescape(c[2])} · ${ref != null && ref.length > 1 ? ref[1] : target}',
      path,
      _unescape(c[0]),
      details,
      careJournalPath,
      ref!=null&&ref.length==2&&validCollectionLabelId(ref[1])?ref[1]:null,
    );
    if (event != null) result.add(event);
  }
  return result;
}

String appendCareJournal(
  String source, {
  required String path,
  required String id,
  required String action,
  required DateTime at,
  String result = '',
  String comment = '',
}) {
  if (!careActions.contains(action) ||
      RegExp(r'[\[\]|\r\n]').hasMatch(path) ||
      RegExp(r'[\[\]|\r\n]').hasMatch(id)) {
    throw ArgumentError('Некорректная запись ухода');
  }
  final lines = source.split(RegExp(r'\r?\n'));
  final start = _journalStart(lines);
  if (start < 0) throw StateError('Исходная таблица ухода не найдена');
  var end = start + 2;
  while (end < lines.length && lifeTableCells(lines[end])?.length == 5) {
    end++;
  }
  final link = '[[${path.replaceFirst(RegExp(r'\.md$'), '')}\\|$id]]';
  lines.insert(
    end,
    '| ${lifeLocalTime(at)} | $link | ${_escape(action)} | ${result.trim().isEmpty ? '—' : _escape(result)} | ${comment.trim().isEmpty ? '—' : _escape(comment)} |',
  );
  return lines.join(source.contains('\r\n') ? '\r\n' : '\n');
}


/// Suggest a merge only when both sides strictly append care-table rows to
/// the same baseline. Any prior-row, header, footer or formatting edit leaves
/// the conflict for the user. No writes or automatic resolution occur here.
String? suggestAppendOnlyCareMerge(String base, String local, String remote) {
  final newline = _careNewline(base);
  if (newline == null || _careNewline(local) != newline ||
      _careNewline(remote) != newline) {
    return null;
  }
  final b = _careTable(base, newline);
  final l = _careTable(local, newline);
  final r = _careTable(remote, newline);
  if (b == null || l == null || r == null ||
      !_sameLines(b.prefix, l.prefix) || !_sameLines(b.prefix, r.prefix) ||
      !_sameLines(b.tail, l.tail) || !_sameLines(b.tail, r.tail) ||
      l.rows.length < b.rows.length || r.rows.length < b.rows.length ||
      !_sameLines(b.rows, l.rows.take(b.rows.length).toList()) ||
      !_sameLines(b.rows, r.rows.take(b.rows.length).toList())) {
    return null;
  }
  final localAdded = l.rows.skip(b.rows.length).toList();
  final remoteAdded = r.rows.skip(b.rows.length).toList();
  if (![...localAdded, ...remoteAdded].every(_validAddedCareRow)) return null;
  final mergedRows = [...b.rows, ...remoteAdded];
  final known = <String, int>{};
  for (final row in remoteAdded) { known[row] = (known[row] ?? 0) + 1; }
  final seen = <String, int>{};
  for (final row in localAdded) {
    final count = seen.update(row, (value) => value + 1, ifAbsent: () => 1);
    // Exact duplicated additions are shared, but intentional multiplicity
    // within either branch is preserved.
    if (count > (known[row] ?? 0)) mergedRows.add(row);
  }
  return [...b.prefix, ...mergedRows, ...b.tail].join(newline);
}

String? _careNewline(String source) {
  if (!source.contains('\r')) return '\n';
  final remainder = source.replaceAll('\r\n', '');
  if (remainder.contains('\r') || remainder.contains('\n')) return null;
  return '\r\n';
}

({List<String> prefix, List<String> rows, List<String> tail})? _careTable(
  String source, String newline,
) {
  final lines = source.split(newline);
  final start = _journalStart(lines);
  if (start < 0) return null;
  final rowStart = start + 2;
  var end = rowStart;
  while (end < lines.length && lifeTableCells(lines[end])?.length == 5) { end++; }
  return (prefix: lines.sublist(0, rowStart), rows: lines.sublist(rowStart, end), tail: lines.sublist(end));
}

bool _sameLines(List<String> first, List<String> second) {
  if (first.length != second.length) return false;
  for (var index = 0; index < first.length; index++) {
    if (first[index] != second[index]) return false;
  }
  return true;
}

bool _validAddedCareRow(String line) {
  final cells = lifeTableCells(line);
  if (cells == null || cells.length != 5 ||
      _date(_unescape(cells[0])) == null || _unescape(cells[2]).trim().isEmpty) {
    return false;
  }
  final target = _unescape(cells[1]);
  final match = RegExp(r'\[\[([^\]]+)\]\]').firstMatch(target);
  final path = match?[1]?.split('|').first;
  return path != null && path.startsWith('Areas/Паукообразные/Животные/') &&
      !path.split('/').contains('..');
}

List<LifeEvent> lifeHistory(
  Iterable<ParsedNote> notes, {
  Iterable<String> excluded = const [],
}) {
  final snapshot=notes.toList(growable:false);
  final notesByPath={for(final note in snapshot)note.document.path:note};
  final arachnids=lifeSections.firstWhere((section)=>section.key=='arachnids');
  final specimens=<String,List<String>>{};
  for(final note in snapshot){
    final identity=collectionLabelIdentity(note);
    if(identity?.collection=='arachnids'){
      specimens.putIfAbsent(identity!.id,()=>[]).add(note.document.path);
    }
  }
  final out = <LifeEvent>[];
  void add(LifeEvent? e) {
    if (e != null) out.add(e);
  }

  for (final n in snapshot) {
    final p = n.document.path, f = n.frontmatter, type = lifeText(f['type']);
    if (lifeExcluded(p, excluded) ||
        p.split('/').last.startsWith('00 — ') ||
        [
          'collection-dashboard',
          'home-dashboard',
          'project-management',
        ].contains(type)) {
      continue;
    }
    final title = lifeTitle(n);
    if (p.startsWith('$lifeTechnicalFolder/')) {
      for (final l in n.body.split('\n').where((x) => x.startsWith('{'))) {
        try {
          final a = jsonDecode(l) as Map;
          final kind = lifeText(a['type']);
          final target = lifeText(a['path']);
          final old = lifeText(a['oldPath']);
          if (kind != 'archive' && lifeExcluded(target, excluded)) continue;
          if (kind == 'archive' &&
              lifeExcluded(
                target.startsWith('Archive/') ? old : target,
                excluded,
              )) {
            continue;
          }
          add(
            _event(
              kind,
              lifeText(a['title']),
              target,
              a['at'],
              old.isEmpty ? '' : '$old → $target',
              p,
            ),
          );
        } catch (_) {}
      }
      continue;
    }
    if (p == careJournalPath) {
      for(final entry in readCareJournal(n.document.text)){
        if(lifeExcluded(entry.path,excluded))continue;
        final exact=notesByPath[entry.path];
        final identity=exact==null?null:collectionLabelIdentity(exact);
        final recorded=entry.targetId;
        final mismatch=recorded!=null&&exact!=null&&(!arachnids.includes(exact)||
          (identity!=null&&(identity.collection!='arachnids'||identity.id!=recorded)));
        final matches=specimens[recorded];
        String? resolved;
        if((exact==null||mismatch)&&matches?.length==1){
          resolved=matches!.single;
          if(lifeExcluded(resolved,excluded))continue;
        }else if(mismatch){
          // This path is demonstrably a different object. Keep the historical
          // row accessible via its actual journal instead of crediting it to
          // the replacement specimen or guessing between duplicate IDs.
          resolved=careJournalPath;
        }
        out.add(resolved==null?entry:LifeEvent(type:entry.type,title:entry.title,path:resolved,date:entry.date,
          hasTime:entry.hasTime,detail:entry.detail,recordPath:entry.recordPath,targetId:recorded));
      }
      continue;
    }
    if (p == 'Areas/Музыка.md') continue;
    if (type == 'vault-action') {
      final target = lifeText(f['target_path']);
      if (lifeExcluded(target, excluded)) continue;
      final progress = f['action'] == readingProgressAction ? parseReadingProgress(n) : null;
      if (f['action'] == readingProgressAction && progress == null) continue;
      final day = lifeText(f['day']);
      final created = lifeText(f['created']);
      final when =
          f['occurred_at'] ?? (created.startsWith(day) ? created : day);
      add(
        _event(
          'collection',
          '${lifeText(f['action'])} · ${lifeText(f['target_title'])}',
          target,
          when,
          progress == null ? lifeText(f['comment']) : readingProgressDetail(progress),
          p,
        ),
      );
      continue;
    }
    if (type == 'life-event') {
      add(_event('event', title, p, f['occurred_at'], lifeText(f['comment'])));
      continue;
    }
    if (type == 'music-track' || type == 'music-status') {
      add(
        _event(
          'music',
          type == 'music-track'
              ? 'Добавлен трек · $title'
              : (f['downloaded'] == true ? 'Загружено' : 'К загрузке'),
          p,
          f['created'] ?? f['updated'],
          lifeText(f['artist']),
        ),
      );
      continue;
    }
    if (p.startsWith('Areas/Книги/')) {
      add(_event('collection', 'Начал читать · $title', p, f['start_date']));
      add(_event('collection', 'Прочитал · $title', p, f['finish_date']));
      continue;
    }
    if (p.startsWith('Areas/Фильмы/')) {
      add(_event('collection', 'Посмотрел · $title', p, f['date_watched']));
      continue;
    }
    if (type == 'training-log') {
      final day = lifeText(f['date'] ?? f['created']);
      final time = lifeText(f['time']);
      add(
        _event(
          'training',
          'Тренировка · ${lifeText(f['sport'])}',
          p,
          RegExp(r'^\d{2}:\d{2}$').hasMatch(time) && day.length >= 10
              ? '${day.substring(0, 10)}T$time'
              : day,
        ),
      );
      continue;
    }
    if (type == 'task' || n.type == VaultEntityType.task) {
      add(_event('task', 'Создана задача · $title', p, f['created']));
      final lifecycle = <LifeEvent>[];
      final raw = f['vellum_task_history'];
      if (raw is List) {
        for (final row in raw.whereType<Map>()) {
          final kind = row['event'];
          if (kind != 'completed' && kind != 'reopened') continue;
          final entry = _event('task',kind == 'completed'
            ? 'Завершена задача · $title' : 'Возобновлена задача · $title',
            p,row['at']);
          if (entry == null || lifecycle.any((e)=>e.title==entry.title &&
              e.date.isAtSameMomentAs(entry.date) && e.hasTime==entry.hasTime)) { continue; }
          lifecycle.add(entry);
        }
      }
      final legacy = _event('task','Завершена задача · $title',p,
        f['completed_at'] ?? f['completion_date'] ?? f['completion']);
      if (legacy != null && !lifecycle.any((e)=>e.title==legacy.title &&
          e.date.isAtSameMomentAs(legacy.date) && e.hasTime==legacy.hasTime)) { lifecycle.add(legacy); }
      out.addAll(lifecycle);
      continue;
    }
    if (type == 'specimen' || type == 'plant') {
      add(
        _event(
          type == 'specimen' ? 'care' : 'collection',
          'Добавлено в коллекцию · $title',
          p,
          f['acquired'] ?? f['created'],
        ),
      );
      continue;
    }
    add(
      _event(
        n.type == VaultEntityType.daily
            ? 'daily'
            : n.type == VaultEntityType.periodReport
            ? 'report'
            : 'note',
        title,
        p,
        f['created'] ?? f['date'],
      ),
    );
  }
  out.sort((a, b) => b.date.compareTo(a.date));
  return out;
}

class MusicTrack {
  const MusicTrack({
    required this.id,
    required this.title,
    required this.artist,
    this.album = '',
    this.albumArtist = '',
    this.genre = '',
    this.year = '',
    this.format = '',
    this.duration = 0,
    this.releaseMbid = '',
    this.downloaded = false,
    this.path,
  });
  final String id,
      title,
      artist,
      album,
      albumArtist,
      genre,
      year,
      format,
      releaseMbid;
  final int duration;
  final bool downloaded;
  final String? path;
  MusicTrack withStatus(bool status) => MusicTrack(
    id: id,
    title: title,
    artist: artist,
    album: album,
    albumArtist: albumArtist,
    genre: genre,
    year: year,
    format: format,
    duration: duration,
    releaseMbid: releaseMbid,
    downloaded: status,
    path: path,
  );
}

List<MusicTrack> loadMusicLibrary(
  Iterable<VaultDocument> documents,
  Iterable<ParsedNote> notes,
) {
  final map = <String, MusicTrack>{};
  for (final d in documents.where((d) => d.path == musicSnapshotPath)) {
    try {
      final data = jsonDecode(d.text) as Map;
      if (data['version'] != 1 || data['tracks'] is! List) continue;
      for (final raw in data['tracks'] as List) {
        if (raw is! List || raw.length < 15) continue;
        final id = lifeText(raw[0]);
        if (id.isEmpty) continue;
        map[id] = MusicTrack(
          id: id,
          title: lifeText(raw[1]),
          artist: lifeText(raw[2]),
          albumArtist: lifeText(raw[3]),
          album: lifeText(raw[4]),
          genre: lifeText(raw[5]),
          year: lifeText(raw[6]),
          format: lifeText(raw[9]),
          duration: raw[10] is num ? (raw[10] as num).round() : 0,
          releaseMbid: lifeText(raw[12]),
          downloaded: true,
        );
      }
    } catch (_) {}
  }
  for (final n in notes.where(
    (n) =>
        n.document.path.startsWith('$musicFolder/Треки/') &&
        n.frontmatter['type'] == 'music-track',
  )) {
    final f = n.frontmatter, id = lifeText(n.frontmatter['track_id']);
    if (id.isEmpty) continue;
    map[id] = MusicTrack(
      id: id,
      title: lifeText(f['title']),
      artist: lifeText(f['artist']),
      album: lifeText(f['album']),
      genre: lifeText(f['genre']),
      year: lifeText(f['year']),
      downloaded: f['downloaded'] == true,
      path: n.document.path,
    );
  }
  for (final n in notes.where(
    (n) =>
        n.document.path.startsWith('$musicFolder/Статусы/') &&
        n.frontmatter['type'] == 'music-status',
  )) {
    final id = lifeText(n.frontmatter['track_id']);
    final old = map[id];
    if (old != null) {
      map[id] = old.withStatus(n.frontmatter['downloaded'] == true);
    }
  }
  return map.values.toList()..sort(
    (a, b) => a.artist.toLowerCase().compareTo(b.artist.toLowerCase()) != 0
        ? a.artist.toLowerCase().compareTo(b.artist.toLowerCase())
        : a.title.toLowerCase().compareTo(b.title.toLowerCase()),
  );
}

String musicStatusPath(MusicTrack t) {
  final id = t.id;
  if (id.isEmpty || id.length > 200 || id.trim() != id ||
      id == '.' || id == '..' || id.endsWith('.') ||
      id.contains('/') || id.codeUnits.contains(92) ||
      id.codeUnits.any((unit) => unit < 32 || unit == 127) ||
      RegExp(r'[<>:"|?*]').hasMatch(id) ||
      RegExp(r'^(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])(?:\.|$)',caseSensitive:false).hasMatch(id)) {
    throw const FormatException('Некорректный ID трека');
  }
  return '$musicFolder/Статусы/$id.md';
}
String musicStatusSource(MusicTrack t, DateTime now) => lifeMarkdown({
  'type': 'music-status',
  'track_id': t.id,
  'downloaded': !t.downloaded,
  'updated': now.toUtc().toIso8601String(),
}, 'Статус синхронизации');
