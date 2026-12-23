import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../app/providers.dart';
import '../../core/vault/life_hub.dart';
import '../../shared/app_motion.dart';
import '../daily/create_daily_note_screen.dart';
import '../daily/training_form_screen.dart';
import '../projects/project_forms.dart';
import '../reports/reports_screen.dart';
import 'collections_hub_screen.dart';
import 'music_library_screen.dart';

const _types = {
  'event': 'Событие',
  'note': 'Заметка',
  'task': 'Задача',
  'daily': 'Дневник',
  'training': 'Тренировка',
  'care': 'Уход',
  'collection': 'Коллекция',
  'music': 'Музыка',
  'archive': 'Архив',
  'edit': 'Правка',
  'report': 'Отчёт',
};
IconData _icon(String type) => switch (type) {
  'care' => Icons.eco,
  'collection' => Icons.collections_bookmark,
  'music' => Icons.music_note,
  'training' => Icons.directions_bike,
  'task' => Icons.task_alt,
  'archive' => Icons.archive,
  'edit' => Icons.edit,
  'daily' => Icons.today,
  'report' => Icons.insights,
  'event' => Icons.auto_awesome,
  _ => Icons.description_outlined,
};
Color _color(ColorScheme c, String type) => switch (type) {
  'care' || 'training' => c.tertiary,
  'archive' || 'edit' => c.outline,
  'music' || 'event' => c.secondary,
  _ => c.primary,
};

class LifeLogScreen extends ConsumerStatefulWidget {
  const LifeLogScreen({super.key});
  @override
  ConsumerState<LifeLogScreen> createState() => _LifeLogState();
}

class _LifeLogState extends ConsumerState<LifeLogScreen> {
  String period = 'Последние', kind = '', query = '', mode = 'events';
  int limit = 30;
  DateTimeRange? range;
  List<String> exclusions = [];
  static const settingsKey = '__vellum_life_log_settings_v1__';
  @override
  void initState() {
    super.initState();
    Future.microtask(_load);
  }

  Future<void> _load() async {
    try {
      final bytes = await ref
          .read(vaultControllerProvider)
          .store
          .read(settingsKey);
      if (bytes == null || !mounted) return;
      final j = jsonDecode(utf8.decode(bytes)) as Map;
      setState(() {
        exclusions = (j['exclude'] as List? ?? [])
            .map((x) => x.toString())
            .toList();
        final n = j['limit'];
        if ([20, 30, 50, 100].contains(n)) limit = n as int;
      });
    } catch (_) {}
  }

  Future<void> _settings() async {
    final c = TextEditingController(text: exclusions.join('\n'));
    int n = limit;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: const Text('Настройки лога'),
          content: SizedBox(
            width: 430,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Archive, технические папки, шаблоны и учётные данные уже исключены. Дополнительные пути — по одному на строку.',
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: c,
                  maxLines: 5,
                  decoration: const InputDecoration(labelText: 'Исключения'),
                ),
                DropdownButton<int>(
                  value: n,
                  items: [20, 30, 50, 100]
                      .map(
                        (x) => DropdownMenuItem(
                          value: x,
                          child: Text('$x записей'),
                        ),
                      )
                      .toList(),
                  onChanged: (x) => set(() => n = x ?? n),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Отмена'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Сохранить'),
            ),
          ],
        ),
      ),
    );
    if (ok == true && mounted) {
      setState(() {
        exclusions = c.text
            .split('\n')
            .map((x) => x.trim())
            .where((x) => x.isNotEmpty)
            .toList();
        limit = n;
      });
      await ref
          .read(vaultControllerProvider)
          .store
          .write(
            settingsKey,
            Uint8List.fromList(
              utf8.encode(jsonEncode({'exclude': exclusions, 'limit': limit})),
            ),
          );
    }
    c.dispose();
  }

  bool _period(LifeEvent e, DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(e.date.year, e.date.month, e.date.day);
    if (e.date.isAfter(now.add(const Duration(minutes: 1)))) return false;
    return switch (period) {
      '30 минут' =>
        e.hasTime && e.date.isAfter(now.subtract(const Duration(minutes: 30))),
      'Сегодня' => day == today,
      '2 дня' =>
        e.hasTime
            ? !e.date.isBefore(now.subtract(const Duration(days: 2)))
            : !day.isBefore(today.subtract(const Duration(days: 2))),
      'Неделя' =>
        e.hasTime
            ? !e.date.isBefore(now.subtract(const Duration(days: 7)))
            : !day.isBefore(today.subtract(const Duration(days: 7))),
      'Период' =>
        range == null ||
            (!day.isBefore(
                  DateTime(
                    range!.start.year,
                    range!.start.month,
                    range!.start.day,
                  ),
                ) &&
                !day.isAfter(
                  DateTime(range!.end.year, range!.end.month, range!.end.day),
                )),
      _ => true,
    };
  }

  @override
  Widget build(BuildContext context) {
    final idx = ref.watch(vaultControllerProvider).index,
        colors = Theme.of(context).colorScheme,
        motion = ref.watch(settingsControllerProvider).motionPreference,
        now = DateTime.now();
    final all = lifeHistory(idx.notes, excluded: exclusions);
    final filtered = all
        .where(
          (e) =>
              _period(e, now) &&
              (mode == 'all' ||
                  (mode == 'edits' && e.type == 'edit') ||
                  (mode == 'events' && e.type != 'edit')) &&
              (kind.isEmpty || kind == e.type) &&
              [
                e.title,
                e.detail,
                e.path,
                _types[e.type],
              ].join(' ').toLowerCase().contains(query.toLowerCase().trim()),
        )
        .toList();
    final shown = filtered.take(limit).toList();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Лог жизни'),
        actions: [
          IconButton(
            tooltip: 'Исключения и настройки',
            icon: const Icon(Icons.tune),
            onPressed: _settings,
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => showLifeCapture(context, ref),
        icon: const Icon(Icons.add),
        label: const Text('Запись'),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
              child: Column(
                children: [
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          colors.primaryContainer,
                          colors.tertiaryContainer,
                        ],
                      ),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.timeline,
                          size: 38,
                          color: colors.onPrimaryContainer,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${all.where((e) => lifeDay(e.date) == lifeDay(now) && e.type != 'edit').length} событий сегодня',
                                style: Theme.of(context).textTheme.titleLarge,
                              ),
                              Text('Всего ${all.length} · общая история Vault'),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  SearchBar(
                    leading: const Icon(Icons.search),
                    hintText: 'Поиск событий',
                    onChanged: (x) => setState(() => query = x),
                  ),
                  SizedBox(
                    height: 47,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      children: [
                        for (final v in [
                          'Последние',
                          '30 минут',
                          'Сегодня',
                          '2 дня',
                          'Неделя',
                          'Период',
                        ])
                          Padding(
                            padding: const EdgeInsets.only(right: 5),
                            child: ChoiceChip(
                              label: Text(v),
                              selected: period == v,
                              onSelected: (_) async {
                                if (v == 'Период') {
                                  final r = await showDateRangePicker(
                                    context: context,
                                    firstDate: DateTime(2000),
                                    lastDate: DateTime.now(),
                                    initialDateRange: range,
                                  );
                                  if (r == null || !mounted) return;
                                  setState(() => range = r);
                                }
                                setState(() => period = v);
                              },
                            ),
                          ),
                      ],
                    ),
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      DropdownButton(
                        value: mode,
                        items: const [
                          DropdownMenuItem(
                            value: 'events',
                            child: Text('События'),
                          ),
                          DropdownMenuItem(
                            value: 'edits',
                            child: Text('Правки'),
                          ),
                          DropdownMenuItem(value: 'all', child: Text('Все')),
                        ],
                        onChanged: (x) => setState(() => mode = x ?? 'events'),
                      ),
                      DropdownButton(
                        value: kind,
                        items: [
                          const DropdownMenuItem(
                            value: '',
                            child: Text('Тип: все'),
                          ),
                          ..._types.entries.map(
                            (e) => DropdownMenuItem(
                              value: e.key,
                              child: Text(e.value),
                            ),
                          ),
                        ],
                        onChanged: (x) => setState(() => kind = x ?? ''),
                      ),
                      DropdownButton(
                        value: limit,
                        items: [20, 30, 50, 100]
                            .map(
                              (n) =>
                                  DropdownMenuItem(value: n, child: Text('$n')),
                            )
                            .toList(),
                        onChanged: (x) => setState(() => limit = x ?? 30),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            Expanded(
              child: shown.isEmpty
                  ? const Center(child: Text('Нет событий в этом периоде'))
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 90),
                      itemCount: shown.length,
                      itemBuilder: (context, i) {
                        final e = shown[i],
                            day = lifeDay(e.date),
                            newDay =
                                i == 0 || lifeDay(shown[i - 1].date) != day;
                        final accent = _color(colors, e.type),
                            time = e.hasTime
                                ? lifeLocalTime(e.date).substring(11)
                                : '—:—';
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (newDay)
                              Padding(
                                padding: const EdgeInsets.fromLTRB(9, 12, 9, 5),
                                child: Text(
                                  day == lifeDay(now) ? 'Сегодня · $day' : day,
                                  style: Theme.of(
                                    context,
                                  ).textTheme.titleMedium,
                                ),
                              ),
                            TweenAnimationBuilder<double>(
                              key: ValueKey(
                                '${e.type}-${e.path}-${e.title}-${e.date}',
                              ),
                              tween: Tween(begin: 0, end: 1),
                              duration: motionDuration(
                                context,
                                motion,
                                expressive: 350,
                                balanced: 180,
                              ),
                              builder: (c, v, child) => Transform.translate(
                                offset: Offset(0, 8 * (1 - v)),
                                child: child,
                              ),
                              child: Card(
                                child: ExpansionTile(
                                  leading: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Icon(_icon(e.type), color: accent),
                                      Text(
                                        time,
                                        style: Theme.of(
                                          context,
                                        ).textTheme.labelSmall,
                                      ),
                                    ],
                                  ),
                                  title: Text(
                                    e.title,
                                    style: Theme.of(
                                      context,
                                    ).textTheme.titleMedium,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  subtitle: Text(
                                    _types[e.type] ?? e.type,
                                    style: TextStyle(
                                      color: accent,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  childrenPadding: const EdgeInsets.fromLTRB(
                                    16,
                                    0,
                                    16,
                                    12,
                                  ),
                                  children: [
                                    if (e.detail.isNotEmpty)
                                      Align(
                                        alignment: Alignment.centerLeft,
                                        child: Text(e.detail),
                                      ),
                                    Align(
                                      alignment: Alignment.centerLeft,
                                      child: Text(
                                        e.path,
                                        style: Theme.of(
                                          context,
                                        ).textTheme.bodySmall,
                                      ),
                                    ),
                                    if (!e.hasTime)
                                      const Align(
                                        alignment: Alignment.centerLeft,
                                        child: Text('Известна только дата'),
                                      ),
                                    Align(
                                      alignment: Alignment.centerRight,
                                      child: TextButton.icon(
                                        onPressed: () =>
                                            openLifeNote(context, ref, e.path),
                                        icon: const Icon(Icons.open_in_new),
                                        label: const Text('Открыть запись'),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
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

Future<void> showLifeCapture(BuildContext context, WidgetRef ref) async {
  final type = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (c) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: [
          const ListTile(
            title: Text(
              'Новая запись',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
          for (final entry in {
            'event': 'Событие дня',
            'note': 'Быстрая заметка',
            'task': 'Задача',
            'training': 'Тренировка',
            'daily': 'Дневник',
            'report': 'Отчёты',
            'music': 'Трек к загрузке',
            'collection': 'Растения, пауки и другие коллекции',
          }.entries)
            ListTile(
              leading: Icon(_icon(entry.key)),
              title: Text(entry.value),
              onTap: () => Navigator.pop(c, entry.key),
            ),
        ],
      ),
    ),
  );
  if (type == null || !context.mounted) return;
  if (type == 'music') {
    await showAddMusic(context, ref);
    return;
  }
  if (type == 'task') {
    final projects = ref
        .read(vaultControllerProvider)
        .index
        .projects
        .map((n) => n.frontmatter['project']?.toString() ?? n.title)
        .toList();
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => CreateTaskScreen(projects: projects)),
    );
    return;
  }
  if (type == 'training' || type == 'daily') {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => type == 'training'
            ? TrainingFormScreen(date: DateTime.now())
            : CreateDailyNoteScreen(date: DateTime.now()),
      ),
    );
    return;
  }
  if (type == 'report') {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => const Scaffold(body: SafeArea(child: ReportsScreen())),
      ),
    );
    return;
  }
  if (type == 'collection') {
    final s = await showModalBottomSheet<LifeSection>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final s in lifeSections.where(
              (x) => x.actions.isNotEmpty || x.key == 'arachnids',
            ))
              ListTile(title: Text(s.title), onTap: () => Navigator.pop(c, s)),
          ],
        ),
      ),
    );
    if (s == null || !context.mounted) return;
    final notes = ref
        .read(vaultControllerProvider)
        .index
        .notes
        .where(s.includes)
        .toList();
    final n = await showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final n in notes)
              ListTile(
                title: Text(lifeTitle(n)),
                onTap: () => Navigator.pop(c, n),
              ),
          ],
        ),
      ),
    );
    if (n != null && context.mounted) {
      await showCollectionAction(context, ref, s, n);
    }
    return;
  }
  final title = TextEditingController(), body = TextEditingController();
  final form = GlobalKey<FormState>();
  var at = DateTime.now();
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => AlertDialog(
        title: Text(type == 'event' ? 'Событие дня' : 'Быстрая заметка'),
        content: SizedBox(
          width: 430,
          child: SingleChildScrollView(
            child: Form(
              key: form,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextFormField(
                    controller: title,
                    decoration: const InputDecoration(labelText: 'Название'),
                    validator: (t) => t == null || t.trim().isEmpty
                        ? 'Введите название'
                        : null,
                  ),
                  const SizedBox(height: 8),
                  if (type == 'event')
                    OutlinedButton.icon(
                      icon: const Icon(Icons.calendar_today),
                      label: Text(lifeLocalTime(at)),
                      onPressed: () async {
                        final d = await showDatePicker(
                          context: c,
                          firstDate: DateTime(2000),
                          lastDate: DateTime.now(),
                          initialDate: at,
                        );
                        if (d != null) {
                          set(
                            () => at = DateTime(
                              d.year,
                              d.month,
                              d.day,
                              at.hour,
                              at.minute,
                            ),
                          );
                        }
                      },
                    ),
                  TextField(
                    controller: body,
                    maxLines: 5,
                    decoration: const InputDecoration(labelText: 'Подробности'),
                  ),
                ],
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () {
              if (form.currentState!.validate()) Navigator.pop(c, true);
            },
            child: const Text('Сохранить'),
          ),
        ],
      ),
    ),
  );
  if (ok == true) {
    final now = DateTime.now(),
        folder = type == 'event' ? lifeEventsFolder : 'Входящие',
        safe = title.text.trim().replaceAll(RegExp(r'[<>:"/\\|?*#^\[\]]'), ' ');
    final path = '$folder/$safe-${lifeNewId(now)}.md';
    await ref
        .read(syncControllerProvider)
        .saveNote(
          path,
          lifeMarkdown(
            type == 'event'
                ? {
                    'type': 'life-event',
                    'title': title.text.trim(),
                    'occurred_at': lifeLocalTime(at),
                    'created': now.toUtc().toIso8601String(),
                    'comment': body.text,
                  }
                : {
                    'type': 'note',
                    'title': title.text.trim(),
                    'created': now.toIso8601String(),
                  },
            title.text.trim(),
            body.text,
          ),
        );
  }
  title.dispose();
  body.dispose();
}
