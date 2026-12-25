import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/vault/care_check_plan.dart';
import '../../core/vault/care_schedule.dart';
import '../../core/vault/life_history_cache.dart';
import '../../core/vault/life_hub.dart';
import '../vault/note_screen.dart';
import 'collections_hub_screen.dart';
import 'care_check_dialog.dart';

class CareScheduleScreen extends ConsumerStatefulWidget {
  const CareScheduleScreen({super.key});
  @override ConsumerState<CareScheduleScreen> createState()=>_CareScheduleScreenState();
}

class _CareScheduleScreenState extends ConsumerState<CareScheduleScreen>{
  final _history=LifeHistoryCache();
  String _filter='due',_section='all';
  Object? _store;

  bool _matches(CareScheduleEntry entry)=>switch(_filter){
    'due'=>entry.needsCheck,
    'upcoming'=>entry.due?.status==CareCheckStatus.upcoming,
    'paused'=>entry.due?.status==CareCheckStatus.paused,
    'issues'=>entry.issue!=null,
    _=>true,
  };

  String _status(CareScheduleEntry entry){
    if(entry.issue!=null){return switch(entry.issue!){
      CareScheduleIssue.duplicate=>'Дубли планов: требуется проверка',
      CareScheduleIssue.missingTarget=>'Карточка недоступна офлайн или перемещена',
      CareScheduleIssue.invalidPlan=>'Некорректный план: требуется проверка',
    };}
    return switch(entry.due!.status){
      CareCheckStatus.overdue=>'Просрочено: ${entry.due!.date}',
      CareCheckStatus.today=>'К проверке сегодня',
      CareCheckStatus.upcoming=>'Следующая проверка: ${entry.due!.date}',
      CareCheckStatus.paused=>'План на паузе',
    };
  }

  bool _current(Object? origin){
    final vault=ref.read(vaultControllerProvider);
    return mounted&&origin!=null&&vault.ready&&identical(vault.store,origin);
  }

  void _openExact(String path,Object? origin){
    if(!_current(origin))return;
    final note=ref.read(vaultControllerProvider).index.byPath(path);
    if(note!=null&&!note.document.remoteOnly&&!note.document.metadataOnly){
      Navigator.of(context).push(MaterialPageRoute(builder:(_)=>NoteScreen(note:note)));
    }else{ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content:Text('Заметка недоступна')));}
  }

  Future<void> _record(CareScheduleEntry entry,Object? origin)async{
    if(!_current(origin)||entry.issue!=null||entry.target==null||entry.plan==null)return;
    final plan=entry.plan!;
    final section=lifeSections.firstWhere((s)=>s.key==plan.section);
    final target=ref.read(vaultControllerProvider).index.byPath(plan.targetPath);
    // Do not redirect a stale action to a similarly named replacement.
    if(target==null||!section.includes(target)||target.document.text!=entry.target!.note.document.text||
        target.document.remoteOnly||target.document.metadataOnly){
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content:Text('Карточка изменилась. Обновите список.')));
      return;
    }
    await showCollectionAction(context,ref,section,target,initialAction:plan.action);
  }

  Future<void> _editPlan(CareScheduleEntry entry,Object? origin)async{
    if(!_current(origin)||entry.issue!=null||entry.target==null||entry.plan==null||entry.sources.length!=1)return;
    final plan=entry.plan!;
    final section=lifeSections.firstWhere((s)=>s.key==plan.section);
    await editCareCheckPlan(context,ref,section,entry.target!.note,plan.action,[(entry.sources.single,plan)]);
  }

  String _title(CareScheduleEntry entry){
    final note=entry.target?.note;
    if(note==null)return entry.plan?.targetPath??entry.sources.first.document.path;
    final id=lifeText(note.frontmatter['id']).trim();
    final title=lifeTitle(note);
    return id.isEmpty||id==title?title:'$id · $title';
  }

  Widget _card(CareScheduleEntry entry,Object? origin){
    final warn=entry.needsCheck||entry.issue!=null;
    final last=entry.target?.last,plan=entry.plan;
    final section=plan==null?null:lifeSections.firstWhere((s)=>s.key==plan.section);
    return Card(child:Padding(padding:const EdgeInsets.all(10),child:Column(
      crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        InkWell(onTap:entry.target==null||origin==null?null:()=>_openExact(entry.target!.note.document.path,origin),
          child:Text(_title(entry),style:Theme.of(context).textTheme.titleMedium)),
        if(section!=null)Text('${section.title} · ${plan!.action}'),
        const SizedBox(height:4),
        Text(_status(entry),style:TextStyle(color:warn?Theme.of(context).colorScheme.error:null)),
        if(entry.target!=null)Text(last==null?'Нет записанного действия':'Последняя запись: ${lifeDay(last.date.toLocal())}'),
        Wrap(alignment:WrapAlignment.end,spacing:4,children:[
          for(var i=0;i<entry.sources.length;i++)
            IconButton(
              tooltip:entry.sources.length==1?'Открыть план':'Открыть план ${i+1}',
              onPressed:origin==null?null:()=>_openExact(entry.sources[i].document.path,origin),
              icon:const Icon(Icons.description_outlined),
            ),
          if(entry.issue==null&&entry.target!=null)...[
            IconButton(tooltip:'Изменить план',icon:const Icon(Icons.event_repeat),
              onPressed:origin==null?null:()=>_editPlan(entry,origin)),
            IconButton(tooltip:'Записать уход',icon:const Icon(Icons.add_task),
              onPressed:origin==null?null:()=>_record(entry,origin)),
          ],
        ]),
      ],
    )));
  }

  @override Widget build(BuildContext context){
    final vault=ref.watch(vaultControllerProvider);
    final origin=vault.ready?vault.store:null;
    if(!identical(origin,_store)){
      _store=origin;_filter='due';_section='all';_history.clear();
    }
    final index=vault.index;
    final entries=careSchedule(notes:index.notes,events:_history.read(index,const []),now:DateTime.now());
    final scoped=entries.where((e)=>_section=='all'||e.plan?.section==_section).toList(growable:false);
    final shown=scoped.where(_matches).toList(growable:false);
    final dueCount=scoped.where((e)=>e.needsCheck).length;
    final issueCount=scoped.where((e)=>e.issue!=null).length;
    final options=[('due','К проверке: $dueCount'),('all','Все планы'),('upcoming','Предстоящие'),
      ('paused','На паузе'),('issues','Требуют проверки: $issueCount')];
    return Scaffold(appBar:AppBar(title:const Text('График ухода')),body:SafeArea(child:Column(children:[
      Padding(padding:const EdgeInsets.fromLTRB(12,6,12,6),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        const Text('Только ваши планы проверок и факты журнала. Интервалы не назначаются автоматически.'),
        const SizedBox(height:8),
        DropdownButtonFormField<String>(
          key:ValueKey((_store,_section)),initialValue:_section,isExpanded:true,
          decoration:const InputDecoration(labelText:'Раздел'),
          items:const [
            DropdownMenuItem(value:'all',child:Text('Все разделы')),
            DropdownMenuItem(value:'arachnids',child:Text('Паукообразные')),
            DropdownMenuItem(value:'plants',child:Text('Растения')),
          ],onChanged:(value)=>setState(()=>_section=value??'all'),
        ),
        const SizedBox(height:6),
        SingleChildScrollView(scrollDirection:Axis.horizontal,child:Row(children:[
          for(final option in options)Padding(padding:const EdgeInsets.only(right:6),
            child:ChoiceChip(label:Text(option.$2),selected:_filter==option.$1,onSelected:(_)=>setState(()=>_filter=option.$1))),
        ])),
        Text('${shown.length} из ${scoped.length} планов',style:Theme.of(context).textTheme.labelMedium),
      ])),
      Expanded(child:shown.isEmpty
        ? Center(child:Padding(padding:const EdgeInsets.all(20),child:Text(
          entries.isEmpty?'Настройте планы в разделе «Контроль ухода»':'Нет планов по выбранному фильтру',textAlign:TextAlign.center)))
        : ListView.builder(padding:const EdgeInsets.fromLTRB(10,0,10,16),
          itemCount:shown.length,itemBuilder:(_,i)=>_card(shown[i],origin))),
    ])));
  }
}
