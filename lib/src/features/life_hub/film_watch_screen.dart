import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/crypto/encrypted_object_store.dart';
import '../../core/vault/film_watch.dart';
import '../../core/vault/life_history_cache.dart';
import '../../core/vault/life_hub.dart';
import '../vault/note_screen.dart';
import 'collections_hub_screen.dart';

class FilmWatchScreen extends ConsumerStatefulWidget{
  const FilmWatchScreen({super.key});
  @override
  ConsumerState<FilmWatchScreen> createState()=>_FilmWatchScreenState();
}
class _FilmWatchScreenState extends ConsumerState<FilmWatchScreen>{
  final history=LifeHistoryCache();
  final search=TextEditingController();
  late final EncryptedObjectStore? store;
  late final String? profile;
  String filter='planned';

  @override
  void initState(){
    super.initState();
    final vault=ref.read(vaultControllerProvider);
    store=vault.ready?vault.store:null;
    profile=ref.read(sessionControllerProvider).activeProfileId;
  }
  @override
  void dispose(){search.dispose();history.clear();super.dispose();}
  bool _current(){
    final vault=ref.read(vaultControllerProvider),session=ref.read(sessionControllerProvider);
    return mounted&&store!=null&&vault.ready&&identical(vault.store,store)&&
        !session.locked&&!session.busy&&session.activeProfileId==profile;
  }
  void _open(String path){
    if(!_current())return;
    final note=ref.read(vaultControllerProvider).index.byPath(path);
    if(note!=null){Navigator.of(context).push(MaterialPageRoute(builder:(_)=>NoteScreen(note:note)));}
    else {ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Исходная запись недоступна офлайн.')));}
  }
  Future<void> _record(FilmWatchFact fact,String action)async{
    if(!_current())return;
    final note=ref.read(vaultControllerProvider).index.byPath(fact.note.document.path);
    final section=lifeSections.firstWhere((s)=>s.key=='films');
    if(note==null||!section.includes(note)||note.document.remoteOnly||note.document.metadataOnly)return;
    await showCollectionAction(context,ref,section,note,initialAction:action);
  }
  String _status(FilmWatchState value)=>switch(value){
    FilmWatchState.planned=>'К просмотру',FilmWatchState.watched=>'Просмотрено',
    FilmWatchState.unknown=>'Статус не указан',FilmWatchState.ambiguous=>'Неоднозначный статус',
  };

  @override
  Widget build(BuildContext context){
    final vault=ref.watch(vaultControllerProvider);
    ref.watch(sessionControllerProvider);
    if(!_current()){
      history.clear();
      return Scaffold(appBar:AppBar(title:const Text('Просмотры')),body:const Center(child:Text('Хранилище закрыто или переключено.')));
    }
    final facts=filmWatchFacts(vault.index.notes,history.read(vault.index,const []),DateTime.now());
    final planned=facts.where((item)=>item.state==FilmWatchState.planned).length;
    final shown=filterFilmWatchFacts(facts,filter:filter,query:search.text);
    final narrow=MediaQuery.sizeOf(context).width<380;
    return Scaffold(appBar:AppBar(title:const Text('Просмотры')),body:CustomScrollView(slivers:[
      SliverToBoxAdapter(child:Padding(padding:EdgeInsets.all(narrow?10:16),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Text('Кинотека',style:Theme.of(context).textTheme.headlineSmall),
        const Text('Очередь основана только на явном статусе или событии.'),
        const SizedBox(height:8),
        TextField(controller:search,onChanged:(_)=>setState((){}),
          decoration:InputDecoration(labelText:'Поиск фильма',prefixIcon:const Icon(Icons.search),
            suffixIcon:search.text.isEmpty?null:IconButton(tooltip:'Очистить поиск',onPressed:()=>setState(search.clear),icon:const Icon(Icons.close)))),
        const SizedBox(height:6),
        Wrap(spacing:6,runSpacing:4,children:[
          for(final item in [('planned','К просмотру: $planned'),('history','История'),('unknown','Без статуса'),('all','Все')])
            ChoiceChip(label:Text(item.$2),selected:filter==item.$1,onSelected:(_)=>setState(()=>filter=item.$1)),
        ]),
        Text('Фильмов: ${shown.length}',style:Theme.of(context).textTheme.labelLarge),
      ]))),
      if(shown.isEmpty)const SliverFillRemaining(hasScrollBody:false,child:Center(child:Text('Нет фильмов по выбранным условиям')))
      else SliverPadding(padding:EdgeInsets.fromLTRB(narrow?8:16,0,narrow?8:16,20),sliver:SliverList.builder(
        itemCount:shown.length,itemBuilder:(context,index){
          final fact=shown[index],note=fact.note,watch=fact.lastWatched;
          return Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            InkWell(onTap:()=>_open(note.document.path),child:Row(children:[
              Expanded(child:Text(lifeTitle(note),style:Theme.of(context).textTheme.titleMedium)),
              const Icon(Icons.chevron_right),
            ])),
            const SizedBox(height:4),
            Text(_status(fact.state),style:Theme.of(context).textTheme.labelLarge),
            if(watch!=null)...[
              Text('Последний просмотр: ${watch.hasTime?lifeLocalTime(watch.date).replaceFirst('T',' '):lifeDay(watch.date)}'),
              if(fact.watchRecords.length>1)Text('Записей о просмотрах: ${fact.watchRecords.length}'),
            ]else if(fact.state==FilmWatchState.watched)
              const Text('Дата просмотра не записана.'),
            if(fact.state==FilmWatchState.ambiguous)const Text('Есть противоречивые события в один день.'),
            Wrap(spacing:4,children:[
              Tooltip(message:'Записать просмотр',child:TextButton.icon(
                onPressed:note.document.remoteOnly||note.document.metadataOnly?null:()=>_record(fact,'Посмотрел'),
                icon:const Icon(Icons.check_circle_outline),label:const Text('Посмотрел'))),
              if(fact.state!=FilmWatchState.planned)
                Tooltip(message:'Запланировать просмотр',child:TextButton.icon(
                  onPressed:note.document.remoteOnly||note.document.metadataOnly?null:()=>_record(fact,'В планах'),
                  icon:const Icon(Icons.add_task),label:const Text('В планах'))),
              if(watch!=null&&watch.sourcePath!=note.document.path)
                IconButton(tooltip:'Открыть запись просмотра',onPressed:()=>_open(watch.sourcePath),icon:const Icon(Icons.description_outlined)),
            ]),
          ])));
        },
      )),
    ]));
  }
}
