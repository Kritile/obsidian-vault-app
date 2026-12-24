import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../app/providers.dart';
import '../../core/vault/life_hub.dart';
import '../../core/vault/care_overview.dart';
import '../../core/vault/care_check_plan.dart';
import '../../core/vault/reading_progress.dart';
import 'book_progress_dialog.dart';
import 'care_check_dialog.dart';
import '../../core/vault/vault_models.dart';
import '../../shared/app_motion.dart';
import '../../shared/cached_vault_image.dart';
import '../vault/note_screen.dart';
import 'label_dialog.dart';
import 'music_library_screen.dart';
import 'life_log_screen.dart';

IconData _sectionIcon(String key) => switch (key) {
  'arachnids' => Icons.bug_report_outlined,
  'plants' => Icons.eco_outlined,
  'books' => Icons.menu_book_outlined,
  'films' => Icons.movie_outlined,
  'tea' => Icons.emoji_food_beverage_outlined,
  'recipes' => Icons.restaurant_menu_outlined,
  'models' || 'printing' => Icons.view_in_ar_outlined,
  'spanish' => Icons.translate,
  'training' => Icons.directions_bike,
  'medicine' || 'health' || 'pressure' => Icons.monitor_heart_outlined,
  'tools' => Icons.terminal,
  'reports' => Icons.insights,
  'music' => Icons.library_music_outlined,
  'inbox' => Icons.inbox_outlined,
  _ => Icons.folder_outlined,
};

Future<void> openLifeNote(
  BuildContext context,
  WidgetRef ref,
  String path,
) async {
  final idx = ref.read(vaultControllerProvider).index;
  final note =
      idx.byPath(path) ?? idx.resolveLink(path, fromPath: 'Onboarding.md');
  if (note != null) {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => NoteScreen(note: note)));
  } else if (context.mounted) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      const SnackBar(
        content: Text('Карточка недоступна офлайн или перемещена'),
      ),
    );
  }
}

String _id(ParsedNote n) => lifeText(n.frontmatter['id']);
String _photo(ParsedNote note) =>
    ['photo', 'Фото', 'image', 'cover', 'poster', 'image_link']
        .map((k) => lifeText(note.frontmatter[k]))
        .firstWhere((s) => s.trim().isNotEmpty, orElse: () => '');
String _fieldLabel(String k) =>
    const {
      'id': 'ID',
      'species': 'Вид',
      'status': 'Статус',
      'sex': 'Пол',
      'life_stage': 'Стадия',
      'size': 'Размер',
      'author': 'Автор',
      'year': 'Год',
      'genre': 'Жанр',
      'genres': 'Жанры',
      'director': 'Режиссёр',
      'category': 'Категория',
      'origin': 'Страна',
      'weight': 'Масса',
      'taste': 'Вкус',
      'difficulty': 'Сложность',
      'servings': 'Порций',
      'total_time': 'Минут',
      'lighting': 'Свет',
      'location': 'Место',
      'created': 'Создано',
      'latin': 'Латинское название',
      'morning_systolic': 'Утро SYS',
      'morning_diastolic': 'Утро DIA',
      'morning_pulse': 'Пульс утро',
      'evening_systolic': 'Вечер SYS',
      'evening_diastolic': 'Вечер DIA',
      'evening_pulse': 'Пульс вечер',
    }[k] ??
    k;
String _recentGroup(LifeSection s, ParsedNote n, List<LifeEvent> events) {
  if (s.groupKey == 'status') {
    for (final e in events.where(
      (e) => e.path == n.document.path && e.type == 'collection',
    )) {
      if (e.title.startsWith('Начал читать')) return 'reading';
      if (e.title.startsWith('Прочитал')) return 'read';
      if (e.title.startsWith('Отложил')) return 'paused';
      if (e.title.startsWith('Посмотрел')) return 'watched';
      if (e.title.startsWith('В планах')) return 'planned';
    }
  }
  final v = lifeText(lifeField(n, s.groupKey));
  return v.isEmpty ? 'Не указано' : v;
}

class CollectionsHubScreen extends ConsumerWidget {
  const CollectionsHubScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final idx = ref.watch(vaultControllerProvider).index;
    final colors = Theme.of(context).colorScheme;
    final motion = ref.watch(settingsControllerProvider).motionPreference;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Личные коллекции'),
        actions: [
          IconButton(
            tooltip: 'Лог жизни',
            icon: const Icon(Icons.timeline),
            onPressed: () => Navigator.of(
              context,
            ).push(MaterialPageRoute(builder: (_) => const LifeLogScreen())),
          ),
        ],
      ),
      body: SafeArea(
        child: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        colors.primaryContainer,
                        colors.secondaryContainer,
                      ],
                    ),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Личное пространство',
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Живые каталоги · ${idx.notes.length} заметок · офлайн',
                      ),
                      const SizedBox(height: 12),
                      FilledButton.tonalIcon(
                        icon: const Icon(Icons.add),
                        label: const Text('Добавить событие'),
                        onPressed: () => showLifeCapture(context, ref),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.all(12),
              sliver: SliverGrid(
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 330,
                  mainAxisExtent: 118,
                  crossAxisSpacing: 10,
                  mainAxisSpacing: 10,
                ),
                delegate: SliverChildBuilderDelegate((context, i) {
                  final s = i < lifeSections.length ? lifeSections[i] : null;
                  final name = s?.title ?? 'Музыка',
                      icon = _sectionIcon(s?.key ?? 'music');
                  final count = s == null
                      ? loadMusicLibrary(idx.documents, idx.notes).length
                      : idx.notes.where(s.includes).length;
                  return TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0, end: 1),
                    duration: motionDuration(
                      context,
                      motion,
                      expressive: 400,
                      balanced: 200,
                    ),
                    builder: (c, v, child) => Transform.translate(
                      offset: Offset(0, 8 * (1 - v)),
                      child: child,
                    ),
                    child: Card(
                      child: InkWell(
                        borderRadius: BorderRadius.circular(20),
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => s == null
                                ? const MusicLibraryScreen()
                                : LifeSectionScreen(section: s),
                          ),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Row(
                            children: [
                              CircleAvatar(
                                radius: 23,
                                backgroundColor: colors.tertiaryContainer,
                                child: Icon(
                                  icon,
                                  color: colors.onTertiaryContainer,
                                ),
                              ),
                              const SizedBox(width: 11),
                              Expanded(
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      name,
                                      style: Theme.of(
                                        context,
                                      ).textTheme.titleMedium,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      '$count записей',
                                      style: Theme.of(
                                        context,
                                      ).textTheme.bodySmall,
                                    ),
                                  ],
                                ),
                              ),
                              const Icon(Icons.chevron_right),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                }, childCount: lifeSections.length + 1),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class LifeSectionScreen extends ConsumerStatefulWidget {
  const LifeSectionScreen({required this.section, super.key});
  final LifeSection section;
  @override
  ConsumerState<LifeSectionScreen> createState() => _LifeSectionState();
}

class _LifeSectionState extends ConsumerState<LifeSectionScreen> {
  String query = '', filter = '', sort = 'Название';
  bool compact = false, showJournal = false;
  String journalAction = '';
  DateTimeRange? journalRange;
  @override
  Widget build(BuildContext context) {
    final idx = ref.watch(vaultControllerProvider).index,
        s = widget.section,
        events = lifeHistory(idx.notes),
        motion = ref.watch(settingsControllerProvider).motionPreference;
    final all = idx.notes.where(s.includes).toList();
    final reading = s.key == 'books' ? latestReadingProgress(idx.notes, DateTime.now()) : const <String,ReadingProgressRecord>{};
    final paths = all.map((n) => n.document.path).toSet();
    final journal = events
        .where(
          (e) =>
              paths.contains(e.path) && ['collection', 'care'].contains(e.type),
        )
        .toList();
    final eventKinds =
        journal.map((e) => e.title.split(' · ').first).toSet().toList()..sort();
    final journalFiltered = journal.where((e) {
      final d = DateTime(e.date.year, e.date.month, e.date.day);
      return (journalAction.isEmpty ||
              e.title.split(' · ').first == journalAction) &&
          (journalRange == null ||
              (!d.isBefore(journalRange!.start) &&
                  !d.isAfter(journalRange!.end))) &&
          [
            e.title,
            e.detail,
            e.path,
          ].join(' ').toLowerCase().contains(query.toLowerCase().trim());
    }).toList();
    final groups = all.map((n) => _recentGroup(s, n, events)).toSet().toList()
      ..sort();
    final needle = query.trim().toLowerCase();
    final shown = all
        .where(
          (n) =>
              (filter.isEmpty || _recentGroup(s, n, events) == filter) &&
              [
                lifeTitle(n),
                ...s.fields.map((k) => lifeText(lifeField(n, k))),
              ].join(' ').toLowerCase().contains(needle),
        )
        .toList();
    shown.sort(
      (a, b) => sort == 'Недавние'
          ? b.document.modifiedAt.compareTo(a.document.modifiedAt)
          : lifeTitle(a).toLowerCase().compareTo(lifeTitle(b).toLowerCase()) *
                (sort == 'Я–А' ? -1 : 1),
    );
    final canQr = s.key == 'plants' || s.key == 'arachnids',
        hasActions = s.actions.isNotEmpty || s.key == 'arachnids';
    return Scaffold(
      appBar: AppBar(
        title: Text(s.title),
        actions: [
          if (canQr)
            IconButton(
              icon: const Icon(Icons.qr_code_2),
              tooltip: 'Бирки A4',
              onPressed: all.isEmpty
                  ? null
                  : () => showLabels(context, ref, all),
            ),
          if (hasActions)
            IconButton(
              icon: Icon(showJournal ? Icons.grid_view : Icons.history),
              tooltip: showJournal ? 'Коллекция' : 'Журнал',
              onPressed: () => setState(() => showJournal = !showJournal),
            ),
          IconButton(
            icon: Icon(compact ? Icons.view_agenda : Icons.view_list),
            tooltip: 'Компактный список',
            onPressed: () => setState(() => compact = !compact),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
              child: Column(
                children: [
                  SearchBar(
                    leading: const Icon(Icons.search),
                    hintText: 'Поиск',
                    onChanged: (v) => setState(() => query = v),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (showJournal) ...[
                        DropdownButton<String>(
                          value: eventKinds.contains(journalAction)
                              ? journalAction
                              : '',
                          items: [
                            const DropdownMenuItem(
                              value: '',
                              child: Text('Все действия'),
                            ),
                            for (final kind in eventKinds)
                              DropdownMenuItem(value: kind, child: Text(kind)),
                          ],
                          onChanged: (v) =>
                              setState(() => journalAction = v ?? ''),
                        ),
                        OutlinedButton.icon(
                          icon: const Icon(Icons.date_range),
                          label: Text(
                            journalRange == null
                                ? 'Период'
                                : '${lifeDay(journalRange!.start)} – ${lifeDay(journalRange!.end)}',
                          ),
                          onPressed: () async {
                            final r = await showDateRangePicker(
                              context: context,
                              firstDate: DateTime(2000),
                              lastDate: DateTime.now(),
                              initialDateRange: journalRange,
                            );
                            if (r != null && mounted) {
                              setState(() => journalRange = r);
                            }
                          },
                        ),
                        if (journalRange != null)
                          IconButton(
                            icon: const Icon(Icons.close),
                            tooltip: 'Сбросить период',
                            onPressed: () =>
                                setState(() => journalRange = null),
                          ),
                        Text('${journalFiltered.length} событий'),
                      ] else ...[
                        if (s.groupKey.isNotEmpty)
                          DropdownButton<String>(
                            value: groups.contains(filter) ? filter : '',
                            items: [
                              const DropdownMenuItem(
                                value: '',
                                child: Text('Все'),
                              ),
                              for (final g in groups)
                                DropdownMenuItem(
                                  value: g,
                                  child: Text(
                                    g,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                            ],
                            onChanged: (x) => setState(() => filter = x ?? ''),
                          ),
                        DropdownButton<String>(
                          value: sort,
                          items: ['Название', 'Я–А', 'Недавние']
                              .map(
                                (x) =>
                                    DropdownMenuItem(value: x, child: Text(x)),
                              )
                              .toList(),
                          onChanged: (x) => setState(() => sort = x ?? sort),
                        ),
                        Text('${shown.length} из ${all.length}'),
                        if (canQr)
                          OutlinedButton.icon(
                            icon: const Icon(Icons.fact_check_outlined),
                            label: const Text('Контроль ухода'),
                            onPressed: () => Navigator.of(context).push(
                              MaterialPageRoute(builder: (_) => CareOverviewScreen(section: s)),
                            ),
                          ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
            Expanded(
              child: showJournal
                  ? ListView.builder(
                      padding: const EdgeInsets.all(12),
                      itemCount: journalFiltered.length,
                      itemBuilder: (c, i) {
                        final e = journalFiltered[i];
                        return Card(
                          child: ListTile(
                            leading: CircleAvatar(
                              child: Icon(_sectionIcon(s.key)),
                            ),
                            title: Text(e.title),
                            subtitle: Text('${lifeDay(e.date)} · ${e.detail}'),
                            onTap: () => openLifeNote(context, ref, e.path),
                          ),
                        );
                      },
                    )
                  : shown.isEmpty
                  ? const Center(child: Text('Нет записей по фильтру'))
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 22),
                      itemCount: shown.length,
                      itemBuilder: (context, i) {
                        final n = shown[i];
                        final progress = reading[n.document.path];
                        final last = journal
                            .where((e) => e.path == n.document.path)
                            .firstOrNull;
                        String photo = _photo(n);
                        if (photo.isEmpty && s.key == 'arachnids') {
                          final species = idx.resolveLink(
                            lifeText(
                              n.frontmatter['species'],
                            ).replaceAll('[[', '').replaceAll(']]', ''),
                            fromPath: n.document.path,
                          );
                          if (species != null) {
                            photo = lifeText(
                              species.frontmatter['reference_image'] ??
                                  species.frontmatter['photo'],
                            );
                          }
                        }
                        final cs = Theme.of(context).colorScheme;
                        return TweenAnimationBuilder<double>(
                          key: ValueKey(n.document.path),
                          tween: Tween(begin: 0, end: 1),
                          duration: motionDuration(
                            context,
                            motion,
                            expressive: 340,
                            balanced: 180,
                          ),
                          builder: (c, v, child) => Transform.translate(
                            offset: Offset(0, 6 * (1 - v)),
                            child: child,
                          ),
                          child: Card(
                            child: Padding(
                              padding: EdgeInsets.all(compact ? 9 : 14),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  InkWell(
                                    onTap: () => openLifeNote(
                                      context,
                                      ref,
                                      n.document.path,
                                    ),
                                    borderRadius: BorderRadius.circular(12),
                                    child: Row(
                                      children: [
                                        ClipRRect(
                                          borderRadius: BorderRadius.circular(
                                            12,
                                          ),
                                          child: SizedBox(
                                            width: compact ? 46 : 68,
                                            height: compact ? 46 : 68,
                                            child: photo.isEmpty
                                                ? ColoredBox(
                                                    color:
                                                        cs.secondaryContainer,
                                                    child: Icon(
                                                      _sectionIcon(s.key),
                                                    ),
                                                  )
                                                : CachedVaultImage(
                                                    source: photo,
                                                    notePath: n.document.path,
                                                  ),
                                          ),
                                        ),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                lifeTitle(n),
                                                style: Theme.of(
                                                  context,
                                                ).textTheme.titleMedium,
                                              ),
                                              if (s.groupKey.isNotEmpty)
                                                Text(
                                                  _recentGroup(s, n, events),
                                                  style: Theme.of(
                                                    context,
                                                  ).textTheme.bodySmall,
                                                ),
                                              if (last != null)
                                                Text(
                                                  '${lifeDay(last.date)} · ${last.title}',
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: Theme.of(
                                                    context,
                                                  ).textTheme.bodySmall,
                                                ),
                                            ],
                                          ),
                                        ),
                                        const Icon(Icons.chevron_right),
                                      ],
                                    ),
                                  ),
                                  if (progress != null) ...[
                                    const SizedBox(height: 8),
                                    Text(progress.totalPages == null ? 'Стр. ${progress.currentPage}' : 'Стр. ${progress.currentPage} / ${progress.totalPages}'),
                                    if (!compact && progress.fraction != null) ...[
                                      const SizedBox(height: 4),
                                      LinearProgressIndicator(value: progress.fraction),
                                    ],
                                  ],
                                  if (!compact) ...[
                                    const SizedBox(height: 9),
                                    Wrap(
                                      spacing: 6,
                                      runSpacing: 5,
                                      children: [
                                        for (final k in s.fields)
                                          if (lifeText(
                                            lifeField(n, k),
                                          ).isNotEmpty)
                                            Chip(
                                              visualDensity:
                                                  VisualDensity.compact,
                                              label: Text(
                                                '${_fieldLabel(k)}: ${lifeText(lifeField(n, k))}',
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                      ],
                                    ),
                                  ],
                                  if (hasActions || canQr) ...[
                                    const SizedBox(height: 9),
                                    Wrap(
                                      spacing: 8,
                                      runSpacing: 5,
                                      children: [
                                        if (hasActions)
                                          FilledButton.tonalIcon(
                                            icon: const Icon(Icons.add_task),
                                            label: Text(
                                              s.key == 'arachnids' ||
                                                      s.key == 'plants'
                                                  ? 'Уход'
                                                  : 'Действие',
                                            ),
                                            onPressed: () =>
                                                showCollectionAction(
                                                  context,
                                                  ref,
                                                  s,
                                                  n,
                                                ),
                                          ),
                                        if (s.key == 'books')
                                          OutlinedButton.icon(
                                            icon: const Icon(Icons.auto_stories_outlined),
                                            label: const Text('Страницы'),
                                            onPressed: () => showBookProgress(context,ref,n,progress),
                                          ),
                                        if (canQr)
                                          OutlinedButton.icon(
                                            icon: const Icon(Icons.qr_code),
                                            label: const Text('Бирка'),
                                            onPressed: () =>
                                                showLabels(context, ref, [n]),
                                          ),
                                      ],
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> showCollectionAction(
  BuildContext context,
  WidgetRef ref,
  LifeSection s,
  ParsedNote note,
) async {
  final actions = s.key == 'arachnids' ? careActions : s.actions;
  if (actions.isEmpty) return;
  final choice = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (c) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: [
          Text('  ${lifeTitle(note)}', style: Theme.of(c).textTheme.titleLarge),
          for (final a in actions)
            ListTile(
              leading: Icon(_sectionIcon(s.key)),
              title: Text(a),
              onTap: () => Navigator.pop(c, a),
            ),
        ],
      ),
    ),
  );
  if (choice == null || !context.mounted) return;
  final memo = TextEditingController(), result = TextEditingController();
  var date = DateTime.now();
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, setState) => AlertDialog(
        title: Text(choice),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(lifeTitle(note)),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                icon: const Icon(Icons.calendar_today),
                label: Text(lifeDay(date)),
                onPressed: () async {
                  final d = await showDatePicker(
                    context: c,
                    firstDate: DateTime(2000),
                    lastDate: DateTime.now(),
                    initialDate: date,
                  );
                  if (d != null) {
                    setState(
                      () => date = DateTime(
                        d.year,
                        d.month,
                        d.day,
                        date.hour,
                        date.minute,
                      ),
                    );
                  }
                },
              ),
              if (s.key == 'arachnids')
                TextField(
                  controller: result,
                  decoration: const InputDecoration(
                    labelText: 'Результат / корм / способ',
                  ),
                ),
              const SizedBox(height: 8),
              TextField(
                controller: memo,
                decoration: const InputDecoration(labelText: 'Комментарий'),
                maxLines: 3,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Записать'),
          ),
        ],
      ),
    ),
  );
  if (confirmed == true) {
    try {
      final vault = ref.read(vaultControllerProvider),
          sync = ref.read(syncControllerProvider);
      if (s.key == 'arachnids') {
        final old = await vault.read(careJournalPath);
        if (old == null) {
          throw StateError('Журнал ухода ещё не синхронизирован');
        }
        await sync.saveNote(
          careJournalPath,
          appendCareJournal(
            old.text,
            path: note.document.path,
            id: _id(note),
            action: choice,
            at: date,
            result: result.text,
            comment: memo.text,
          ),
        );
      } else {
        final now = DateTime.now(),
            file =
                '$actionJournalFolder/${lifeDay(date)}-${s.key}-${lifeNewId(now)}.md';
        await sync.saveNote(
          file,
          lifeMarkdown(
            {
              'type': 'vault-action',
              'section': s.key,
              'target_path': note.document.path,
              'target_title': lifeTitle(note),
              'action': choice,
              'day': lifeDay(date),
              'occurred_at': lifeLocalTime(date),
              'created': now.toUtc().toIso8601String(),
              'comment': memo.text,
            },
            choice,
            memo.text,
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Не удалось записать: $e')));
      }
    }
  }
  memo.dispose();
  result.dispose();
}


/// Existing care facts with optional, explicitly configured check plans.
/// No interval or care event is inferred for an unconfigured target.
class CareOverviewScreen extends ConsumerStatefulWidget {
  const CareOverviewScreen({required this.section, super.key});
  final LifeSection section;

  @override
  ConsumerState<CareOverviewScreen> createState() => _CareOverviewState();
}

class _CareOverviewState extends ConsumerState<CareOverviewScreen> {
  late String _action;
  String _query = '';
  bool _onlyMissing = false;
  bool _onlyDue = false;

  List<String> get _actions =>
      widget.section.key == 'arachnids' ? careActions : widget.section.actions;

  @override
  void initState() {
    super.initState();
    _action = _actions.first;
  }

  @override
  Widget build(BuildContext context) {
    final index = ref.watch(vaultControllerProvider).index;
    final now = DateTime.now();
    final rows = careOverview(
      notes: index.notes,
      section: widget.section,
      events: lifeHistory(index.notes),
      action: _action,
      now: now,
    );
    final records = <String, List<CarePlanRecord>>{};
    for (final note in index.notes) {
      final plan = parseCareCheckPlan(note);
      if (plan == null || plan.section != widget.section.key || plan.action != _action) continue;
      records.putIfAbsent(plan.targetPath, () => []).add((note, plan));
    }
    final states = <String, CareCheckDue>{
      for (final row in rows)
        if (records[row.note.document.path]?.length == 1)
          row.note.document.path: evaluateCareCheck(
            records[row.note.document.path]!.single.$2, row, now),
    };
    bool due(CareOverviewRow row) {
      final state = states[row.note.document.path]?.status;
      return state == CareCheckStatus.today || state == CareCheckStatus.overdue;
    }
    final dueCount = rows.where(due).length;
    final needle = _query.trim().toLowerCase();
    final filtered = rows.where((row) {
      final haystack = [
        lifeTitle(row.note),
        row.note.document.path,
        ...widget.section.fields.map((field) => lifeText(lifeField(row.note, field))),
      ].join(' ').toLowerCase();
      return (!_onlyMissing || row.last == null) && (!_onlyDue || due(row)) && haystack.contains(needle);
    }).toList();
    final missing = rows.where((row) => row.last == null).length;

    return Scaffold(
      appBar: AppBar(title: const Text('Контроль ухода')),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(widget.section.title, style: Theme.of(context).textTheme.titleLarge),
                  const Text(
                    'Факты журнала и ваши планы проверок. Интервалы не назначаются автоматически.',
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    isExpanded: true,
                    initialValue: _action,
                    decoration: const InputDecoration(labelText: 'Действие'),
                    items: [
                      for (final action in _actions)
                        DropdownMenuItem(value: action, child: Text(action, overflow: TextOverflow.ellipsis)),
                    ],
                    onChanged: (value) {
                      if (value != null) setState(() => _action = value);
                    },
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    onChanged: (value) => setState(() => _query = value),
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search),
                      hintText: 'Поиск по особям',
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      FilterChip(
                        label: Text('Без записи: $missing'),
                        selected: _onlyMissing,
                        onSelected: (value) => setState(() => _onlyMissing = value),
                      ),
                      FilterChip(
                        label: Text('К проверке: $dueCount'),
                        selected: _onlyDue,
                        onSelected: (value) => setState(() => _onlyDue = value),
                      ),
                      Text('${filtered.length} из ${rows.length}'),
                    ],
                  ),
                ],
              ),
            ),
            Expanded(
              child: filtered.isEmpty
                  ? const Center(child: Text('Нет записей по фильтру'))
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 18),
                      itemCount: filtered.length,
                      itemBuilder: (context, index) {
                        final row = filtered[index];
                        final days = row.daysSince;
                        final age = days == null ? 'Нет записи'
                            : days == 0 ? 'Сегодня'
                            : '$days дн. назад';
                        final last = row.last;
                        final plans = records[row.note.document.path] ?? const <CarePlanRecord>[];
                        final state = states[row.note.document.path];
                        final planLabel = plans.length > 1 ? 'Дубли планов: требуется проверка' :
                          state == null ? 'План не настроен' : switch (state.status) {
                            CareCheckStatus.paused => 'План на паузе',
                            CareCheckStatus.today => 'К проверке сегодня',
                            CareCheckStatus.overdue => 'Просрочено: ${state.date}',
                            CareCheckStatus.upcoming => 'Следующая проверка: ${state.date}',
                          };
                        return Card(
                          key: ValueKey(row.note.document.path),
                          child: Padding(
                            padding: const EdgeInsets.all(10),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                InkWell(
                                  onTap: () => openLifeNote(context, ref, row.note.document.path),
                                  child: Text(lifeTitle(row.note), style: Theme.of(context).textTheme.titleMedium),
                                ),
                                Text(last == null ? age : '$age · ${lifeDay(last.date)}'),
                                Text(planLabel, style: TextStyle(
                                  color: due(row) ? Theme.of(context).colorScheme.error : null)),
                                Wrap(
                                  alignment: WrapAlignment.end,
                                  spacing: 4,
                                  children: [
                                    IconButton(
                                      tooltip: 'План проверки',
                                      icon: const Icon(Icons.event_repeat),
                                      onPressed: () => editCareCheckPlan(context, ref, widget.section,
                                        row.note, _action, plans),
                                    ),
                                    IconButton(
                                      tooltip: 'Записать уход',
                                      icon: const Icon(Icons.add_task),
                                      onPressed: () => showCollectionAction(context, ref, widget.section, row.note),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
