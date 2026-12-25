import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/crypto/encrypted_object_store.dart';
import '../../core/vault/project_workspace.dart';
import '../../core/vault/project_note_definition.dart';
import '../../core/vault/vault_models.dart';
import '../vault/note_screen.dart';
import 'project_forms.dart';

class ProjectWorkspaceScreen extends ConsumerStatefulWidget {
  const ProjectWorkspaceScreen({required this.path,super.key});
  final String path;
  @override
  ConsumerState<ProjectWorkspaceScreen> createState()=>_ProjectWorkspaceScreenState();
}

class _ProjectWorkspaceScreenState extends ConsumerState<ProjectWorkspaceScreen> {
  late final EncryptedObjectStore? store;
  final search=TextEditingController();
  String view='tasks',filter='all';

  @override
  void initState(){
    super.initState();
    final vault=ref.read(vaultControllerProvider);
    store=vault.ready?vault.store:null;
  }
  @override
  void dispose(){search.dispose();super.dispose();}

  bool _available(){
    final vault=ref.read(vaultControllerProvider);
    return store!=null&&vault.ready&&identical(vault.store,store);
  }

  void _open(ParsedNote note){
    if(!_available())return;
    final live=ref.read(vaultControllerProvider).index.byPath(note.document.path);
    if(live==null)return;
    Navigator.of(context).push(MaterialPageRoute(builder:(_)=>NoteScreen(note:live)));
  }

  void _create(bool task){
    if(!_available())return;
    final scope=ref.read(vaultControllerProvider).index.projectWorkspace(widget.path);
    if(!scope.canCreate)return;
    Navigator.of(context).push(MaterialPageRoute(builder:(_)=>task?
      CreateTaskScreen(projects:[scope.name],initialProject:scope.name,expectedProjectPath:widget.path):
      CreateProjectNoteScreen(projects:[scope.name],initialProject:scope.name,expectedProjectPath:widget.path)));
  }

  Future<void> _toggle(ParsedNote note,bool value)async{
    try{
      if(!_available())throw StateError('Хранилище было переключено');
      final scope=ref.read(vaultControllerProvider).index.projectWorkspace(widget.path);
      if(!scope.canCreate||!scope.tasks.any((item)=>item.document.path==note.document.path)){
        throw StateError('Задача больше не относится к проекту');
      }
      final controller=ref.read(taskControllerProvider);
      final matches=controller.tasks.where((item)=>item.note.document.path==note.document.path).toList();
      if(matches.length!=1)throw StateError('Задача недоступна');
      await controller.setComplete(matches.single,value);
    }catch(error){
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Не удалось изменить задачу: $error')));
    }
  }

  @override
  Widget build(BuildContext context){
    final vault=ref.watch(vaultControllerProvider);
    final scope=store!=null&&vault.ready&&identical(vault.store,store)?
        vault.index.projectWorkspace(widget.path):ProjectWorkspace(project:null,name:'');
    final project=scope.project;
    final narrow=MediaQuery.sizeOf(context).width<380;
    final items=view=='tasks'?scope.filteredTasks(search.text,filter:filter):scope.filteredMaterials(search.text);
    return Scaffold(
      appBar:AppBar(
        title:Text(project==null?'Проект':scope.name,overflow:TextOverflow.ellipsis),
        actions:[
          if(project!=null)IconButton(tooltip:'Открыть исходную заметку проекта',
            onPressed:()=>_open(project),icon:const Icon(Icons.description_outlined)),
        ],
      ),
      body:project==null?const Center(child:Text('Проект больше недоступен.')):
        CustomScrollView(slivers:[
          SliverToBoxAdapter(child:Padding(padding:EdgeInsets.fromLTRB(narrow?10:20,8,narrow?10:20,4),
            child:Text('Рабочее пространство проекта',style:Theme.of(context).textTheme.titleMedium))),
          if(scope.ambiguous)
            const SliverToBoxAdapter(child:Padding(padding:EdgeInsets.all(14),child:Text(
              'Несколько проектов с таким именем или имя отсутствует. Откройте исходную заметку: задачи и материалы не распределены автоматически.')))
          else ...[
            SliverToBoxAdapter(child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            Padding(padding:EdgeInsets.symmetric(horizontal:narrow?10:20),child:Card(
              child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                Text('${scope.completedCount} из ${scope.tasks.length} задач выполнено',style:Theme.of(context).textTheme.titleSmall),
                const SizedBox(height:6),
                LinearProgressIndicator(value:scope.tasks.isEmpty?0:scope.completedCount/scope.tasks.length),
                const SizedBox(height:8),
                Row(children:[
                  Expanded(child:Text('Материалов: ${scope.materials.length}')),
                  if(scope.archived)const Text('Архив'),
                ]),
                if(scope.canCreate)Wrap(spacing:4,children:[
                  TextButton.icon(onPressed:()=>_create(true),icon:const Icon(Icons.add_task),label:const Text('Задача')),
                  TextButton.icon(onPressed:()=>_create(false),icon:const Icon(Icons.note_add_outlined),label:const Text('Материал')),
                ]),
              ])),
            )),
            Padding(padding:EdgeInsets.fromLTRB(narrow?10:20,8,narrow?10:20,4),
              child:TextField(controller:search,onChanged:(_)=>setState((){}),
                decoration:InputDecoration(labelText:'Поиск в проекте',prefixIcon:const Icon(Icons.search),
                  suffixIcon:search.text.isEmpty?null:IconButton(tooltip:'Очистить поиск',onPressed:()=>setState(search.clear),icon:const Icon(Icons.close))))),
            Padding(padding:EdgeInsets.symmetric(horizontal:narrow?10:20),child:Row(children:[
              Expanded(child:ChoiceChip(label:const Text('Задачи'),selected:view=='tasks',onSelected:(_)=>setState(()=>view='tasks'))),
              const SizedBox(width:5),
              Expanded(child:ChoiceChip(label:const Text('Материалы'),selected:view=='materials',onSelected:(_)=>setState(()=>view='materials'))),
            ])),
            if(view=='tasks')SingleChildScrollView(scrollDirection:Axis.horizontal,padding:EdgeInsets.symmetric(horizontal:narrow?10:20),
              child:Row(children:[
                for(final item in const [('all','Все'),('open','Открытые'),('done','Выполненные')])
                  Padding(padding:const EdgeInsets.only(right:5),child:ChoiceChip(label:Text(item.$2),selected:filter==item.$1,
                    onSelected:(_)=>setState(()=>filter=item.$1))),
              ])),
            ])),
            if(items.isEmpty)const SliverFillRemaining(hasScrollBody:false,child:Center(child:Text('Нет записей по выбранным условиям')))
            else SliverPadding(padding:EdgeInsets.fromLTRB(narrow?8:16,6,narrow?8:16,18),
              sliver:SliverList.builder(
                itemCount:items.length,itemBuilder:(context,index){
                  final note=items[index];
                  final task=view=='tasks';
                  final done=ProjectWorkspace.complete(note);
                  final definition=projectNoteDefinition(note.frontmatter['note_type']?.toString()??'general');
                  return Card(child:ListTile(
                    dense:narrow,contentPadding:EdgeInsets.symmetric(horizontal:narrow?4:12,vertical:2),
                    leading:task?Checkbox(value:done,
                      onChanged:!scope.canCreate||note.document.metadataOnly||note.document.remoteOnly?null:(value)=>_toggle(note,value??false)):
                      Icon(definition.icon,color:definition.color),
                    title:Text(note.title,style:done&&task?const TextStyle(decoration:TextDecoration.lineThrough):null),
                    subtitle:Text(task?[
                      if(note.frontmatter['status']!=null)note.frontmatter['status'].toString(),
                      if(note.frontmatter['due']!=null)'до ${note.frontmatter['due']}',
                    ].join(' · '):definition.label),
                    trailing:const Icon(Icons.chevron_right,size:18),
                    onTap:()=>_open(note),
                  ));
                })),
          ],
        ]),
    );
  }
}
