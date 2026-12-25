import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../app/providers.dart';
import '../../core/vault/vault_models.dart';
import '../../core/vault/daily_note_service.dart';
import '../../core/vault/tomorrow_plan.dart';
import '../../core/crypto/encrypted_object_store.dart';
import 'create_daily_note_screen.dart';
import 'daily_metrics_dialog.dart';
import '../../shared/page_scaffold.dart';
import '../vault/note_screen.dart';
import 'training_form_screen.dart';

class DailyScreen extends ConsumerStatefulWidget {
  const DailyScreen({super.key});
  @override
  ConsumerState<DailyScreen> createState() => _DailyScreenState();
}

class _DailyScreenState extends ConsumerState<DailyScreen> {
  late DateTime _selected = _day(DateTime.now());
  bool _tomorrowSaving=false;

  @override
  Widget build(BuildContext context) {
    final controller = ref.watch(vaultControllerProvider);
    final end = DateTime(_selected.year,_selected.month,_selected.day+1)
        .subtract(const Duration(milliseconds: 1));
    final candidates = DailyNoteService.candidatesForDate(controller.index.notes,_selected);
    final entries = controller.index.workEntries(
      ReportPeriod(start: _selected, end: end, type: 'daily'),
    );
    final session = ref.watch(sessionControllerProvider);
    if(session.locked)return const Center(child:Text('Хранилище закрыто'));
    final canEdit = controller.ready && !session.busy;
    final trainings =
        controller.index.trainings
            .where((note) => _sameDay(note.date, _selected))
            .toList()
          ..sort(
            (a, b) => (a.frontmatter['time']?.toString() ?? '').compareTo(
              b.frontmatter['time']?.toString() ?? '',
            ),
          );
    final isToday = _sameDay(_selected, DateTime.now());
    final narrow = MediaQuery.sizeOf(context).width < 380;
    return PageScaffold(
      title: isToday ? 'Сегодня' : DateFormat('EEEE', 'ru').format(_selected),
      subtitle: DateFormat('d MMMM yyyy', 'ru').format(_selected),
      actions: [
        FilledButton.tonalIcon(
          onPressed: _addTraining,
          icon: const Icon(Icons.fitness_center),
          label: const Text('Тренировка'),
        ),
        FilledButton.icon(
          onPressed: _addWork,
          icon: const Icon(Icons.add),
          label: const Text('Работа'),
        ),
      ],
      child: ListView(
        padding: EdgeInsets.fromLTRB(narrow ? 8 : 20, 0, narrow ? 8 : 20, 28),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              child: Row(
                children: [
                  IconButton(
                    tooltip: 'Предыдущий день',
                    onPressed: () => _shift(-1),
                    icon: const Icon(Icons.chevron_left),
                  ),
                  Expanded(
                    child: TextButton.icon(
                      onPressed: _pickDate,
                      icon: const Icon(Icons.calendar_month_outlined),
                      label: Text(
                        DateFormat('EEE, d MMM', 'ru').format(_selected),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  if (!isToday)
                    IconButton(
                      tooltip: 'Сегодня',
                      onPressed: () =>
                          setState(() => _selected = _day(DateTime.now())),
                      icon: const Icon(Icons.today),
                    ),
                  IconButton(
                    tooltip: 'Следующий день',
                    onPressed: () => _shift(1),
                    icon: const Icon(Icons.chevron_right),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          _metrics(candidates),
          const SizedBox(height: 12),
          _SectionCard(
            title: 'Выполненная работа',
            icon: Icons.task_alt,
            empty: 'За этот день записей пока нет',
            children: entries
                .map(
                  (entry) => ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: CircleAvatar(
                      child: Text(
                        entry.hours.toStringAsFixed(
                          entry.hours % 1 == 0 ? 0 : 1,
                        ),
                      ),
                    ),
                    title: Text(entry.description),
                    subtitle: Text(
                      [ '${entry.hours} ч',...entry.projects.map((item) => '#$item') ].join(' · '),
                    ),
                    trailing: controller.workCodec.canEdit(entry) ?
                      IconButton(
                        tooltip:'Изменить запись о работе',
                        icon:const Icon(Icons.edit_outlined),
                        onPressed:canEdit?()=>_editWork(entry):null,
                      ) : IconButton(
                        tooltip:'Открыть исходную заметку',
                        icon:const Icon(Icons.description_outlined),
                        onPressed:()=>_openWorkSource(entry),
                      ),
                  ),
                )
                .toList(growable: false),
          ),
          const SizedBox(height: 12),
          _tomorrow(candidates,canEdit),
          const SizedBox(height:12),
          _SectionCard(
            title: 'Тренировки',
            icon: Icons.fitness_center,
            empty: 'Тренировок за этот день нет',
            trailing: IconButton(
              onPressed: _addTraining,
              icon: const Icon(Icons.add_circle_outline),
              tooltip: 'Добавить тренировку',
            ),
            children: trainings
                .map((training) {
                  final metrics =
                      training.frontmatter['metrics']
                          as Map<String, Object?>? ??
                      const {};
                  final assessment =
                      training.frontmatter['assessment']
                          as Map<String, Object?>? ??
                      const {};
                  final sport = _sportName(training);
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: CircleAvatar(
                      child: Text(
                        _sportIcon(
                          training.frontmatter['sport_key']?.toString(),
                        ),
                      ),
                    ),
                    title: Text(
                      '$sport${training.frontmatter['time'] == null ? '' : ' · ${training.frontmatter['time']}'}',
                    ),
                    subtitle: Text(
                      [
                        if (metrics['duration'] != null)
                          '${metrics['duration']} мин',
                        if (metrics['distance'] != null)
                          '${metrics['distance']} км',
                        if (metrics['avg_hr'] != null)
                          'пульс ${metrics['avg_hr']}',
                        if (assessment['load'] != null)
                          'нагрузка ${assessment['load']}',
                      ].join(' · '),
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => NoteScreen(note: training),
                      ),
                    ),
                  );
                })
                .toList(growable: false),
          ),
        ],
      ),
    );
  }

  Widget _metrics(List<ParsedNote> candidates) {
    final note = candidates.length == 1 && DailyNoteService.matchesDate(candidates.single,_selected)
        ? candidates.single : null;
    final downloadable = note != null && !note.document.remoteOnly && !note.document.metadataOnly;
    final vault = ref.watch(vaultControllerProvider);
    final session = ref.watch(sessionControllerProvider);
    final available = vault.ready && !session.locked && !session.busy;
    return _SectionCard(
      title:'Показатели дня',icon:Icons.monitor_heart_outlined,empty:'',
      trailing:downloadable ? IconButton(
        tooltip:'Изменить показатели',icon:const Icon(Icons.edit_outlined),
        onPressed:available ? ()=>_editMetrics(note) : null,
      ) : null,
      children:[
        if (note != null) ...[
          for (final entry in DailyNoteService.metricLabels.entries)
            Padding(padding:const EdgeInsets.only(top:10),child:Row(
              children:[
                Expanded(child:Text(entry.value)),
                Flexible(child:Text(
                  DailyNoteService.metricValue(note,entry.key).isEmpty
                      ? '—' : DailyNoteService.metricValue(note,entry.key),
                  textAlign:TextAlign.end,
                  style:Theme.of(context).textTheme.titleMedium,
                )),
              ],
            )),
          TextButton.icon(
            onPressed:()=>Navigator.of(context).push(MaterialPageRoute(builder:(_)=>NoteScreen(note:note))),
            icon:const Icon(Icons.description_outlined),
            label:const Text('Открыть заметку'),
          ),
          if(!downloadable) const Text('Сначала загрузите заметку.'),
        ] else if(candidates.isNotEmpty) ...[
          const Text('Дата не определена однозначно. Проверьте заметки:'),
          for(final candidate in candidates)
            TextButton(
              onPressed:()=>Navigator.of(context).push(MaterialPageRoute(builder:(_)=>NoteScreen(note:candidate))),
              child:Text(candidate.document.path),
            ),
        ] else ...[
          const Text('За этот день нет ежедневной заметки.'),
          TextButton.icon(
            onPressed:available ? ()=>Navigator.of(context).push(MaterialPageRoute(builder:(_)=>CreateDailyNoteScreen(date:_selected))) : null,
            icon:const Icon(Icons.add),label:const Text('Создать заметку'),
          ),
        ],
      ],
    );
  }

  Widget _tomorrow(List<ParsedNote> candidates,bool canEdit){
    final note=candidates.length==1&&DailyNoteService.matchesDate(candidates.single,_selected)?candidates.single:null;
    if(note==null){return const _SectionCard(title:'Планы на завтра',icon:Icons.event_note_outlined,
      empty:'Сначала выберите или создайте ежедневную заметку.',children:[]);}
    final local=!note.document.remoteOnly&&!note.document.metadataOnly;
    final plan=local?tomorrowPlanSection(note.document.text):null;
    final tasks=plan==null?const <TomorrowPlanTask>[]:tomorrowPlanTasks(plan);
    return _SectionCard(title:'Планы на завтра',icon:Icons.event_note_outlined,
      empty:'План пока не записан.',
      trailing:plan!=null&&plan.problem==null?IconButton(
        tooltip:'Изменить планы на завтра',icon:const Icon(Icons.edit_outlined),
        onPressed:canEdit&&!_tomorrowSaving?()=>_editTomorrow(note,plan):null,
      ):IconButton(tooltip:'Открыть исходную заметку',icon:const Icon(Icons.description_outlined),
        onPressed:()=>Navigator.of(context).push(MaterialPageRoute(builder:(_)=>NoteScreen(note:note)))),
      children:[
        if(plan==null)const Text('Сначала загрузите заметку.'),
        if(plan?.problem!=null)Text(plan!.problem!),
        if(tasks.isNotEmpty)...[
          const SizedBox(height:8),
          Text('${tasks.where((task)=>task.completed).length} из ${tasks.length} выполнено'),
          const SizedBox(height:4),
          LinearProgressIndicator(value:tasks.where((task)=>task.completed).length/tasks.length),
          for(final task in tasks)CheckboxListTile(
            key:ValueKey((note.document.path,task.marker)),dense:true,contentPadding:EdgeInsets.zero,
            controlAffinity:ListTileControlAffinity.leading,
            value:task.completed,title:Text(task.text),
            onChanged:!canEdit||_tomorrowSaving?null:(value){
              if(value!=null)_toggleTomorrowTask(note,task,value);
            }),
          ExpansionTile(tilePadding:EdgeInsets.zero,childrenPadding:const EdgeInsets.only(bottom:8),
            title:const Text('Весь план'),children:[Align(alignment:Alignment.centerLeft,child:SelectableText(plan!.text))]),
        ]else if(plan!=null&&plan.problem==null&&plan.text.isNotEmpty)
          Padding(padding:const EdgeInsets.only(top:10),child:Text(plan.text,maxLines:5,overflow:TextOverflow.ellipsis)),
      ]);
  }

  Future<void> _toggleTomorrowTask(ParsedNote note,TomorrowPlanTask task,bool completed)async{
    final vault=ref.read(vaultControllerProvider),session=ref.read(sessionControllerProvider);
    if(_tomorrowSaving||!vault.ready||session.locked||session.busy)return;
    final store=vault.store,date=_selected,profile=session.activeProfileId;
    void guard(){
      if(!mounted||!vault.ready||!identical(vault.store,store)||session.locked||
          session.busy||session.activeProfileId!=profile){
        throw StateError('Хранилище было переключено.');
      }
    }
    setState(()=>_tomorrowSaving=true);
    try{
      await ref.read(dailyNoteServiceProvider).toggleTomorrowTask(date:date,original:note,
        task:task,completed:completed,expectedStore:store,ensureAvailable:guard);
    }catch(error){
      if(mounted&&!session.locked&&identical(vault.ready?vault.store:null,store)&&session.activeProfileId==profile){
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content:Text('Не удалось изменить пункт плана: $error')));
      }
    }finally{
      if(mounted)setState(()=>_tomorrowSaving=false);
    }
  }

  Future<void> _editTomorrow(ParsedNote note,TomorrowPlanSection plan)async{
    final vault=ref.read(vaultControllerProvider),session=ref.read(sessionControllerProvider);
    if(!vault.ready||session.locked||session.busy)return;
    final store=vault.store,date=_selected,profile=session.activeProfileId;
    final service=ref.read(dailyNoteServiceProvider);
    void guard(){
      if(!mounted||!vault.ready||!identical(vault.store,store)||session.locked||session.busy||session.activeProfileId!=profile){
        throw StateError('Хранилище было переключено. Откройте форму заново.');
      }
    }
    await showDialog<void>(context:context,barrierDismissible:false,
      builder:(_)=>_DailyDialogGuard(profile:profile,store:store,child:_TomorrowPlanDialog(
        plan:plan,save:(body){
          guard();
          return service.updateTomorrowPlan(date:date,original:note,body:body,expectedStore:store,ensureAvailable:guard);
        },
      )));
  }

  Future<void> _editMetrics(ParsedNote note) async {
    final vault = ref.read(vaultControllerProvider);
    final session = ref.read(sessionControllerProvider);
    if (!vault.ready || session.locked || session.busy) return;
    final store = vault.store, date = _selected;
    final profile = session.activeProfileId;
    final service = ref.read(dailyNoteServiceProvider);
    void guard() {
      if (!mounted || !vault.ready || !identical(vault.store,store) ||
          session.locked || session.busy || session.activeProfileId != profile) {
        throw StateError('Хранилище было переключено. Откройте форму заново.');
      }
    }
    await showDialog<void>(
      context:context, barrierDismissible:false,
      builder:(_)=>_DailyDialogGuard(profile:profile,store:store,child:DailyMetricsDialog(note:note,save:(changes){
        guard();
        return service.updateMetrics(date:date,original:note,changes:changes,
            expectedStore:store,ensureAvailable:guard);
      })),
    );
  }

  void _shift(int days) => setState(() => _selected =
      DateTime(_selected.year,_selected.month,_selected.day+days));

  Future<void> _pickDate() async {
    final value = await showDatePicker(
      context: context,
      initialDate: _selected,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 3650)),
    );
    if (mounted && value != null) setState(() => _selected = _day(value));
  }

  void _openWorkSource(WorkEntry entry) {
    final note=ref.read(vaultControllerProvider).index.byPath(entry.sourcePath);
    if(note!=null) Navigator.of(context).push(MaterialPageRoute(builder:(_)=>NoteScreen(note:note)));
  }

  Future<void> _editWork(WorkEntry entry) async {
    final vault=ref.read(vaultControllerProvider);
    final session=ref.read(sessionControllerProvider);
    if(!vault.ready || session.locked || session.busy) return;
    final store=vault.store,profile=session.activeProfileId;
    final service=ref.read(dailyNoteServiceProvider);
    void guard(){
      if(!mounted || !vault.ready || !identical(vault.store,store) ||
          session.locked || session.busy || session.activeProfileId!=profile){
        throw StateError('Хранилище было переключено. Откройте форму заново.');
      }
    }
    await showDialog<void>(
      context:context,barrierDismissible:false,
      builder:(_)=>_DailyDialogGuard(profile:profile,store:store,child:_WorkEntryDialog(date:entry.date,initial:entry,
        save:(description,hours,projects){
          guard();
          return service.updateWorkEntry(original:entry,description:description,hours:hours,
            projects:projects,expectedStore:store,ensureAvailable:guard);
        })),
    );
  }

  Future<void> _addWork() async {
    final vault = ref.read(vaultControllerProvider);
    final session = ref.read(sessionControllerProvider);
    if (!vault.ready || session.locked || session.busy) return;
    final store = vault.store, date = _selected;
    final profile = session.activeProfileId;
    final service = ref.read(dailyNoteServiceProvider);
    await showDialog<void>(
      context: context, barrierDismissible: false,
      builder: (_) => _DailyDialogGuard(profile:profile,store:store,child:_WorkEntryDialog(date:date, save:(description,hours,projects) {
        if (!mounted || !vault.ready || !identical(vault.store,store) ||
            session.locked || session.busy || session.activeProfileId != profile) {
          throw StateError('Хранилище было переключено. Откройте форму заново.');
        }
        return service.addWorkEntry(date:date,description:description,hours:hours,projects:projects,expectedStore:store);
      })),
    );
  }

  void _addTraining() => Navigator.of(context).push(
    MaterialPageRoute(builder: (_) => TrainingFormScreen(date: _selected)),
  );

  static DateTime _day(DateTime value) =>
      DateTime(value.year, value.month, value.day);
  bool _sameDay(DateTime? left, DateTime right) =>
      left != null &&
      left.year == right.year &&
      left.month == right.month &&
      left.day == right.day;

  String _sportName(ParsedNote note) {
    final value = note.frontmatter['sport'];
    return value is List && value.isNotEmpty
        ? value.first.toString()
        : value?.toString() ?? 'Тренировка';
  }

  String _sportIcon(String? key) => switch (key) {
    'rowing' => '🚣',
    'bike' => '🚴',
    'rope' => '🪢',
    'tennis' => '🏓',
    _ => '🏃',
  };
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({
    required this.title,
    required this.icon,
    required this.empty,
    required this.children,
    this.trailing,
  });
  final String title;
  final IconData icon;
  final String empty;
  final List<Widget> children;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              ?trailing,
            ],
          ),
          if (children.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: Text(empty),
            )
          else
            ...children,
        ],
      ),
    ),
  );
}

class _WorkEntryDialog extends StatefulWidget {
  const _WorkEntryDialog({required this.date, required this.save,this.initial});
  final WorkEntry? initial;
  final DateTime date;
  final Future<void> Function(String description,double hours,List<String> projects) save;
  @override
  State<_WorkEntryDialog> createState()=>_WorkEntryDialogState();
}
class _WorkEntryDialogState extends State<_WorkEntryDialog> {
  late final description=TextEditingController(text:widget.initial?.description??'');
  late final hours=TextEditingController(text:widget.initial==null?'':widget.initial!.hours.toString());
  late final projects=TextEditingController(text:widget.initial?.projects.join(', ')??'');
  final form=GlobalKey<FormState>();
  bool busy=false;
  String? error;
  @override
  void dispose(){
    description.dispose();hours.dispose();projects.dispose();super.dispose();
  }
  Future<void> submit()async{
    if(busy||!form.currentState!.validate())return;
    setState((){busy=true;error=null;});
    try{
      await widget.save(description.text,double.parse(hours.text.replaceAll(',','.')),
        projects.text.split(',').map((item)=>item.trim()).where((item)=>item.isNotEmpty).toList());
      if(mounted){setState(()=>busy=false);Navigator.pop(context);}
    }catch(e){if(mounted)setState((){busy=false;error=e.toString();});}
  }
  @override
  Widget build(BuildContext context)=>PopScope(canPop:!busy,child:AlertDialog(
    title:Text('${widget.initial==null?'Работа':'Изменить работу'} · ${DateFormat('dd.MM.yyyy').format(widget.date)}'),
    content:SizedBox(width:440,child:SingleChildScrollView(child:Form(key:form, child:Column(
      mainAxisSize:MainAxisSize.min,children:[
        TextFormField(controller:description,enabled:!busy,autofocus:true,
          decoration:const InputDecoration(labelText:'Что сделано'),
          validator:(value)=>value==null||value.trim().isEmpty?'Введите описание':null),
        const SizedBox(height:12),
        TextFormField(controller:hours,enabled:!busy,
          keyboardType:const TextInputType.numberWithOptions(decimal:true),
          decoration:const InputDecoration(labelText:'Часы'),
          validator:(value){
            final n=double.tryParse((value??'').replaceAll(',','.'));
            return n==null||!n.isFinite||n<=0?'Введите положительное число':null;
          }),
        const SizedBox(height:12),
        TextFormField(controller:projects,enabled:!busy,decoration:const InputDecoration(labelText:'Проекты через запятую')),
        if(error!=null)Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
      ],
    )))),
    actions:[
      TextButton(onPressed:busy?null:()=>Navigator.pop(context),child:const Text('Отмена')),
      FilledButton(onPressed:busy?null:submit,child:Text(busy?'Сохранение…':'Сохранить')),
    ],
  ));
}

class _DailyDialogGuard extends ConsumerWidget{
  const _DailyDialogGuard({required this.profile,required this.store,required this.child});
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
    return const Dialog(child:Padding(padding:EdgeInsets.all(16),child:Text('Хранилище закрыто')));
  }
}

class _TomorrowPlanDialog extends StatefulWidget{
  const _TomorrowPlanDialog({required this.plan,required this.save});
  final TomorrowPlanSection plan;
  final Future<void> Function(String) save;
  @override
  State<_TomorrowPlanDialog> createState()=>_TomorrowPlanDialogState();
}
class _TomorrowPlanDialogState extends State<_TomorrowPlanDialog>{
  final form=GlobalKey<FormState>();
  late final body=TextEditingController(text:widget.plan.text);
  bool busy=false;
  String? error;
  @override
  void dispose(){body.dispose();super.dispose();}
  Future<void> submit()async{
    if(busy||!form.currentState!.validate())return;
    setState((){busy=true;error=null;});
    try{
      await widget.save(body.text);
      if(mounted){setState(()=>busy=false);Navigator.pop(context);}
    }catch(error){if(mounted)setState((){busy=false;this.error=error.toString();});}
  }
  @override
  Widget build(BuildContext context)=>PopScope(canPop:!busy,child:AlertDialog(
    title:const Text('Планы на завтра'),
    content:SingleChildScrollView(child:SizedBox(width:440,child:Form(key:form,
      child:Column(mainAxisSize:MainAxisSize.min,children:[
        TextFormField(controller:body,enabled:!busy,minLines:4,maxLines:9,
          decoration:const InputDecoration(labelText:'План на завтра',alignLabelWithHint:true),
          validator:(value)=>tomorrowBodyError(normalizeTomorrowBody(value??''),widget.plan.level)),
        const SizedBox(height:8),
        const Text('Сохраняется только этот раздел. Пустое поле очищает его при сохранении.'),
        if(error!=null)Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
      ]),
    ))),
    actions:[
      TextButton(onPressed:busy?null:()=>Navigator.pop(context),child:const Text('Отмена')),
      FilledButton(onPressed:busy?null:submit,child:Text(busy?'Сохранение…':'Сохранить планы')),
    ],
  ));
}
