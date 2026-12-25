import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../app/providers.dart';
import '../../core/vault/life_hub.dart';
import '../../core/vault/life_history_cache.dart';
import '../../core/vault/care_batch_service.dart';
import 'care_batch_dialog.dart';
import 'plant_batch_dialog.dart';
import '../../core/vault/care_overview.dart';
import '../../core/vault/care_check_plan.dart';
import '../../core/vault/reading_progress.dart';
import 'book_progress_dialog.dart';
import 'care_check_dialog.dart';
import 'care_schedule_screen.dart';
import '../../core/vault/vault_models.dart';
import '../../shared/app_motion.dart';
import '../../shared/cached_vault_image.dart';
import '../vault/note_screen.dart';
import 'label_dialog.dart';
import 'music_library_screen.dart';
import 'life_log_screen.dart';
import 'life_log_export_dialog.dart';
import 'life_care_facts.dart';
import 'film_watch_screen.dart';
import '../../core/crypto/encrypted_object_store.dart';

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
String _journalTargetLabel(ParsedNote note)=>_id(note).trim().isEmpty?lifeTitle(note):'${_id(note)} · ${lifeTitle(note)}';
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

class CollectionsHubScreen extends ConsumerStatefulWidget {
  const CollectionsHubScreen({super.key});
  @override
  ConsumerState<CollectionsHubScreen> createState()=>_CollectionsHubState();
}

class _CollectionsHubState extends ConsumerState<CollectionsHubScreen>{
  String _query='';
  bool _onlyPopulated=false,_recentFirst=false;
  Object? _store;
  String? _profile;
  final _hubHistory=LifeHistoryCache();

  @override
  Widget build(BuildContext context) {
    final vault = ref.watch(vaultControllerProvider);
    final activeStore=vault.ready?vault.store:null;
    final profile=ref.watch(sessionControllerProvider).activeProfileId;
    if(!identical(_store,activeStore)||_profile!=profile){
      _store=activeStore;_profile=profile;_query='';
      _onlyPopulated=false;_recentFirst=false;_hubHistory.clear();
    }
    final idx = vault.index;
    final colors = Theme.of(context).colorScheme;
    final motion = ref.watch(settingsControllerProvider).motionPreference;
    final events = _hubHistory.read(idx,const []);
    final lastByPath=<String,DateTime>{};
    final bookActions=<String,LifeEvent>{};
    DateTime? lastMusic;
    final now=DateTime.now();
    for(final event in events){
      if(event.date.isAfter(now.add(const Duration(minutes:1)))||event.type=='edit')continue;
      final previous=lastByPath[event.path];
      if(previous==null||event.date.isAfter(previous))lastByPath[event.path]=event.date;
      if(event.type=='music'&&(lastMusic==null||event.date.isAfter(lastMusic)))lastMusic=event.date;
      if(event.type=='collection'&&const ['Начал читать','Прочитал','Отложил'].any((action)=>event.title.startsWith('$action · '))){
        final old=bookActions[event.path];
        if(old==null||event.date.isAfter(old.date))bookActions[event.path]=event;
      }
    }
    final tiles=<({LifeSection? section,String name,int count,DateTime? last})>[];
    for(final section in lifeSections){
      final notes=idx.notes.where(section.includes).toList();
      DateTime? last;
      for(final note in notes){
        final date=lastByPath[note.document.path];
        if(date!=null&&(last==null||date.isAfter(last)))last=date;
      }
      tiles.add((section:section,name:section.title,count:notes.length,last:last));
    }
    tiles.add((section:null,name:'Музыка',count:loadMusicLibrary(idx.documents,idx.notes).length,last:lastMusic));
    final bookSection=lifeSections.firstWhere((section)=>section.key=='books');
    final books=idx.notes.where(bookSection.includes).toList();
    final excluded=<String>{for(final book in books)if(_bookFinishedOrPaused(book,bookActions[book.document.path]))book.document.path};
    final reading=recentUnfinishedBooks(books,latestReadingProgress(idx.notes,now),excludedPaths:excluded);
    final needle=_query.trim().toLowerCase().replaceAll('ё','е');
    final shown=tiles.where((tile)=>(!_onlyPopulated||tile.count>0)&&
      tile.name.toLowerCase().replaceAll('ё','е').contains(needle)).toList();
    if(_recentFirst) {
      shown.sort((a,b){
        final first=a.last,second=b.last;
        if(first==null)return second==null?a.name.compareTo(b.name):1;
        if(second==null)return -1;
        final order=second.compareTo(first);
        return order==0?a.name.compareTo(b.name):order;
      });
    }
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
                      Wrap(spacing:8,runSpacing:6,children:[
                        FilledButton.tonalIcon(
                          icon: const Icon(Icons.add),
                          label: const Text('Добавить событие'),
                          onPressed: () => showLifeCapture(context, ref),
                        ),
                        OutlinedButton.icon(
                          icon:const Icon(Icons.event_note_outlined),
                          label:const Text('График ухода'),
                          onPressed:()=>Navigator.of(context).push(MaterialPageRoute(builder:(_)=>const CareScheduleScreen())),
                        ),
                      ]),
                    ],
                  ),
                ),
              ),
            ),
            if(reading.isNotEmpty&&needle.isEmpty)
              SliverToBoxAdapter(child:Padding(
                padding:const EdgeInsets.fromLTRB(12,0,12,12),
                child:_ReadingShelf(items:reading,onOpen:(note,progress)=>showBookProgress(context,ref,note,progress)),
              )),
            SliverToBoxAdapter(child:Padding(
              padding:const EdgeInsets.fromLTRB(12,0,12,8),
              child:Column(children:[
                SearchBar(
                  key:ValueKey((_store,_profile)),
                  leading:const Icon(Icons.search),
                  hintText:'Найти раздел',
                  onChanged:(value)=>setState(()=>_query=value),
                ),
                const SizedBox(height:6),
                Wrap(spacing:6,runSpacing:4,children:[
                  FilterChip(label:const Text('Только заполненные'),selected:_onlyPopulated,
                    onSelected:(value)=>setState(()=>_onlyPopulated=value)),
                  FilterChip(label:const Text('По активности'),selected:_recentFirst,
                    onSelected:(value)=>setState(()=>_recentFirst=value)),
                  Text('${shown.length} из ${tiles.length}'),
                ]),
              ]),
            )),
            if(shown.isEmpty)
              const SliverFillRemaining(hasScrollBody:false,child:Center(child:Text('Нет подходящих разделов')))
            else SliverPadding(
              padding: const EdgeInsets.all(12),
              sliver: SliverGrid(
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 330,
                  mainAxisExtent: 128,
                  crossAxisSpacing: 10,
                  mainAxisSpacing: 10,
                ),
                delegate: SliverChildBuilderDelegate((context, i) {
                  final tile=shown[i],s=tile.section;
                  final name=tile.name,icon=_sectionIcon(s?.key??'music'),count=tile.count;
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
                                    if(tile.last!=null)Text(
                                      'Активность: ${lifeDay(tile.last!)}',
                                      maxLines:1,overflow:TextOverflow.ellipsis,
                                      style:Theme.of(context).textTheme.labelSmall,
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
                }, childCount: shown.length),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

bool _bookFinishedOrPaused(ParsedNote note,LifeEvent? action){
  if(action!=null){
    return action.title.startsWith('Прочитал · ')||action.title.startsWith('Отложил · ');
  }
  final status=lifeText(note.frontmatter['status']).trim().toLowerCase();
  return const {'read','paused','finished','прочитано','прочитал','отложено','отложил'}.contains(status);
}

class _ReadingShelf extends StatelessWidget{
  const _ReadingShelf({required this.items,required this.onOpen});
  final List<({ParsedNote note,ReadingProgressRecord progress})> items;
  final void Function(ParsedNote,ReadingProgressRecord) onOpen;
  @override Widget build(BuildContext context){
    final theme=Theme.of(context),colors=theme.colorScheme;
    return Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(
      crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Row(children:[
          Icon(Icons.menu_book_outlined,color:colors.primary),const SizedBox(width:8),
          Expanded(child:Text('Продолжить чтение',style:theme.textTheme.titleMedium)),
        ]),
        for(final item in items) ...[
          const SizedBox(height:8),
          Material(color:colors.surfaceContainerHigh,borderRadius:BorderRadius.circular(12),
            clipBehavior:Clip.antiAlias,child:InkWell(
              onTap:()=>onOpen(item.note,item.progress),
              child:Padding(padding:const EdgeInsets.all(10),child:Row(children:[
                Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                  Text(lifeTitle(item.note),maxLines:2,overflow:TextOverflow.ellipsis,
                    style:theme.textTheme.titleSmall),
                  Text(readingProgressDetail(item.progress),maxLines:1,
                    overflow:TextOverflow.ellipsis,style:theme.textTheme.bodySmall),
                  Text(lifeDay(item.progress.occurredAt),style:theme.textTheme.labelSmall),
                  if(item.progress.fraction!=null)...[
                    const SizedBox(height:4),
                    LinearProgressIndicator(value:item.progress.fraction),
                  ],
                ])),
                const SizedBox(width:6),
                const Icon(Icons.edit_note_outlined),
              ])),
            )),
        ],
      ],
    )));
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
  String journalAction = '', journalSpecies='',journalTarget='';
  DateTimeRange? journalRange;
  final _history=LifeHistoryCache();
  Object? _activeStore;
  String? _activeProfile;

  Future<void> _exportJournal(List<LifeEvent> events) async {
    final vault = ref.read(vaultControllerProvider);
    final session = ref.read(sessionControllerProvider);
    final store = _activeStore, profile = _activeProfile;
    bool current() => mounted && store != null && vault.ready &&
        identical(vault.store, store) && !session.locked && !session.busy &&
        session.activeProfileId == profile;
    if (!current()) return;
    await showLifeLogExport(context, events,
      visibleCount: events.length,
      isCurrent: current,
      title: 'Экспорт журнала коллекции',
      fileName: 'vellum-collection-journal.csv',
    );
  }

  @override
  Widget build(BuildContext context) {
    final vault = ref.watch(vaultControllerProvider);
    final profile = ref.watch(sessionControllerProvider).activeProfileId;
    final activeStore=vault.ready?vault.store:null;
    if(!identical(_activeStore,activeStore)||_activeProfile!=profile){
      _activeStore=activeStore;
      _activeProfile=profile;
      query=filter=journalAction=journalSpecies=journalTarget='';
      journalRange=null;sort='Название';_history.clear();
    }
    final idx = vault.index,
        s = widget.section,
        events = _history.read(idx,const []),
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
    if(journalAction.isNotEmpty&&!eventKinds.contains(journalAction))journalAction='';
    final byPath=<String,List<LifeEvent>>{};
    for(final event in journal){byPath.putIfAbsent(event.path,()=>[]).add(event);}
    final speciesByPath={for(final n in all)n.document.path:
      lifeText(n.frontmatter['species']).trim().isEmpty?'Не указано':lifeText(n.frontmatter['species']).trim()};
    final speciesOptions=speciesByPath.values.toSet().toList()..sort();
    if(!speciesOptions.contains(journalSpecies))journalSpecies='';
    final targetOptions=all.where((n)=>journalSpecies.isEmpty||speciesByPath[n.document.path]==journalSpecies).toList()
      ..sort((a,b)=>_journalTargetLabel(a).compareTo(_journalTargetLabel(b)));
    if(!targetOptions.any((n)=>n.document.path==journalTarget))journalTarget='';
    final filterWidth=(MediaQuery.sizeOf(context).width-24).clamp(0,260).toDouble();
    final journalFiltered = journal.where((e) {
      final d = DateTime(e.date.year, e.date.month, e.date.day);
      return (journalSpecies.isEmpty||speciesByPath[e.path]==journalSpecies)&&
          (journalTarget.isEmpty||e.path==journalTarget)&&
          (journalAction.isEmpty ||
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
    final groupByPath={for(final n in all)n.document.path:_recentGroup(s,n,byPath[n.document.path]??const [])};
    final groups = groupByPath.values.toSet().toList()..sort();
    if(filter.isNotEmpty&&!groups.contains(filter))filter='';
    final needle = query.trim().toLowerCase();
    final shown = all
        .where(
          (n) =>
              (filter.isEmpty || groupByPath[n.document.path] == filter) &&
              [
                lifeTitle(n),
                ...s.fields.map((k) => lifeText(lifeField(n, k))),
              ].join(' ').toLowerCase().contains(needle),
        )
        .toList();
    final now=DateTime.now();
    final careSortAction=switch(sort){
      'Корм: старые записи'=>'Корм принят',
      'Грунт: старые записи'=>'Грунт увлажнён',
      'Полив: старые записи'=>'Полил',
      _=>null,
    };
    shown.sort((a,b){
      final title=lifeTitle(a).toLowerCase().compareTo(lifeTitle(b).toLowerCase());
      if(careSortAction!=null){
        final first=lastCareFact(byPath[a.document.path]??const [],careSortAction,now);
        final second=lastCareFact(byPath[b.document.path]??const [],careSortAction,now);
        final order=compareCareFactsOldest(first,second);
        return order==0?title:order;
      }
      return sort=='Недавние'
          ? b.document.modifiedAt.compareTo(a.document.modifiedAt)
          : title*(sort=='Я–А'?-1:1);
    });
    final canQr = s.key == 'plants' || s.key == 'arachnids',
        hasActions = s.actions.isNotEmpty || s.key == 'arachnids';
    return Scaffold(
      appBar: AppBar(
        title: Text(s.title),
        actions: [
          if (s.key == 'arachnids')
            IconButton(icon: const Icon(Icons.playlist_add_check), tooltip: 'Групповой уход',
              onPressed: all.isEmpty ? null : () => showBatchCare(context, ref, all)),
          if (s.key == 'plants')
            IconButton(icon: const Icon(Icons.playlist_add_check), tooltip: 'Групповой уход',
              onPressed: all.isEmpty ? null : () => showPlantBatchCare(context, ref, all)),
          if (canQr)
            IconButton(
              icon: const Icon(Icons.qr_code_2),
              tooltip: 'Бирки A4',
              onPressed: all.isEmpty
                  ? null
                  : () => showLabels(context, ref, all),
            ),
          if(s.key=='films')
            IconButton(icon:const Icon(Icons.movie_filter_outlined),tooltip:'История просмотров',
              onPressed:()=>Navigator.of(context).push(MaterialPageRoute(builder:(_)=>const FilmWatchScreen()))),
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
                    key:ValueKey((_activeStore,_activeProfile)),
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
                        if(s.key=='arachnids')
                          SizedBox(width:filterWidth,child:DropdownButton<String>(
                            isExpanded:true,value:journalSpecies,
                            items:[const DropdownMenuItem(value:'',child:Text('Все виды')),
                              for(final species in speciesOptions)DropdownMenuItem(value:species,
                                child:Text(species,maxLines:1,overflow:TextOverflow.ellipsis))],
                            onChanged:(value)=>setState(()=>journalSpecies=value??''))),
                        if(s.key=='arachnids'||s.key=='plants')
                          SizedBox(width:filterWidth,child:DropdownButton<String>(
                            isExpanded:true,value:journalTarget,
                            items:[DropdownMenuItem(value:'',child:Text(s.key=='arachnids'?'Все особи':'Все растения')),
                              for(final note in targetOptions)DropdownMenuItem(value:note.document.path,
                                child:Text(_journalTargetLabel(note),maxLines:1,overflow:TextOverflow.ellipsis))],
                            onChanged:(value)=>setState(()=>journalTarget=value??''))),
                        SizedBox(width:filterWidth,child:DropdownButton<String>(
                          isExpanded:true,
                          value: eventKinds.contains(journalAction)
                              ? journalAction
                              : '',
                          items: [
                            const DropdownMenuItem(
                              value: '',
                              child: Text('Все действия'),
                            ),
                            for (final kind in eventKinds)
                              DropdownMenuItem(value: kind, child: Text(kind,maxLines:1,overflow:TextOverflow.ellipsis)),
                          ],
                          onChanged: (v) =>
                              setState(() => journalAction = v ?? ''),
                        )),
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
                        OutlinedButton.icon(
                          icon: const Icon(Icons.download_outlined),
                          label: const Text('Экспорт CSV'),
                          onPressed: activeStore == null || journalFiltered.isEmpty
                              ? null : () => _exportJournal(journalFiltered),
                        ),
                      ] else ...[
                        if (s.groupKey.isNotEmpty)
                          SizedBox(width:filterWidth,child:DropdownButton<String>(
                            isExpanded:true,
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
                          )),
                        SizedBox(width:filterWidth,child:DropdownButton<String>(
                          value: sort,
                          isExpanded:true,
                          items: ['Название', 'Я–А', 'Недавние',
                            if(s.key=='arachnids')...['Корм: старые записи','Грунт: старые записи'],
                            if(s.key=='plants')'Полив: старые записи']
                              .map(
                                (x) => DropdownMenuItem(value: x, child: Text(x,
                                  maxLines:1,overflow:TextOverflow.ellipsis)),
                              )
                              .toList(),
                          onChanged: (x) => setState(() => sort = x ?? sort),
                        )),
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
                            contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                            minLeadingWidth: 32,
                            horizontalTitleGap: 8,
                            leading: CircleAvatar(
                              radius: 16,
                              child: Icon(_sectionIcon(s.key), size: 18),
                            ),
                            title: Text(e.title),
                            subtitle: Text([
                              e.hasTime ? lifeLocalTime(e.date).replaceFirst('T', ' ') : lifeDay(e.date),
                              if (e.detail.isNotEmpty) e.detail,
                            ].join(' · ')),
                            trailing: e.sourcePath.isNotEmpty && e.sourcePath != e.path
                                ? IconButton(
                                    tooltip: 'Открыть запись журнала',
                                    icon: const Icon(Icons.open_in_new),
                                    onPressed: () => openLifeNote(context, ref, e.sourcePath),
                                  )
                                : null,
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
                        final last = byPath[n.document.path]?.firstOrNull;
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
                                              if(canQr&&_id(n).trim().isNotEmpty)
                                                Align(alignment:Alignment.centerLeft,child:Container(
                                                  margin:const EdgeInsets.only(top:3,bottom:3),
                                                  padding:const EdgeInsets.symmetric(horizontal:6,vertical:2),
                                                  decoration:BoxDecoration(color:cs.primaryContainer,borderRadius:BorderRadius.circular(6)),
                                                  child:Text(_id(n),style:Theme.of(context).textTheme.labelMedium?.copyWith(color:cs.onPrimaryContainer)),
                                                )),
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
                                  if(canQr) ...[
                                    const SizedBox(height:8),
                                    CareQuickFacts(section:s.key,events:byPath[n.document.path]??const [],now:now),
                                  ],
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
                                          if (!(canQr&&k=='id') && lifeText(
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
  BuildContext context, WidgetRef ref, LifeSection s, ParsedNote note,
  {String? initialAction}
) async {
  final actions = s.key == 'arachnids' ? careActions : s.actions;
  if (actions.isEmpty||initialAction!=null&&!actions.contains(initialAction)) return;
  final vault = ref.read(vaultControllerProvider);
  final session = ref.read(sessionControllerProvider);
  final sync = ref.read(syncControllerProvider);
  if (!vault.ready || session.locked || session.busy) return;
  final store = vault.store;
  final profile = session.activeProfileId;
  bool current() => context.mounted && vault.ready && identical(vault.store, store) &&
      !session.locked && !session.busy && session.activeProfileId == profile;
  final choice = initialAction??await showModalBottomSheet<String>(
    context: context, showDragHandle: true,
    builder: (c) => _CollectionDialogGuard(profile:profile,store:store,child:SafeArea(child: ListView(shrinkWrap: true, children: [
      Text('  ${lifeTitle(note)}', style: Theme.of(c).textTheme.titleLarge),
      for (final action in actions)
        ListTile(leading: Icon(_sectionIcon(s.key)), title: Text(action), onTap: () => Navigator.pop(c, action)),
    ]))),
  );
  if (choice == null || !context.mounted || !current()) return;
  final saved = await showDialog<bool>(
    context: context, barrierDismissible: false,
    builder: (_) => _CollectionDialogGuard(profile:profile,store:store,child:CollectionActionEditor(title: lifeTitle(note), action: choice,
      showResult: s.key == 'arachnids', save: (draft) async {
        if (!current()) throw StateError('Хранилище было переключено. Запись отменена.');
        if (s.key == 'arachnids') {
          await CareBatchService(vault,sync).record(
            targets: [(path:note.document.path,id:_id(note))],action:choice,at:draft.at,
            expectedStore:store,result:draft.result,comment:draft.comment);
        } else {
          final document = await vault.read(note.document.path);
          if (!current() || document == null) throw StateError('Карточка недоступна');
          final latest = vault.parser.validate(document);
          if (!s.includes(latest) || latest.document.text != note.document.text) {
            throw StateError('Карточка изменилась. Откройте её заново.');
          }
          final now=DateTime.now(),file='$actionJournalFolder/${lifeDay(draft.at)}-${s.key}-${lifeNewId(now)}.md';
          await sync.saveNewNoteQueued(file,lifeMarkdown({
            'type':'vault-action','section':s.key,'target_path':latest.document.path,
            'target_title':lifeTitle(latest),'action':choice,'day':lifeDay(draft.at),
            'occurred_at':lifeLocalTime(draft.at),'created':now.toUtc().toIso8601String(),
            'comment':draft.comment,
          },choice,draft.comment),expectedStore:store);
        }
      })),
  );
  if(saved==true&&context.mounted&&current()){
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Записано локально')));
  }
}

class _CollectionDialogGuard extends ConsumerWidget {
  const _CollectionDialogGuard({required this.profile,required this.store,required this.child});
  final String? profile;
  final EncryptedObjectStore store;
  final Widget child;
  @override
  Widget build(BuildContext context,WidgetRef ref){
    final vault=ref.watch(vaultControllerProvider),session=ref.watch(sessionControllerProvider);
    if(vault.ready&&identical(vault.store,store)&&!session.locked&&!session.busy&&session.activeProfileId==profile)return child;
    WidgetsBinding.instance.addPostFrameCallback((_){
      if(context.mounted&&ModalRoute.of(context)?.isCurrent==true)Navigator.of(context).pop();
    });
    return const SafeArea(child:Center(child:Text('Хранилище закрыто')));
  }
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
