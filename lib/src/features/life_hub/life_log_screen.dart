import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../app/providers.dart';
import '../quick_capture/capture_model.dart';
import '../../core/vault/life_hub.dart';
import '../../core/vault/life_history_cache.dart';
import '../../core/crypto/encrypted_object_store.dart';
import 'life_log_export_dialog.dart';
import 'life_log_week_strip.dart';
import 'life_entity_picker.dart';
import 'life_capture_menu.dart';
import 'life_log_presets.dart';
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

class _LifeLogSettingsDraft {
  const _LifeLogSettingsDraft(this.exclusions, this.limit);
  final List<String> exclusions;
  final int limit;
}

/// Route owns its text controller until the exit animation actually ends.
class _LifeLogSettingsDialog extends StatefulWidget {
  const _LifeLogSettingsDialog({required this.exclusions,required this.limit,required this.onSave});
  final List<String> exclusions;
  final int limit;
  final Future<void> Function(_LifeLogSettingsDraft draft) onSave;
  @override
  State<_LifeLogSettingsDialog> createState() => _LifeLogSettingsDialogState();
}
class _LifeLogSettingsDialogState extends State<_LifeLogSettingsDialog> {
  late final TextEditingController controller;
  late int limit;
  bool saving=false;
  String? error;

  @override
  void initState() {
    super.initState();
    controller = TextEditingController(text: widget.exclusions.join('\n'));
    limit = widget.limit;
  }
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }
  Future<void> save()async{
    if(saving)return;
    setState((){saving=true;error=null;});
    try{
      await widget.onSave(_LifeLogSettingsDraft(
        controller.text.split('\n').map((x)=>x.trim()).where((x)=>x.isNotEmpty).toList(),limit));
      if(mounted)Navigator.pop(context);
    }catch(error){
      if(mounted)setState(()=>this.error='Не удалось сохранить настройки: $error');
    }finally{
      if(mounted)setState(()=>saving=false);
    }
  }

  @override
  Widget build(BuildContext context)=>PopScope(canPop:!saving,child:AlertDialog(
    insetPadding:const EdgeInsets.symmetric(horizontal:12,vertical:16),
    scrollable:true,
    title:const Text('Настройки лога'),
    content:SizedBox(width:430,child:Column(mainAxisSize:MainAxisSize.min,children:[
      const Text('Правки внутри Archive, технические папки, шаблоны и учётные данные уже исключены. Перенос в архив и восстановление остаются в логе. Дополнительные пути — по одному на строку.'),
      const SizedBox(height:8),
      TextField(controller:controller,enabled:!saving,maxLines:5,decoration:const InputDecoration(labelText:'Исключения')),
      DropdownButton<int>(value:limit,items:[20,30,50,100].map((x)=>DropdownMenuItem(value:x,child:Text('$x записей'))).toList(),
        onChanged:saving?null:(value)=>setState(()=>limit=value??limit)),
      if(error!=null)Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
    ])),
    actions:[
      TextButton(onPressed:saving?null:()=>Navigator.pop(context),child:const Text('Отмена')),
      FilledButton(onPressed:saving?null:save,child:Text(saving?'Сохранение…':'Сохранить')),
    ],
  ));
}

class LifeLogScreen extends ConsumerStatefulWidget {
  const LifeLogScreen({super.key, this.onOpenQuickActions});
  final VoidCallback? onOpenQuickActions;
  @override
  ConsumerState<LifeLogScreen> createState() => _LifeLogState();
}

class _LifeLogState extends ConsumerState<LifeLogScreen> {
  String period = 'Последние', kind = '', query = '', mode = 'events';
  int limit = 30;
  String? _objectPath;
  final _scroll = ScrollController();
  bool compact = false;
  bool _filtersExpanded = true;
  bool _settingsLoaded = false, _preferenceSaving = false;
  DateTimeRange? range;
  int _searchRevision = 0;
  List<String> exclusions = [];
  static const settingsKey = '__vellum_life_log_settings_v1__';
  final _history=LifeHistoryCache();
  EncryptedObjectStore? _settingsStore;
  int _settingsGeneration = 0;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _openObjectHistory(String path) {
    if (path.isEmpty) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _objectPath = path;
      mode = 'all';
      kind = '';
      period = 'Последние';
      range = null;
      query = '';
      _searchRevision++;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scroll.hasClients) _scroll.jumpTo(0);
    });
  }

  void _observeStore(EncryptedObjectStore? store) {
    if (identical(_settingsStore, store)) return;
    _settingsStore = store;
    _history.clear();
    final generation = ++_settingsGeneration;
    // A profile may have different excluded paths, limits and private queries.
    exclusions = [];
    limit = 30;
    compact = false;
    _filtersExpanded = true;
    _settingsLoaded=false;
    _preferenceSaving=false;
    query = '';
    _objectPath = null;
    kind = '';
    mode = 'events';
    period = 'Последние';
    range = null;
    if (store != null) {
      Future.microtask(() => _load(store, generation));
    }
  }

  bool _currentStore(EncryptedObjectStore store, int generation) {
    if (!mounted || generation != _settingsGeneration ||
        !identical(_settingsStore, store)) {
      return false;
    }
    final vault = ref.read(vaultControllerProvider);
    return vault.ready && identical(vault.store, store);
  }

  Future<void> _load(EncryptedObjectStore store, int generation) async {
    try {
      final bytes = await store.read(settingsKey);
      if (bytes == null || !_currentStore(store, generation)) return;
      final j = jsonDecode(utf8.decode(bytes)) as Map;
      final nextExclusions = (j['exclude'] as List? ?? []).whereType<String>()
          .map((x) => x.trim()).where((x) => x.isNotEmpty).toList();
      final n = j['limit'];
      setState(() {
        exclusions = nextExclusions;
        if ([20, 30, 50, 100].contains(n)) limit = n as int;
        compact=j['compact']==true;
      });
    } catch (_) {
      // Settings are local preferences; malformed metadata does not block the log.
    } finally {
      if(_currentStore(store,generation))setState(()=>_settingsLoaded=true);
    }
  }

  Future<void> _settings()async{
    final store=_settingsStore;
    if(store==null||!_settingsLoaded||_preferenceSaving)return;
    final session=ref.read(sessionControllerProvider),profileId=session.activeProfileId;
    final generation=_settingsGeneration;
    bool current()=>_currentStore(store,generation)&&!session.locked&&!session.busy&&session.activeProfileId==profileId;
    if(!current())return;
    setState(()=>_preferenceSaving=true);
    try{
      await showDialog<void>(context:context,barrierDismissible:false,builder:(_)=>_LifeLogSettingsDialog(
        exclusions:exclusions,limit:limit,onSave:(draft)async{
          if(!current())throw StateError('Хранилище изменилось. Откройте настройки заново.');
          await store.write(settingsKey,Uint8List.fromList(utf8.encode(jsonEncode({
            'exclude':draft.exclusions,'limit':draft.limit,'compact':compact,
          }))));
          if(_currentStore(store,generation)&&session.activeProfileId==profileId)setState((){exclusions=draft.exclusions;limit=draft.limit;});
        },
      ));
    }finally{
      if(_currentStore(store,generation))setState(()=>_preferenceSaving=false);
    }
  }

  Future<void> _toggleDensity() async {
    final store = _settingsStore;
    if(store==null||!_settingsLoaded||_preferenceSaving)return;
    final session=ref.read(sessionControllerProvider),profile=session.activeProfileId;
    final generation=_settingsGeneration;
    bool current()=>_currentStore(store,generation)&&!session.locked&&!session.busy&&session.activeProfileId==profile;
    if(!current())return;
    final next=!compact;
    setState(()=>_preferenceSaving=true);
    try{
      await store.write(settingsKey,Uint8List.fromList(utf8.encode(jsonEncode({
        'exclude':exclusions,'limit':limit,'compact':next,
      }))));
      if(current())setState(()=>compact=next);
    }catch(error){
      if(mounted&&current())ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content:Text('Не удалось сохранить вид: $error')));
    }finally{
      if(_currentStore(store,generation))setState(()=>_preferenceSaving=false);
    }
  }

  Future<void> _openPresets() async {
    final store=_settingsStore;
    if(store==null||!_settingsLoaded||_preferenceSaving)return;
    final session=ref.read(sessionControllerProvider),profile=session.activeProfileId;
    final generation=_settingsGeneration;
    bool current()=>_currentStore(store,generation)&&!session.locked&&!session.busy&&session.activeProfileId==profile;
    if(!current())return;
    setState(()=>_preferenceSaving=true);
    try{
      final existing=LifeLogPreset.decode(await store.read(lifeLogPresetsKey));
      if(!mounted||!current())return;
      final pick=await showLifeLogPresetPicker(context,existing,kindLabels:_types,canSave:_objectPath==null);
      if(pick==null||!current())return;
      if(pick.$1==PresetChoice.apply){
        final selected=pick.$2;
        if(selected==null)return;
        setState((){
          period=selected.period;mode=selected.mode;kind=selected.kind;
          limit=selected.limit;query='';_objectPath=null;_searchRevision++;
          range=selected.range;
        });
        return;
      }
      if(pick.$1==PresetChoice.save){
        if(!mounted||_objectPath!=null)return;
        final name=await showLifeLogPresetName(context,
          initial:kind.isEmpty?period:'${_types[kind]??kind} · $period');
        if(name==null||!current())return;
        final next=LifeLogPreset(name:name,period:period,mode:mode,kind:kind,limit:limit,
          range:range);
        final latest=LifeLogPreset.decode(await store.read(lifeLogPresetsKey));
        if(!current())return;
        if(latest.length>=12)throw StateError('Можно сохранить до 12 фильтров');
        if(latest.any((p)=>p.name.toLowerCase()==next.name.toLowerCase())){
          throw StateError('Фильтр с таким названием уже существует');
        }
        await store.write(lifeLogPresetsKey,LifeLogPreset.encode([...latest,next]));
        if(mounted&&current()) {
          ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content:Text('Фильтр сохранён на устройстве')));
        }
      } else {
        final selected=pick.$2;
        if(selected==null)return;
        final latest=LifeLogPreset.decode(await store.read(lifeLogPresetsKey));
        if(!current())return;
        await store.write(lifeLogPresetsKey,LifeLogPreset.encode(
          latest.where((p)=>p.name!=selected.name)));
      }
    }catch(error){
      if(mounted&&current()){
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content:Text('Не удалось изменить фильтры: $error')));
      }
    }finally{
      if(_currentStore(store,generation))setState(()=>_preferenceSaving=false);
    }
  }

  Future<void> _export(List<LifeEvent> events, int visibleCount) async {
    final store = _settingsStore;
    if (store == null) return;
    final session = ref.read(sessionControllerProvider);
    final profileId = session.activeProfileId;
    final generation = _settingsGeneration;
    await showLifeLogExport(context, events, visibleCount: visibleCount,
      isCurrent: () => _currentStore(store, generation) &&
        !session.locked && !session.busy && session.activeProfileId == profileId);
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
    final vault = ref.watch(vaultControllerProvider);
    _observeStore(vault.ready ? vault.store : null);
    final idx = vault.index,
        colors = Theme.of(context).colorScheme,
        motion = ref.watch(settingsControllerProvider).motionPreference,
        now = DateTime.now();
    final all=_history.read(idx,exclusions);
    final needle=query.trim().toLowerCase().replaceAll('ё','е');
    final matching = all
        .where(
          (e) =>
              (_objectPath == null || _objectPath == e.path) &&
              (mode == 'all' ||
                  (mode == 'edits' && e.type == 'edit') ||
                  (mode == 'events' && e.type != 'edit')) &&
              (kind.isEmpty || kind == e.type) &&
              [
                e.title,
                e.detail,
                e.path,
                e.sourcePath,
                _types[e.type],
              ].join(' ').toLowerCase().replaceAll('ё','е').contains(needle),
        )
        .toList();
    final filtered = matching.where((e) => _period(e, now)).toList();
    final shown = filtered.take(limit).toList();
    final selectedDay = period == 'Сегодня' ? now :
        period == 'Период' && range?.start == range?.end ? range?.start : null;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Лог жизни'),
        actions: [
          IconButton(
            tooltip: compact?'Развёрнутый журнал':'Компактный журнал',
            icon: Icon(compact?Icons.view_agenda_outlined:Icons.view_list_outlined),
            onPressed: _settingsLoaded&&!_preferenceSaving?_toggleDensity:null,
          ),
          IconButton(
            tooltip: 'Экспорт CSV',
            icon: const Icon(Icons.download_outlined),
            onPressed: filtered.isEmpty || _settingsStore == null ? null : () => _export(filtered, shown.length),
          ),
          IconButton(
            tooltip: 'Исключения и настройки',
            icon: const Icon(Icons.tune),
            onPressed: !_settingsLoaded||_preferenceSaving ? null : _settings,
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'vellum-life-log-capture',
        onPressed: () => showLifeCapture(context, ref),
        icon: const Icon(Icons.add),
        label: const Text('Запись'),
      ),
      body: SafeArea(
        child: CustomScrollView(
          controller: _scroll,
          slivers: [
            SliverToBoxAdapter(child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
              child: Column(
                children: [
                  if(compact)
                    Align(alignment:Alignment.centerLeft,child:Text('${all.where((e)=>lifeDay(e.date)==lifeDay(now)&&e.type!='edit').length} событий сегодня · всего ${all.length}',style:Theme.of(context).textTheme.labelLarge))
                  else Container(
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
                  if (!compact) ...[
                    const SizedBox(height: 8),
                    LifeLogWeekStrip(
                      now: now,
                      events: matching,
                      selectedDay: selectedDay,
                      motion: motion,
                      onSelect: (date) => setState(() {
                        period = 'Период';
                        range = DateTimeRange(start: date, end: date);
                      }),
                    ),
                  ],
                  Row(
                    children: [
                      Expanded(child: Text(
                        _filtersExpanded ? 'Фильтры' : '$period · ${mode == 'edits' ? 'Правки' : mode == 'all' ? 'Все' : 'События'}${kind.isEmpty ? '' : ' · ${_types[kind] ?? kind}'}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.labelLarge,
                      )),
                      IconButton(
                        tooltip: _filtersExpanded ? 'Свернуть фильтры' : 'Развернуть фильтры',
                        onPressed: () {
                          if (_filtersExpanded) FocusManager.instance.primaryFocus?.unfocus();
                          setState(() => _filtersExpanded = !_filtersExpanded);
                        },
                        icon: Icon(_filtersExpanded ? Icons.expand_less : Icons.expand_more),
                      ),
                    ],
                  ),
                  if (!_filtersExpanded && query.trim().isNotEmpty)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Text('Поиск активен', style: Theme.of(context).textTheme.labelSmall),
                    ),
                  AnimatedSize(
                    duration: motionDuration(context, motion, expressive: 220, balanced: 120),
                    alignment: Alignment.topCenter,
                    child: Visibility(
                      visible: _filtersExpanded,
                      maintainState: true,
                      child: Column(children: [
                  SearchBar(
                    key: ValueKey((_settingsStore, _searchRevision)),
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

                      ]),
                    ),
                  ),
                  if (_objectPath != null)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Tooltip(
                        message: _objectPath!,
                        child: InputChip(
                          label: Text(
                            'Объект: ${_objectPath!.split('/').last.replaceFirst(RegExp(r'\.md ${shown.length} из ${filtered.length}',
                        style: Theme.of(context).textTheme.labelMedium,
                      )),
                      IconButton(
                        tooltip: 'Сохранённые фильтры',
                        icon: const Icon(Icons.bookmarks_outlined),
                        onPressed: _settingsLoaded&&!_preferenceSaving?_openPresets:null,
                      ),
                      if (widget.onOpenQuickActions != null)
                        IconButton(
                          tooltip: 'Быстрые действия',
                          icon: const Icon(Icons.bolt_outlined),
                          onPressed: widget.onOpenQuickActions,
                        ),
                      if (period != 'Последние' || kind.isNotEmpty ||
                          query.isNotEmpty || mode != 'events' || _objectPath != null)
                        IconButton(
                          tooltip: 'Сбросить фильтры',
                          icon: const Icon(Icons.filter_alt_off_outlined),
                          onPressed: () => setState(() {
                            period = 'Последние';
                            range = null;
                            kind = '';
                            query = '';
                            _objectPath = null;
                            mode = 'events';
                            _searchRevision++;
                          }),
                        ),
                    ],
                  ),
                ],
              ),
            )),
            if (shown.isEmpty)
              const SliverFillRemaining(
                hasScrollBody: false,
                child: Center(child: Text('Нет событий в этом периоде')),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 90),
                sliver: SliverList.builder(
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
                                elevation: compact?0:null,
                                margin: compact?const EdgeInsets.symmetric(vertical:1):null,
                                child: ExpansionTile(
                                  dense:compact,
                                  visualDensity:compact?VisualDensity.compact:null,
                                  tilePadding:compact?const EdgeInsets.symmetric(horizontal:8):null,
                                  leading: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Icon(_icon(e.type), color: accent,size:compact?16:24),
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
                                    style: compact?Theme.of(context).textTheme.bodyMedium:Theme.of(context).textTheme.titleMedium,
                                    maxLines: compact?1:2,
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
                                        e.sourcePath == e.path ? e.path : 'Объект: ${e.path}\nЗапись: ${e.sourcePath}',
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
                                      child: Wrap(
                                        spacing: 6, runSpacing: 4,
                                        children: [
                                          if (e.path.isNotEmpty && _objectPath != e.path)
                                            TextButton.icon(
                                              onPressed: () => _openObjectHistory(e.path),
                                              icon: const Icon(Icons.history),
                                              label: const Text('История объекта'),
                                            ),
                                          if (e.sourcePath != e.path)
                                            TextButton.icon(
                                              onPressed: () => openLifeNote(context, ref, e.path),
                                              icon: const Icon(Icons.link),
                                              label: const Text('Открыть объект'),
                                            ),
                                          TextButton.icon(
                                            onPressed: () => openLifeNote(context, ref, e.sourcePath),
                                            icon: const Icon(Icons.open_in_new),
                                            label: const Text('Открыть запись'),
                                          ),
                                        ],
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
  final vault = ref.read(vaultControllerProvider);
  final session = ref.read(sessionControllerProvider);
  final sync = ref.read(syncControllerProvider);
  if (!vault.ready || session.locked || session.busy) return;
  final store = vault.store;
  final profileId = session.activeProfileId;
  bool current() => context.mounted && vault.ready && identical(vault.store, store) &&
      !session.locked && !session.busy && session.activeProfileId == profileId;
  final type = await showLifeCaptureMenu(
    context, motion: ref.read(settingsControllerProvider).motionPreference,
  );
  if (type == null || !context.mounted || !current()) return;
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
  if (type == 'collection' || type == 'care:arachnids' || type == 'care:plants') {
    final directKey = type.startsWith('care:') ? type.substring(5) : null;
    final s = directKey == null ? await showModalBottomSheet<LifeSection>(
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
    ) : lifeSections.where((section) => section.key == directKey).firstOrNull;
    if (s == null || !context.mounted || !current()) return;
    final notes = ref
        .read(vaultControllerProvider)
        .index
        .notes
        .where(s.includes)
        .toList();
    final n = await showLifeEntityPicker(
      context, title: s.title, notes: notes,
    );
    if (n != null && context.mounted && current()) {
      await showCollectionAction(context, ref, s, n);
    }
    return;
  }
  if (type != 'event' && type != 'note') return;
  if (!context.mounted || !current()) return;
  await showDialog<bool>(
    context: context,
    builder: (_) => _LifeCaptureEditor(event: type == 'event',
      save: (title, body, at) async {
        if (!current()) throw StateError('Хранилище было переключено. Запись отменена.');
        final now = DateTime.now();
        final normalized = normalizeCaptureTitle(title);
        if (normalized.isEmpty) throw StateError('Введите название');
        final String path, source;
        if (type == 'event') {
          final cleaned = normalized.replaceAll(RegExp(r'[<>:"/\\|?*#^\[\]]'), ' ').trim();
          final bounded = String.fromCharCodes(cleaned.runes.take(60)).trim();
          final name = bounded.isEmpty ? 'Событие' : bounded;
          path = '$lifeEventsFolder/$name-${lifeNewId(now)}.md';
          source = lifeMarkdown({
            'type':'life-event','title':normalized,'occurred_at':lifeLocalTime(at),
            'created':now.toUtc().toIso8601String(),'comment':body,
          },normalized,body);
        } else {
          final draft = QuickNoteDraft(title:normalized,body:body,created:now);
          path=draft.path;source=draft.markdown;
        }
        await sync.saveNewNoteQueued(path,source,expectedStore:store);
      }),
  );
}

class _LifeCaptureEditor extends StatefulWidget {
  const _LifeCaptureEditor({required this.event,required this.save});
  final bool event;
  final Future<void> Function(String title,String body,DateTime at) save;
  @override
  State<_LifeCaptureEditor> createState()=>_LifeCaptureEditorState();
}
class _LifeCaptureEditorState extends State<_LifeCaptureEditor> {
  final _form=GlobalKey<FormState>();
  final _title=TextEditingController(),_body=TextEditingController();
  DateTime _at=DateTime.now();
  bool _saving=false;
  String? _error;
  @override
  void dispose(){
    _title.dispose();_body.dispose();super.dispose();
  }

  Future<void> _pickDate()async{
    final day=await showDatePicker(context:context,firstDate:DateTime(2000),lastDate:DateTime.now(),initialDate:_at);
    if(mounted&&day!=null){
      setState((){_at=DateTime(day.year,day.month,day.day,_at.hour,_at.minute);_error=null;});
    }
  }

  Future<void> _pickTime()async{
    final time=await showTimePicker(
      context:context,
      initialTime:TimeOfDay.fromDateTime(_at),
      initialEntryMode:TimePickerEntryMode.input,
      builder:(context,child)=>MediaQuery(
        data:MediaQuery.of(context).copyWith(alwaysUse24HourFormat:true),
        child:child??const SizedBox.shrink(),
      ),
    );
    if(mounted&&time!=null) {
      setState(() {
        _at=DateTime(_at.year,_at.month,_at.day,time.hour,time.minute);
        _error=null;
      });
    }
  }

  Future<void> _save()async{
    if(_saving||!_form.currentState!.validate())return;
    if(widget.event&&_at.isAfter(DateTime.now())){
      setState(()=>_error='Время события не может быть в будущем');
      return;
    }
    setState((){_saving=true;_error=null;});
    try{
      await widget.save(_title.text,_body.text,_at);
      if(mounted)Navigator.pop(context,true);
    }catch(error){
      if(mounted)setState(()=>_error='Не удалось сохранить: $error');
    }finally{
      if(mounted)setState(()=>_saving=false);
    }
  }

  @override
  Widget build(BuildContext context)=>AlertDialog(
    title:Text(widget.event?'Событие дня':'Быстрая заметка'),
    content:SizedBox(width:430,child:SingleChildScrollView(child:Form(key:_form,child:Column(
      mainAxisSize:MainAxisSize.min,children:[
        TextFormField(controller:_title,enabled:!_saving,decoration:const InputDecoration(labelText:'Название'),
          validator:(t)=>t==null||t.trim().isEmpty?'Введите название':null),
        const SizedBox(height:8),
        if(widget.event)...[
          Align(alignment:Alignment.centerLeft,child:Text('Когда произошло',
            style:Theme.of(context).textTheme.labelLarge)),
          Wrap(spacing:6,runSpacing:4,children:[
            OutlinedButton.icon(
              key:const ValueKey('life-event-date'),
              onPressed:_saving?null:_pickDate,icon:const Icon(Icons.calendar_today),
              label:Text(lifeDay(_at))),
            OutlinedButton.icon(
              key:const ValueKey('life-event-time'),
              onPressed:_saving?null:_pickTime,icon:const Icon(Icons.schedule),
              label:Text(lifeLocalTime(_at).substring(11))),
            TextButton(
              key:const ValueKey('life-event-now'),
              onPressed:_saving?null:()=>setState((){_at=DateTime.now();_error=null;}),
              child:const Text('Сейчас')),
          ]),
          const SizedBox(height:8),
        ],
        TextField(controller:_body,enabled:!_saving,maxLines:5,decoration:const InputDecoration(labelText:'Подробности')),
        if(_error!=null)...[
          const SizedBox(height:8),
          Text(_error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
        ],
      ],
    )))),
    actions:[
      TextButton(onPressed:_saving?null:()=>Navigator.pop(context,false),child:const Text('Отмена')),
      FilledButton(onPressed:_saving?null:_save,child:Text(_saving?'Сохранение…':'Сохранить')),
    ],
  );
}
, caseSensitive: false), '')}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          onDeleted: () => setState(() => _objectPath = null),
                        ),
                      ),
                    ),
                  Row(
                    children: [
                      Expanded(child: Text(
                        'Показано ${shown.length} из ${filtered.length}',
                        style: Theme.of(context).textTheme.labelMedium,
                      )),
                      IconButton(
                        tooltip: 'Сохранённые фильтры',
                        icon: const Icon(Icons.bookmarks_outlined),
                        onPressed: _settingsLoaded&&!_preferenceSaving?_openPresets:null,
                      ),
                      if (widget.onOpenQuickActions != null)
                        IconButton(
                          tooltip: 'Быстрые действия',
                          icon: const Icon(Icons.bolt_outlined),
                          onPressed: widget.onOpenQuickActions,
                        ),
                      if (period != 'Последние' || kind.isNotEmpty ||
                          query.isNotEmpty || mode != 'events')
                        IconButton(
                          tooltip: 'Сбросить фильтры',
                          icon: const Icon(Icons.filter_alt_off_outlined),
                          onPressed: () => setState(() {
                            period = 'Последние';
                            range = null;
                            kind = '';
                            query = '';
                            mode = 'events';
                            _searchRevision++;
                          }),
                        ),
                    ],
                  ),
                ],
              ),
            )),
            if (shown.isEmpty)
              const SliverFillRemaining(
                hasScrollBody: false,
                child: Center(child: Text('Нет событий в этом периоде')),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 90),
                sliver: SliverList.builder(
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
                                elevation: compact?0:null,
                                margin: compact?const EdgeInsets.symmetric(vertical:1):null,
                                child: ExpansionTile(
                                  dense:compact,
                                  visualDensity:compact?VisualDensity.compact:null,
                                  tilePadding:compact?const EdgeInsets.symmetric(horizontal:8):null,
                                  leading: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Icon(_icon(e.type), color: accent,size:compact?16:24),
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
                                    style: compact?Theme.of(context).textTheme.bodyMedium:Theme.of(context).textTheme.titleMedium,
                                    maxLines: compact?1:2,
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
                                        e.sourcePath == e.path ? e.path : 'Объект: ${e.path}\nЗапись: ${e.sourcePath}',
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
                                      child: Wrap(
                                        spacing: 6, runSpacing: 4,
                                        children: [
                                          if (e.sourcePath != e.path)
                                            TextButton.icon(
                                              onPressed: () => openLifeNote(context, ref, e.path),
                                              icon: const Icon(Icons.link),
                                              label: const Text('Открыть объект'),
                                            ),
                                          TextButton.icon(
                                            onPressed: () => openLifeNote(context, ref, e.sourcePath),
                                            icon: const Icon(Icons.open_in_new),
                                            label: const Text('Открыть запись'),
                                          ),
                                        ],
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
  final vault = ref.read(vaultControllerProvider);
  final session = ref.read(sessionControllerProvider);
  final sync = ref.read(syncControllerProvider);
  if (!vault.ready || session.locked || session.busy) return;
  final store = vault.store;
  final profileId = session.activeProfileId;
  bool current() => context.mounted && vault.ready && identical(vault.store, store) &&
      !session.locked && !session.busy && session.activeProfileId == profileId;
  final type = await showLifeCaptureMenu(
    context, motion: ref.read(settingsControllerProvider).motionPreference,
  );
  if (type == null || !context.mounted || !current()) return;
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
  if (type == 'collection' || type == 'care:arachnids' || type == 'care:plants') {
    final directKey = type.startsWith('care:') ? type.substring(5) : null;
    final s = directKey == null ? await showModalBottomSheet<LifeSection>(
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
    ) : lifeSections.where((section) => section.key == directKey).firstOrNull;
    if (s == null || !context.mounted || !current()) return;
    final notes = ref
        .read(vaultControllerProvider)
        .index
        .notes
        .where(s.includes)
        .toList();
    final n = await showLifeEntityPicker(
      context, title: s.title, notes: notes,
    );
    if (n != null && context.mounted && current()) {
      await showCollectionAction(context, ref, s, n);
    }
    return;
  }
  if (type != 'event' && type != 'note') return;
  if (!context.mounted || !current()) return;
  await showDialog<bool>(
    context: context,
    builder: (_) => _LifeCaptureEditor(event: type == 'event',
      save: (title, body, at) async {
        if (!current()) throw StateError('Хранилище было переключено. Запись отменена.');
        final now = DateTime.now();
        final normalized = normalizeCaptureTitle(title);
        if (normalized.isEmpty) throw StateError('Введите название');
        final String path, source;
        if (type == 'event') {
          final cleaned = normalized.replaceAll(RegExp(r'[<>:"/\\|?*#^\[\]]'), ' ').trim();
          final bounded = String.fromCharCodes(cleaned.runes.take(60)).trim();
          final name = bounded.isEmpty ? 'Событие' : bounded;
          path = '$lifeEventsFolder/$name-${lifeNewId(now)}.md';
          source = lifeMarkdown({
            'type':'life-event','title':normalized,'occurred_at':lifeLocalTime(at),
            'created':now.toUtc().toIso8601String(),'comment':body,
          },normalized,body);
        } else {
          final draft = QuickNoteDraft(title:normalized,body:body,created:now);
          path=draft.path;source=draft.markdown;
        }
        await sync.saveNewNoteQueued(path,source,expectedStore:store);
      }),
  );
}

class _LifeCaptureEditor extends StatefulWidget {
  const _LifeCaptureEditor({required this.event,required this.save});
  final bool event;
  final Future<void> Function(String title,String body,DateTime at) save;
  @override
  State<_LifeCaptureEditor> createState()=>_LifeCaptureEditorState();
}
class _LifeCaptureEditorState extends State<_LifeCaptureEditor> {
  final _form=GlobalKey<FormState>();
  final _title=TextEditingController(),_body=TextEditingController();
  DateTime _at=DateTime.now();
  bool _saving=false;
  String? _error;
  @override
  void dispose(){
    _title.dispose();_body.dispose();super.dispose();
  }

  Future<void> _pickDate()async{
    final day=await showDatePicker(context:context,firstDate:DateTime(2000),lastDate:DateTime.now(),initialDate:_at);
    if(mounted&&day!=null){
      setState((){_at=DateTime(day.year,day.month,day.day,_at.hour,_at.minute);_error=null;});
    }
  }

  Future<void> _pickTime()async{
    final time=await showTimePicker(
      context:context,
      initialTime:TimeOfDay.fromDateTime(_at),
      initialEntryMode:TimePickerEntryMode.input,
      builder:(context,child)=>MediaQuery(
        data:MediaQuery.of(context).copyWith(alwaysUse24HourFormat:true),
        child:child??const SizedBox.shrink(),
      ),
    );
    if(mounted&&time!=null) {
      setState(() {
        _at=DateTime(_at.year,_at.month,_at.day,time.hour,time.minute);
        _error=null;
      });
    }
  }

  Future<void> _save()async{
    if(_saving||!_form.currentState!.validate())return;
    if(widget.event&&_at.isAfter(DateTime.now())){
      setState(()=>_error='Время события не может быть в будущем');
      return;
    }
    setState((){_saving=true;_error=null;});
    try{
      await widget.save(_title.text,_body.text,_at);
      if(mounted)Navigator.pop(context,true);
    }catch(error){
      if(mounted)setState(()=>_error='Не удалось сохранить: $error');
    }finally{
      if(mounted)setState(()=>_saving=false);
    }
  }

  @override
  Widget build(BuildContext context)=>AlertDialog(
    title:Text(widget.event?'Событие дня':'Быстрая заметка'),
    content:SizedBox(width:430,child:SingleChildScrollView(child:Form(key:_form,child:Column(
      mainAxisSize:MainAxisSize.min,children:[
        TextFormField(controller:_title,enabled:!_saving,decoration:const InputDecoration(labelText:'Название'),
          validator:(t)=>t==null||t.trim().isEmpty?'Введите название':null),
        const SizedBox(height:8),
        if(widget.event)...[
          Align(alignment:Alignment.centerLeft,child:Text('Когда произошло',
            style:Theme.of(context).textTheme.labelLarge)),
          Wrap(spacing:6,runSpacing:4,children:[
            OutlinedButton.icon(
              key:const ValueKey('life-event-date'),
              onPressed:_saving?null:_pickDate,icon:const Icon(Icons.calendar_today),
              label:Text(lifeDay(_at))),
            OutlinedButton.icon(
              key:const ValueKey('life-event-time'),
              onPressed:_saving?null:_pickTime,icon:const Icon(Icons.schedule),
              label:Text(lifeLocalTime(_at).substring(11))),
            TextButton(
              key:const ValueKey('life-event-now'),
              onPressed:_saving?null:()=>setState((){_at=DateTime.now();_error=null;}),
              child:const Text('Сейчас')),
          ]),
          const SizedBox(height:8),
        ],
        TextField(controller:_body,enabled:!_saving,maxLines:5,decoration:const InputDecoration(labelText:'Подробности')),
        if(_error!=null)...[
          const SizedBox(height:8),
          Text(_error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
        ],
      ],
    )))),
    actions:[
      TextButton(onPressed:_saving?null:()=>Navigator.pop(context,false),child:const Text('Отмена')),
      FilledButton(onPressed:_saving?null:_save,child:Text(_saving?'Сохранение…':'Сохранить')),
    ],
  );
}
