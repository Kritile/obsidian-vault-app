import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../app/providers.dart';
import '../../app/task_controller.dart';
import '../../core/tasks/task_models.dart';
import '../../core/vault/vault_models.dart';
import '../../shared/page_scaffold.dart';
import '../projects/project_forms.dart';
import '../vault/note_screen.dart';

class TasksScreen extends ConsumerStatefulWidget {
  const TasksScreen({super.key});

  @override
  ConsumerState<TasksScreen> createState() => _TasksScreenState();
}

class _TasksScreenState extends ConsumerState<TasksScreen> {
  var _view = TaskView.inbox;
  var _mode = 'list';
  var _calendarDay = DateTime.now();
  String? _kanbanProject;
  Object? _searchStore;
  bool _searchVisible=false;
  String _query='';
  String _priorityFilter='all';
  String? _projectFilter;
  int _searchRevision=0;
  final _taskListScroll=ScrollController();

  @override
  void dispose(){
    _taskListScroll.dispose();
    super.dispose();
  }

  void _toggleSearch(){
    if(_taskListScroll.hasClients)_taskListScroll.jumpTo(0);
    setState((){
      if(_searchVisible){_resetSearch(close:true);}else{_searchVisible=true;}
    });
  }

  void _resetSearch({bool close=false}) {
    _query='';
    _searchRevision++;
    if(close) {_searchVisible=false;_priorityFilter='all';_projectFilter=null;}
  }

  String _normalizeSearch(String value)=>value.toLowerCase().replaceAll('ё','е');
  List<String> get _searchTerms=>_normalizeSearch(_query).trim().split(RegExp(r'\s+')).where((part)=>part.isNotEmpty).toList(growable:false);
  bool _matches(List<String> terms,Iterable<String> fields){
    if(terms.isEmpty)return true;
    final text=_normalizeSearch(fields.join(' '));
    return terms.every(text.contains);
  }

  @override
  Widget build(BuildContext context) {
    final vault = ref.watch(vaultControllerProvider);
    final session=ref.watch(sessionControllerProvider);
    if(session.locked)return const SizedBox.shrink();
    final controller = ref.watch(taskControllerProvider);
    final activeStore=vault.ready?vault.store:null;
    if(!identical(activeStore,_searchStore)){
      _searchStore=activeStore;
      _resetSearch(close:true);
      _kanbanProject=null;
      WidgetsBinding.instance.addPostFrameCallback((_){
        if(mounted&&identical(_searchStore,activeStore)&&_taskListScroll.hasClients){_taskListScroll.jumpTo(0);}
      });
    }
    final projects = vault.index.projects
        .where((note) => note.frontmatter['archived'] != true)
        .map((note) => note.frontmatter['project']?.toString() ?? note.title)
        .where((name) => name.trim().isNotEmpty).toSet().toList(growable: false);
    if (!projects.contains(_kanbanProject)) _kanbanProject = projects.firstOrNull;
    return PageScaffold(
      title: 'Задачи',
      subtitle:
          '${controller.select(TaskView.all).length} открытых · ${controller.embedded.where((item) => !item.task.completed).length} чекбоксов',
      actions: [
        if(_mode=='list') IconButton(
          tooltip:_searchVisible?'Закрыть поиск задач':'Поиск задач',
          onPressed:_toggleSearch,
          icon:Icon(_searchVisible?Icons.search_off:Icons.search),
        ),
        IconButton(
          tooltip: 'Новая задача',
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => CreateTaskScreen(projects: projects),
            ),
          ),
          icon: const Icon(Icons.add_task),
        ),
      ],
      child: Column(
        children: [
          if(controller.notificationError!=null)Padding(padding:const EdgeInsets.fromLTRB(10,0,10,6),
            child:Card(child:Padding(padding:const EdgeInsets.all(10),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              Text(controller.notificationError!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
              TextButton.icon(onPressed:controller.notificationsUpdating?null:controller.retryNotifications,
                icon:const Icon(Icons.refresh),label:const Text('Повторить напоминания')),
            ])))),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SegmentedButton<String>(
                segments: const [
                  ButtonSegment(
                    value: 'list',
                    label: Text('Список'),
                    icon: Icon(Icons.list),
                  ),
                  ButtonSegment(
                    value: 'calendar',
                    label: Text('Календарь'),
                    icon: Icon(Icons.calendar_month),
                  ),
                  ButtonSegment(
                    value: 'kanban',
                    label: Text('Kanban'),
                    icon: Icon(Icons.view_kanban),
                  ),
                ],
                selected: {_mode},
                onSelectionChanged: (value) =>
                    setState(() => _mode = value.first),
              ),
            ),
          ),
          Expanded(
            child: switch (_mode) {
              'calendar' => _calendar(controller),
              'kanban' => _kanban(controller, projects),
              _ => _list(controller, projects),
            },
          ),
        ],
      ),
    );
  }

  bool _priorityMatches(TaskDefinition task)=>switch(_priorityFilter){
    'all'=>true,
    'other'=>!const {'high','medium','low'}.contains(task.priority),
    _=>task.priority==_priorityFilter,
  };

  Widget _list(TaskController controller, List<String> projects) {
    final terms=_searchTerms;
    final candidates=controller.select(_view).where((task)=>_priorityMatches(task)&&_matches(terms,[
      task.title,task.project??'',task.path,task.note.body,
    ])).toList(growable:false);
    final tasks=candidates.where((task)=>_projectFilter==null||(task.project??'')==_projectFilter).toList(growable:false);
    final projectNames={...projects,...controller.tasks.map((task)=>task.project).whereType<String>().where((name)=>name.isNotEmpty),
      if(_projectFilter!=null&&_projectFilter!.isNotEmpty)_projectFilter!}.toList()..sort((a,b)=>a.toLowerCase().compareTo(b.toLowerCase()));
    final counts=<String,int>{};
    for(final task in candidates){counts.update(task.project??'',(value)=>value+1,ifAbsent:()=>1);}
    final embedded=_view==TaskView.inbox&&_priorityFilter=='all'&&_projectFilter==null
        ? controller.embedded.where((item)=>!item.task.completed && _matches(terms,[
            item.task.text,item.note.title,item.note.document.path,
          ])).toList(growable:false)
        : const <EmbeddedTask>[];
    // Filters and result cards share one vertical scroll surface. Keeping
    // fixed filter rows outside an Expanded list overflowed when the Fold
    // keyboard reduced available height; one sliver tree preserves focus.
    return CustomScrollView(
      controller:_taskListScroll,
      keyboardDismissBehavior:ScrollViewKeyboardDismissBehavior.onDrag,
      slivers:[
        SliverToBoxAdapter(child:Column(mainAxisSize:MainAxisSize.min,children:[
        SizedBox(
          height: 48,
          child: ListView(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            scrollDirection: Axis.horizontal,
            children: [
              for (final item in TaskView.values)
                Padding(
                  padding: const EdgeInsets.only(right: 7),
                  child: ChoiceChip(
                    label: Text(_viewLabel(item)),
                    selected: _view == item,
                    onSelected: (_) => setState(() => _view = item),
                  ),
                ),
            ],
          ),
        ),
        if(_searchVisible)
          Padding(padding:const EdgeInsets.fromLTRB(12,4,12,8),child:TextFormField(
            key:ValueKey((_searchStore,_searchRevision)),initialValue:_query,
            textInputAction:TextInputAction.search,
            decoration:InputDecoration(
              hintText:'Поиск по задачам',
              prefixIcon:const Icon(Icons.search),
              suffixIcon:_query.isEmpty?null:IconButton(
                tooltip:'Очистить поиск задач',
                onPressed:()=>setState(_resetSearch),icon:const Icon(Icons.clear)),
            ),
            onChanged:(value)=>setState(()=>_query=value),
          )),
        if(_searchVisible)
          Padding(padding:const EdgeInsets.fromLTRB(12,0,12,8),child:DropdownButtonFormField<String>(
            key:ValueKey((_searchStore,_priorityFilter)),initialValue:_priorityFilter,isExpanded:true,
            decoration:const InputDecoration(prefixIcon:Icon(Icons.flag_outlined),labelText:'Приоритет'),
            items:const [
              DropdownMenuItem(value:'all',child:Text('Все приоритеты')),
              DropdownMenuItem(value:'high',child:Text('Высокий')),
              DropdownMenuItem(value:'medium',child:Text('Средний')),
              DropdownMenuItem(value:'low',child:Text('Низкий')),
              DropdownMenuItem(value:'other',child:Text('Другой')),
            ],
            onChanged:(value)=>setState(()=>_priorityFilter=value??'all'),
          )),
        if(_searchVisible)
          Padding(padding:const EdgeInsets.fromLTRB(12,0,12,4),child:SingleChildScrollView(
            scrollDirection:Axis.horizontal,child:Row(children:[
              ChoiceChip(key:const ValueKey('task-project-all'),label:Text('Все проекты · ${candidates.length}'),
                selected:_projectFilter==null,onSelected:(_)=>setState(()=>_projectFilter=null)),
              const SizedBox(width:6),
              ChoiceChip(key:const ValueKey('task-project-unassigned'),label:Text('Без проекта · ${counts['']??0}'),
                selected:_projectFilter=='',onSelected:(_)=>setState(()=>_projectFilter='')),
              for(final project in projectNames)...[
                const SizedBox(width:6),
                Tooltip(message:projects.contains(project)?project:'$project · нет активной карточки проекта',
                  child:ChoiceChip(key:ValueKey('task-project:$project'),
                    label:ConstrainedBox(constraints:const BoxConstraints(maxWidth:180),
                      child:Text('$project · ${counts[project]??0}',overflow:TextOverflow.ellipsis,maxLines:1)),
                    selected:_projectFilter==project,onSelected:(_)=>setState(()=>_projectFilter=project))),
              ],
            ]))),
        if(terms.isNotEmpty||_priorityFilter!='all'||_projectFilter!=null)
          Padding(padding:const EdgeInsets.fromLTRB(16,0,16,6),
            child:Align(alignment:Alignment.centerLeft,child:Text('Найдено: ${tasks.length+embedded.length}',
              style:Theme.of(context).textTheme.labelMedium))),
        ])),
        SliverPadding(
          padding:const EdgeInsets.fromLTRB(10,4,10,28),
          sliver:SliverList(delegate:SliverChildListDelegate([
              if (tasks.isEmpty && embedded.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(28),
                  child: Center(child: Text(terms.isNotEmpty?'По запросу ничего не найдено':_priorityFilter!='all'||_projectFilter!=null?'По фильтру ничего не найдено':'В этом представлении задач нет')),
                ),
              for (final task in tasks)
                _TaskTile(task: task, projects: projects),
              if (embedded.isNotEmpty) ...[
                const Padding(
                  padding: EdgeInsets.fromLTRB(8, 20, 8, 8),
                  child: Text(
                    'Чекбоксы в заметках',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
                for (final item in embedded)
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.check_box_outline_blank),
                      title: Text(item.task.text),
                      subtitle: Text(item.note.title),
                      trailing: TextButton(
                        onPressed: () => ref
                            .read(taskControllerProvider)
                            .convertEmbedded(item),
                        child: const Text('В задачу'),
                      ),
                      onTap: () => _open(item.note),
                    ),
                  ),
              ],
            ])),
        ),
      ],
    );
  }

  Widget _calendar(TaskController controller) {
    final day=taskDay(_calendarDay);
    final tasks=controller.tasks.where((task)=>
      (task.scheduled!=null&&taskDay(task.scheduled!)==day)||
      (task.due!=null&&taskDay(task.due!)==day)).toList();
    return LayoutBuilder(
      builder: (context, constraints) {
        final calendar=constraints.maxWidth<330
          ? _CompactTaskCalendar(selected:_calendarDay,onSelected:(value)=>setState(()=>_calendarDay=value),
              taskDays:{for(final task in controller.tasks)...[task.scheduled,task.due].whereType<DateTime>().map(taskDay)})
          : CalendarDatePicker(initialDate:_calendarDay,firstDate:DateTime(2000),lastDate:DateTime(2100,12,31),
              onDateChanged:(value)=>setState(()=>_calendarDay=value));
        final list = ListView(
          padding: const EdgeInsets.all(10),
          children: [
            Text(
              DateFormat('d MMMM yyyy', 'ru').format(_calendarDay),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            if (tasks.isEmpty)
              const Card(child: ListTile(title: Text('Задач на эту дату нет'))),
            for (final task in tasks) _TaskTile(task: task, projects: const []),
          ],
        );
        return constraints.maxWidth >= 760
            ? Row(
                children: [
                  Expanded(child: calendar),
                  Expanded(child: list),
                ],
              )
            : Column(
                children: [
                  calendar,
                  Expanded(child: list),
                ],
              );
      },
    );
  }

  Widget _kanban(TaskController controller, List<String> projects) {
    if (projects.isEmpty) {
      return const Center(child: Text('Сначала создайте проект'));
    }
    final selected = _kanbanProject ?? projects.first;
    final projectNote = ref
        .read(vaultControllerProvider)
        .index
        .projects
        .where(
          (note) =>
              (note.frontmatter['project']?.toString() ?? note.title) ==
              selected,
        )
        .firstOrNull;
    final tasks = controller.tasks
        .where((task) => task.project == selected)
        .toList();
    final columns = _kanbanColumns(projectNote).toList();
    final known = columns.map((column) => column.id).toSet();
    for (final status in tasks.map((task) => task.statusId).toSet()) {
      if (!known.contains(status)) columns.add((id:status,title:'Статус: $status'));
    }
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  key: ValueKey(selected),
                  initialValue: selected,
                  decoration: const InputDecoration(labelText: 'Проект'),
                  items: projects
                      .map(
                        (item) =>
                            DropdownMenuItem(value: item, child: Text(item)),
                      )
                      .toList(),
                  onChanged: (value) => setState(() => _kanbanProject = value),
                ),
              ),
              IconButton(
                tooltip: 'Настроить колонки',
                onPressed: projectNote == null
                    ? null
                    : () => _editKanban(controller, projectNote, columns),
                icon: const Icon(Icons.tune),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Expanded(
          child:LayoutBuilder(builder:(context,constraints){
            final columnWidth=constraints.maxWidth<330?(constraints.maxWidth-24).clamp(120.0,290.0).toDouble():290.0;
            return ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 20),
            children: [
              for (final column in columns)
                DragTarget<TaskDefinition>(
                  onAcceptWithDetails: (details) =>
                      _setKanbanStatus(controller, details.data, column.id),
                  builder: (context, candidates, _) => Container(
                    width: columnWidth,
                    margin: const EdgeInsets.only(right: 10),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: candidates.isEmpty
                          ? Theme.of(context).colorScheme.surfaceContainerLow
                          : Theme.of(context).colorScheme.primaryContainer,
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: ListView(
                      children: [
                        Text(
                          column.title,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 8),
                        for (final task in tasks.where(
                          (item) => item.statusId == column.id,
                        ))
                          LongPressDraggable<TaskDefinition>(
                            data: task,
                            feedback: Material(
                              elevation: 8,
                              borderRadius: BorderRadius.circular(14),
                              child: SizedBox(
                                width: columnWidth-20,
                                child: _KanbanCard(task: task),
                              ),
                            ),
                            childWhenDragging: Opacity(
                              opacity: .35,
                              child: _KanbanCard(task: task),
                            ),
                            child: _KanbanCard(task:task,columns:columns,
                              onStatus:(status)=>_setKanbanStatus(controller,task,status),
                              onOpen:()=>_open(task.note)),
                          ),
                      ],
                    ),
                  ),
                ),
            ],
          );}),
        ),
      ],
    );
  }

  Future<void> _setKanbanStatus(
    TaskController controller,
    TaskDefinition task,
    String status,
  ) async {
    try {
      await controller.setStatusId(task, status);
    } on TaskDependencyBlocked {
      if (!mounted) return;
      final force = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Есть незавершённые зависимости'),
          content: const Text('Переместить задачу в «Готово» принудительно?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Отмена'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Завершить'),
            ),
          ],
        ),
      );
      if (force == true && mounted) {
        try {
          await controller.setStatusId(task, status, force: true);
        } catch (error) {
          if (mounted) ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text('Не удалось изменить задачу: $error')));
        }
      }
    } catch (error) {
      if (mounted) ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text('Не удалось изменить задачу: $error')));
    }
  }

  List<({String id, String title})> _kanbanColumns(ParsedNote? project) {
    final raw = project?.frontmatter['kanban_columns'];
    if (raw is List) {
      final seen = <String>{};
      final parsed = raw
          .whereType<Map>()
          .map((item) {
            final map = Map<String, Object?>.from(item);
            return (
              id: map['id']?.toString() ?? '',
              title: map['title']?.toString() ?? '',
            );
          })
          .where((item) => item.id.trim().isNotEmpty && item.title.trim().isNotEmpty && seen.add(item.id))
          .toList();
      if (parsed.isNotEmpty) return parsed;
    }
    return const [
      (id: 'todo', title: 'Запланировано'),
      (id: 'in-progress', title: 'В работе'),
      (id: 'blocked', title: 'Заблокировано'),
      (id: 'done', title: 'Готово'),
    ];
  }

  Future<void> _editKanban(
    TaskController controller,
    ParsedNote project,
    List<({String id, String title})> current,
  ) async {
    final vault = ref.read(vaultControllerProvider);
    final session = ref.read(sessionControllerProvider);
    if (!vault.ready || session.locked || session.busy) return;
    final store = vault.store;
    final profileId = session.activeProfileId;
    final result = await showDialog<List<({String id, String title})>>(
      context: context,
      builder: (_) => _KanbanColumnsDialog(columns: current),
    );
    if (!mounted || result == null || session.locked || session.busy ||
        session.activeProfileId != profileId || !vault.ready || !identical(vault.store, store)) {
      return;
    }
    try {
      await controller.setKanbanColumns(project, result);
    } catch (error) {
      if (mounted) ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text('Не удалось сохранить колонки: $error')));
    }
  }

  void _open(ParsedNote note) => Navigator.of(
    context,
  ).push(MaterialPageRoute(builder: (_) => NoteScreen(note: note)));
}

class _CompactTaskCalendar extends StatefulWidget {
  const _CompactTaskCalendar({required this.selected,required this.onSelected,required this.taskDays});
  final DateTime selected;
  final ValueChanged<DateTime> onSelected;
  final Set<DateTime> taskDays;
  @override State<_CompactTaskCalendar> createState()=>_CompactTaskCalendarState();
}
class _CompactTaskCalendarState extends State<_CompactTaskCalendar> {
  late DateTime _month=DateTime(widget.selected.year,widget.selected.month);
  @override
  void didUpdateWidget(covariant _CompactTaskCalendar oldWidget){
    super.didUpdateWidget(oldWidget);
    if(taskDay(oldWidget.selected)!=taskDay(widget.selected))_month=DateTime(widget.selected.year,widget.selected.month);
  }
  void _shift(int value)=>setState(()=>_month=DateTime(_month.year,_month.month+value));
  @override
  Widget build(BuildContext context){
    final days=DateTime(_month.year,_month.month+1,0).day;
    final start=_month.weekday-1;
    final selected=taskDay(widget.selected),colors=Theme.of(context).colorScheme;
    return Padding(padding:const EdgeInsets.symmetric(horizontal:10),child:Column(mainAxisSize:MainAxisSize.min,children:[
      Row(children:[
        IconButton(tooltip:'Предыдущий месяц',constraints:const BoxConstraints.tightFor(width:34,height:36),padding:EdgeInsets.zero,
          onPressed:_month.year>2000||_month.month>1?()=>_shift(-1):null,icon:const Icon(Icons.chevron_left)),
        Expanded(child:Text(DateFormat('MMMM yyyy','ru').format(_month),textAlign:TextAlign.center,maxLines:1,overflow:TextOverflow.ellipsis)),
        IconButton(tooltip:'Следующий месяц',constraints:const BoxConstraints.tightFor(width:34,height:36),padding:EdgeInsets.zero,
          onPressed:_month.year<2100||_month.month<12?()=>_shift(1):null,icon:const Icon(Icons.chevron_right)),
      ]),
      Row(children:[for(final label in ['Пн','Вт','Ср','Чт','Пт','Сб','Вс'])
        Expanded(child:Text(label,textAlign:TextAlign.center,style:const TextStyle(fontSize:11)))]),
      GridView.count(crossAxisCount:7,shrinkWrap:true,physics:const NeverScrollableScrollPhysics(),
        childAspectRatio:1.15,crossAxisSpacing:2,mainAxisSpacing:2,children:[
          for(var i=0;i<start;i++)const SizedBox(),
          for(var i=1;i<=days;i++)
            Builder(builder:(context){
              final day=DateTime(_month.year,_month.month,i);
              final active=day==selected,hasTask=widget.taskDays.contains(day);
              final foreground=active?colors.onPrimaryContainer:colors.onSurface;
              return Semantics(label:DateFormat('d MMMM yyyy','ru').format(day),selected:active,button:true,
                value:hasTask?'Есть задачи':null,
                child:Material(color:active?colors.primaryContainer:Colors.transparent,
                  borderRadius:BorderRadius.circular(7),
                  child:InkWell(key:ValueKey('task-calendar-day:${DateFormat('yyyy-MM-dd').format(day)}'),
                    borderRadius:BorderRadius.circular(7),onTap:()=>widget.onSelected(day),
                    child:Stack(alignment:Alignment.center,children:[
                      Text('$i',style:TextStyle(fontSize:12,color:foreground)),
                      if(hasTask)Positioned(bottom:2,child:Container(width:4,height:4,decoration:BoxDecoration(
                        color:active?colors.onPrimaryContainer:colors.primary,shape:BoxShape.circle))),
                    ]),
                  ),
                ));
            }),
        ]),
    ]));
  }
}

/// Column identifiers are stable. Clearing a label is an error, not an
/// implicit deletion of a column and the tasks assigned to it.
class _KanbanColumnsDialog extends StatefulWidget {
  const _KanbanColumnsDialog({required this.columns});
  final List<({String id,String title})> columns;
  @override
  State<_KanbanColumnsDialog> createState()=>_KanbanColumnsDialogState();
}
class _KanbanColumnsDialogState extends State<_KanbanColumnsDialog> {
  late final List<({String id,TextEditingController text})> editors;
  String? error;
  @override
  void initState() {
    super.initState();
    editors=widget.columns.map((item)=>(id:item.id,text:TextEditingController(text:item.title))).toList();
  }
  @override
  void dispose() {
    for(final editor in editors) {editor.text.dispose();}
    super.dispose();
  }
  void submit() {
    if (editors.any((item)=>item.text.text.trim().isEmpty)) {
      setState(()=>error='Название каждой колонки должно быть заполнено.');
      return;
    }
    Navigator.pop(context,editors.map((item)=>(id:item.id,title:item.text.text.trim())).toList());
  }
  @override
  Widget build(BuildContext context)=>AlertDialog(
    insetPadding:const EdgeInsets.symmetric(horizontal:12,vertical:16),
    scrollable:true,
    title:const Text('Колонки Kanban'),
    content:SizedBox(width:420,child:Column(mainAxisSize:MainAxisSize.min,children:[
      for(final editor in editors)
        Padding(padding:const EdgeInsets.only(bottom:8),child:TextField(controller:editor.text,
          decoration:InputDecoration(labelText:editor.id))),
      if(error!=null) Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
    ])),
    actions:[
      TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Отмена')),
      FilledButton(onPressed:submit,child:const Text('Сохранить')),
    ],
  );
}

class _TaskTile extends ConsumerWidget {
  const _TaskTile({required this.task, required this.projects});
  final TaskDefinition task;
  final List<String> projects;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.read(taskControllerProvider);
    final blocked = controller.isBlocked(task);
    return Card(
      child: ListTile(
        leading: Checkbox(
          value: task.completed,
          onChanged: (value) async {
            try {
              await controller.setComplete(task, value ?? false);
            } on TaskDependencyBlocked {
              if (!context.mounted) return;
              final force = await showDialog<bool>(
                context: context,
                builder: (context) => AlertDialog(
                  title: const Text('Есть незавершённые зависимости'),
                  content: const Text('Завершить задачу принудительно?'),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('Отмена'),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text('Завершить'),
                    ),
                  ],
                ),
              );
              if (force == true && context.mounted) {
                try {
                  await controller.setComplete(task, true, force: true);
                } catch (error) {
                  if (context.mounted) ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text('Не удалось изменить задачу: $error')));
                }
              }
            } catch (error) {
              if (context.mounted) ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text('Не удалось изменить задачу: $error')));
            }
          },
        ),
        title: Text(
          task.title,
          style: task.completed
              ? const TextStyle(decoration: TextDecoration.lineThrough)
              : null,
        ),
        subtitle: Text(
          [
            task.project ?? 'Inbox',
            'Приоритет: ${_priorityLabel(task.priority)}',
            if(task.scheduled!=null)'План: ${DateFormat('d MMM','ru').format(task.scheduled!)}',
            if(task.due!=null)'Срок: ${DateFormat('d MMM','ru').format(task.due!)}',
            if (blocked) 'заблокирована',
            if (task.recurrence != null) 'повторяется',
          ].join(' · '),
        ),
        trailing: PopupMenuButton<String>(
          tooltip:'Действия задачи',
          onSelected:(value)async{
            if(value=='dates'){
              await showDialog<void>(context:context,barrierDismissible:false,builder:(_)=>_TaskDatesDialog(task:task,
                onSave:(due,scheduled)=>controller.setSchedule(task,due:due,scheduled:scheduled)));
              return;
            }
            if(value.startsWith('priority:')){
              try{await controller.setPriority(task,value.substring(9));}
              catch(error){if(context.mounted) ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content:Text('Не удалось изменить приоритет: $error')));}
              return;
            }
            if(value.startsWith('project:')){
              try{await controller.assignProject(task,value.substring(8));}
              catch(error){if(context.mounted)ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content:Text('Не удалось назначить проект: $error')));}
            }
          },
          itemBuilder:(_)=>[
            const PopupMenuItem(value:'dates',child:Text('План и срок')),
            const PopupMenuDivider(),
            for(final priority in ['high','medium','low'])
              PopupMenuItem(value:'priority:$priority',enabled:task.priority!=priority,
                child:Text('Приоритет: ${_priorityLabel(priority)}')),
            if(projects.isNotEmpty)const PopupMenuDivider(),
            for(final project in projects)PopupMenuItem(value:'project:$project',child:Text('Проект: $project')),
          ],
        ),
        onTap: () => Navigator.of(
          context,
        ).push(MaterialPageRoute(builder: (_) => NoteScreen(note: task.note))),
      ),
    );
  }
}

class _TaskDatesDialog extends StatefulWidget {
  const _TaskDatesDialog({required this.task,required this.onSave});
  final TaskDefinition task;
  final Future<void> Function(DateTime? due,DateTime? scheduled) onSave;
  @override State<_TaskDatesDialog> createState()=>_TaskDatesDialogState();
}
class _TaskDatesDialogState extends State<_TaskDatesDialog>{
  final _form=GlobalKey<FormState>();
  late final _scheduled=TextEditingController(text:_format(widget.task.scheduled));
  late final _due=TextEditingController(text:_format(widget.task.due));
  bool _saving=false;
  String? _error;
  static String _format(DateTime? value)=>value==null?'':DateFormat('yyyy-MM-dd').format(value);
  @override
  void dispose(){
    _scheduled.dispose();_due.dispose();super.dispose();
  }
  DateTime? _parse(String text)=>DateTime.tryParse(text.trim());
  String? _validate(String? value){
    final text=(value??'').trim();
    if(text.isEmpty)return null;
    final date=_parse(text);
    return date!=null&&RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(text)&&_format(date)==text
        ?null:'Введите корректную дату';
  }
  Future<void> _save()async{
    if(_saving||!_form.currentState!.validate())return;
    setState((){_saving=true;_error=null;});
    try{
      await widget.onSave(_parse(_due.text),_parse(_scheduled.text));
      if(mounted)Navigator.pop(context);
    }catch(error){
      if(mounted)setState(()=>_error='Не удалось сохранить: $error');
    }finally{
      if(mounted)setState(()=>_saving=false);
    }
  }
  @override
  Widget build(BuildContext context)=>PopScope(canPop:!_saving,child:AlertDialog(
    insetPadding:const EdgeInsets.symmetric(horizontal:12,vertical:16),scrollable:true,
    title:const Text('План и срок'),
    content:SizedBox(width:420,child:Form(key:_form,child:Column(mainAxisSize:MainAxisSize.min,children:[
      Text(widget.task.title,maxLines:2,overflow:TextOverflow.ellipsis),
      const SizedBox(height:8),
      const Text('ГГГГ-ММ-ДД. Пустое поле снимает дату. Напоминание не меняется.'),
      const SizedBox(height:12),
      TextFormField(controller:_scheduled,enabled:!_saving,validator:_validate,keyboardType:TextInputType.datetime,
        decoration:InputDecoration(labelText:'Плановая дата',suffixIcon:_scheduled.text.isEmpty?null:IconButton(
          tooltip:'Снять плановую дату',onPressed:_saving?null:()=>setState(_scheduled.clear),icon:const Icon(Icons.clear))),
        onChanged:(_)=>setState((){})),
      const SizedBox(height:10),
      TextFormField(controller:_due,enabled:!_saving,validator:_validate,keyboardType:TextInputType.datetime,
        decoration:InputDecoration(labelText:'Срок',suffixIcon:_due.text.isEmpty?null:IconButton(
          tooltip:'Снять срок',onPressed:_saving?null:()=>setState(_due.clear),icon:const Icon(Icons.clear))),
        onChanged:(_)=>setState((){})),
      if(_error!=null)Padding(padding:const EdgeInsets.only(top:8),child:Text(_error!,style:TextStyle(color:Theme.of(context).colorScheme.error))),
    ]))),
    actions:[
      TextButton(onPressed:_saving?null:()=>Navigator.pop(context),child:const Text('Отмена')),
      FilledButton(onPressed:_saving?null:_save,child:Text(_saving?'Сохранение…':'Сохранить')),
    ],
  ));
}

class _KanbanCard extends StatelessWidget {
  const _KanbanCard({required this.task,this.columns=const [],this.onStatus,this.onOpen});
  final TaskDefinition task;
  final List<({String id,String title})> columns;
  final ValueChanged<String>? onStatus;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context)=>Card(child:InkWell(onTap:onOpen,
    borderRadius:BorderRadius.circular(12),
    child:Padding(padding:const EdgeInsets.all(10),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Row(children:[
        Expanded(child:Text(task.title,style:const TextStyle(fontWeight:FontWeight.w600))),
        if(onStatus!=null)PopupMenuButton<String>(
          tooltip:'Изменить статус Kanban',
          padding:EdgeInsets.zero,
          initialValue:task.statusId,
          onSelected:onStatus,
          itemBuilder:(_)=>[
            for(final column in columns)PopupMenuItem(value:column.id,enabled:column.id!=task.statusId,
              child:Row(children:[
                if(column.id==task.statusId)...[const Icon(Icons.check,size:18),const SizedBox(width:8)],
                Expanded(child:Text(column.title,maxLines:2,overflow:TextOverflow.ellipsis)),
              ])),
          ],
        ),
      ]),
      const SizedBox(height:5),
      Text(task.due==null?task.priority:'${task.priority} · ${DateFormat('d MMM','ru').format(task.due!)}'),
    ])),
  ));
}

String _priorityLabel(String priority)=>switch(priority){
  'high'=>'высокий','medium'=>'средний','low'=>'низкий',_=>priority,
};

String _viewLabel(TaskView view) => switch (view) {
  TaskView.inbox => 'Inbox',
  TaskView.today => 'Сегодня',
  TaskView.overdue => 'Просрочено',
  TaskView.week => 'На неделе',
  TaskView.all => 'Все',
  TaskView.completed => 'Завершённые',
};

extension _FirstOrNull<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;
}
