import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../app/providers.dart';
import '../../core/vault/life_hub.dart';
import '../../core/vault/vault_models.dart';
import '../../core/vault/music_download_queue.dart';
import '../../core/vault/music_status_service.dart';
import '../../core/vault/music_duplicates.dart';
import '../../core/vault/music_metadata_service.dart';
import 'music_status_dialog.dart';
import 'music_library_filters.dart';
import '../../shared/app_motion.dart';

class MusicLibraryScreen extends ConsumerStatefulWidget {
  const MusicLibraryScreen({super.key});
  @override
  ConsumerState<MusicLibraryScreen> createState() => _MusicLibraryState();
}

class _MusicLibraryState extends ConsumerState<MusicLibraryScreen> {
  String query = '', status = '', mode = 'Треки', artist = '', album = '';
  bool saving = false;
  MusicSort sort = MusicSort.artist;
  String format = '';
  Object? _profileStore;
  @override
  Widget build(BuildContext context) {
    final vault = ref.watch(vaultControllerProvider);
    final session=ref.watch(sessionControllerProvider);
    if(session.locked)return const SizedBox.shrink();
    final store = vault.ready ? vault.store : null;
    if(!identical(store,_profileStore)){
      _profileStore=store;
      query=status=artist=album=format='';
      mode='Треки';
      sort=MusicSort.artist;
    }
    final idx = vault.index;
    final tracks = loadMusicLibrary(idx.documents, idx.notes);
    final formats = tracks.map((track)=>track.format.trim().toUpperCase())
        .where((value)=>value.isNotEmpty).toSet().toList()..sort();
    if(format.isNotEmpty&&!formats.contains(format))format='';
    final filtered = filterMusicTracks(tracks,query:query,status:status,
      artist:artist,album:album,format:format,sort:sort);
    final available=tracks.where((track)=>track.downloaded).length;
    final knownDuration=tracks.where((track)=>track.duration>0).fold<int>(0,(sum,track)=>sum+track.duration);
    final unknownDuration=tracks.where((track)=>track.duration<=0).length;
    final motion=ref.watch(settingsControllerProvider).motionPreference;
    final groups = <String, List<MusicTrack>>{};
    if (mode != 'Треки') {
      for (final t in filtered) {
        final key = mode == 'Исполнители'
            ? t.artist
            : '${t.albumArtist.isEmpty ? t.artist : t.albumArtist}\u001f${t.album}';
        groups.putIfAbsent(key, () => []).add(t);
      }
    }
    final keys = groups.keys.toList()..sort();
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Музыкальная библиотека'),
        actions: [
          IconButton(
            tooltip: 'Список к загрузке',
            icon: const Icon(Icons.playlist_add_check),
            onPressed: tracks.any((track) => !track.downloaded)
                ? () => showMusicDownloadQueue(context, tracks)
                : null,
          ),
          IconButton(
            tooltip: 'Отметить загруженные',
            icon: const Icon(Icons.checklist),
            onPressed: tracks.any((track)=>!track.downloaded)
              ? ()=>showMusicBatchStatus(context,ref,tracks.where((track)=>!track.downloaded).toList()) : null,
          ),
          IconButton(
            tooltip: 'Добавить трек',
            icon: const Icon(Icons.add),
            onPressed: () => showAddMusic(context, ref),
          ),
        ],
      ),
      body: SafeArea(
        child: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
              child: Column(
                children: [
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          colors.primaryContainer,
                          colors.secondaryContainer,
                        ],
                      ),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.library_music, size: 36),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${tracks.length} треков',
                                style: Theme.of(context).textTheme.titleLarge,
                              ),
                              Text(
                                'Загружено: $available · К загрузке: ${tracks.length-available}',
                              ),
                              const SizedBox(height:8),
                              if(knownDuration>0)
                                Text('${formatMusicDuration(knownDuration)} · ${unknownDuration==0?'известна вся длительность':'без длительности: $unknownDuration'}',
                                  style:Theme.of(context).textTheme.labelSmall),
                              const SizedBox(height:4),
                              TweenAnimationBuilder<double>(
                                tween:Tween(begin:0,end:tracks.isEmpty?0.0:available/tracks.length),
                                duration:motionDuration(context,motion),
                                curve:Curves.easeOutCubic,
                                builder:(context,value,_)=>LinearProgressIndicator(value:value.clamp(0,1).toDouble()),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  SearchBar(
                    key:ValueKey(_profileStore),
                    leading: const Icon(Icons.search),
                    hintText: 'Трек, исполнитель, альбом',
                    onChanged: (v) => setState(() => query = v),
                  ),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      for (final v in ['Треки', 'Исполнители', 'Альбомы'])
                        ChoiceChip(
                          label: Text(v),
                          selected: mode == v,
                          onSelected: (_) => setState(() {
                            mode = v;
                            artist = album = '';
                          }),
                        ),
                      DropdownButton<String>(
                        value: status,
                        items: const [
                          DropdownMenuItem(
                            value: '',
                            child: Text('Все статусы'),
                          ),
                          DropdownMenuItem(
                            value: 'yes',
                            child: Text('Загружено'),
                          ),
                          DropdownMenuItem(
                            value: 'no',
                            child: Text('К загрузке'),
                          ),
                        ],
                        onChanged: (v) => setState(() => status = v ?? ''),
                      ),
                    ],
                  ),
                  Wrap(spacing:8,runSpacing:4,crossAxisAlignment:WrapCrossAlignment.center,children:[
                    DropdownButton<String>(value:format,items:[
                      const DropdownMenuItem(value:'',child:Text('Все форматы')),
                      ...formats.map((value)=>DropdownMenuItem(value:value,child:Text(value))),
                    ],onChanged:(value)=>setState(()=>format=value??'')),
                    PopupMenuButton<MusicSort>(tooltip:'Сортировать музыку',initialValue:sort,
                      onSelected:(value)=>setState(()=>sort=value),
                      itemBuilder:(_)=>MusicSort.values.map((value)=>PopupMenuItem(value:value,child:Text(value.label))).toList(),
                      child:Padding(padding:const EdgeInsets.all(8),child:Row(mainAxisSize:MainAxisSize.min,children:[
                        const Icon(Icons.sort,size:18),const SizedBox(width:5),Text(sort.label),
                      ]))),
                    if(filtered.any((track)=>!track.downloaded)&&filtered.length!=tracks.length)
                      TextButton.icon(icon:const Icon(Icons.playlist_add_check),label:const Text('Подборка к загрузке'),
                        onPressed:()=>showMusicDownloadQueue(context,filtered)),
                  ]),
                  if (artist.isNotEmpty || album.isNotEmpty)
                    InputChip(
                      label: Text(
                        artist.isNotEmpty ? artist : album.split('\u001f').last,
                      ),
                      onDeleted: () => setState(() => artist = album = ''),
                    ),
                  Align(alignment:Alignment.centerLeft,child:Text('Найдено: ${filtered.length} из ${tracks.length}')),
                ],
              ),
            )),
            if(filtered.isEmpty)
              const SliverFillRemaining(hasScrollBody:false,child:Center(child:Text('Нет треков по фильтру')))
            else if(mode=='Треки')
                  SliverPadding(padding:const EdgeInsets.fromLTRB(12,0,12,16),sliver:SliverList.builder(
                      itemCount: filtered.length,
                      itemBuilder: (c, i) {
                        final t = filtered[i];
                        return Card(
                          child: ListTile(
                            leading: CircleAvatar(
                              backgroundColor: colors.tertiaryContainer,
                              child: const Icon(Icons.music_note),
                            ),
                            title: Text(
                              t.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              [
                                t.artist,
                                t.album,
                                t.format.toUpperCase(),
                                if(t.duration>0)formatMusicDuration(t.duration),
                              ].where((x) => x.isNotEmpty).join(' · '),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            trailing: IconButton.filledTonal(
                              tooltip: t.downloaded
                                  ? 'Вернуть к загрузке'
                                  : 'Отметить загруженным',
                              onPressed: saving
                                  ? null
                                  : () async {
                                      setState(() => saving = true);
                                      try {
                                        final session=ref.read(sessionControllerProvider);
                                        if(store==null||!vault.ready||!identical(vault.store,store)||session.locked||session.busy){
                                          throw StateError('Хранилище было переключено');
                                        }
                                        final result=await MusicStatusService(vault,ref.read(syncControllerProvider)).record(
                                          selected:[t],downloaded:!t.downloaded,expectedStore:store);
                                        if(result.error!=null)throw StateError(result.error!);
                                      } catch(error) {
                                        if(context.mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Не удалось изменить статус: $error')));
                                      } finally {
                                        if (mounted) {
                                          setState(() => saving = false);
                                        }
                                      }
                                    },
                              icon: Icon(
                                t.downloaded
                                    ? Icons.check_circle
                                    : Icons.download_outlined,
                              ),
                            ),
                            onTap: () => showMusicTrackDetails(context,ref,t),
                          ),
                        );
                      },
                    ))
                  else SliverPadding(padding:const EdgeInsets.all(12),sliver:SliverGrid.builder(
                      gridDelegate:
                          const SliverGridDelegateWithMaxCrossAxisExtent(
                            maxCrossAxisExtent: 290,
                            mainAxisExtent: 115,
                            crossAxisSpacing: 8,
                            mainAxisSpacing: 8,
                          ),
                      itemCount: keys.length,
                      itemBuilder: (c, i) {
                        final key = keys[i],
                            list = groups[key]!,
                            name = mode == 'Исполнители'
                                ? key
                                : key.split('\u001f').last;
                        return Card(
                          child: InkWell(
                            borderRadius: BorderRadius.circular(20),
                            onTap: () => setState(() {
                              if (mode == 'Исполнители') {
                                artist = key;
                              } else {
                                album = key;
                              }
                              mode = 'Треки';
                            }),
                            child: Padding(
                              padding: const EdgeInsets.all(12),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    name.isEmpty ? 'Без названия' : name,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(c).textTheme.titleMedium,
                                  ),
                                  const Spacer(),
                                  Text('${list.length} треков'),
                                  LinearProgressIndicator(
                                    value:
                                        list.where((x) => x.downloaded).length /
                                        list.length,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    )),
          ],
        ),
      ),
    );
  }
}


/// Track details, including the native edit action for manual notes only.
Future<void> showMusicTrackDetails(BuildContext context,WidgetRef ref,MusicTrack track)async{
  final vault=ref.read(vaultControllerProvider),session=ref.read(sessionControllerProvider);
  final sync=ref.read(syncControllerProvider);
  final store=vault.ready?vault.store:null,profile=session.activeProfileId;
  bool current()=>context.mounted&&!session.locked&&!session.busy&&
    identical(vault.ready?vault.store:null,store)&&session.activeProfileId==profile;
  if(!current())return;
  final service=MusicMetadataService(vault,sync);
  final edit=await showDialog<bool>(context:context,builder:(dialogContext)=>_MusicProfileGuard(
    store:store,profile:profile,child:AlertDialog(
      title:Text(track.title),
      content:SingleChildScrollView(child:Text(
        '${track.artist}\n${track.album}\n${track.genre}\n${track.downloaded?'Загружено':'К загрузке'}')),
      actions:[
        TextButton(onPressed:()=>Navigator.of(dialogContext).pop(false),child:const Text('Закрыть')),
        if(store!=null&&service.canEdit(track))
          FilledButton(onPressed:()=>Navigator.of(dialogContext).pop(true),child:const Text('Изменить метаданные')),
      ],
    )));
  if(!context.mounted||edit!=true||!current()||store==null)return;
  final updated=await showDialog<String>(context:context,barrierDismissible:false,
    builder:(_)=>_MusicProfileGuard(store:store,profile:profile,child:_MusicAddDialog(
      initial:musicMetadata(track),changes:vault,
      matches:(title,artist,album)=>current()?service.matches(track,
        (title:title,artist:artist,album:album,genre:track.genre)):const [],
      save:(title,artist,album,genre,confirmed)async{
        await service.save(track,(title:title,artist:artist,album:album,genre:genre),
          expectedStore:store,sessionCurrent:current,confirmed:confirmed);
        return track.path!;
      },
    )));
  if(context.mounted&&updated!=null&&current()){
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content:Text('Метаданные сохранены')));
  }
}

class _MusicProfileGuard extends ConsumerWidget{
  const _MusicProfileGuard({required this.store,required this.profile,required this.child});
  final Object? store;
  final String? profile;
  final Widget child;
  @override
  Widget build(BuildContext context,WidgetRef ref){
    final vault=ref.watch(vaultControllerProvider),session=ref.watch(sessionControllerProvider);
    if(session.locked||!identical(vault.ready?vault.store:null,store)||session.activeProfileId!=profile){
      WidgetsBinding.instance.addPostFrameCallback((_){
        if(context.mounted&&ModalRoute.of(context)?.isCurrent==true)Navigator.of(context).pop();
      });
      return const SizedBox.shrink();
    }
    return child;
  }
}

enum _QueueExport { copy, csv }

/// Export only a list of track metadata. This never downloads media or
/// changes the library's synchronization status.
Future<void> showMusicDownloadQueue(
  BuildContext context,
  Iterable<MusicTrack> tracks,
) async {
  final pending = tracks.where((track) => !track.downloaded).toList();
  if (pending.isEmpty) return;
  final text = musicDownloadQueueText(pending);
  final action = await showDialog<_QueueExport>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text('К загрузке · ${pending.length}'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Только метаданные треков, без аудиофайлов.'),
              const SizedBox(height: 12),
              SelectableText(text),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Закрыть'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, _QueueExport.csv),
          child: const Text('CSV'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _QueueExport.copy),
          child: const Text('Скопировать список'),
        ),
      ],
    ),
  );
  if (action == null || !context.mounted) return;
  try {
    if (action == _QueueExport.copy) {
      await Clipboard.setData(ClipboardData(text: text));
      if (context.mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          const SnackBar(content: Text('Список скопирован')),
        );
      }
    } else {
      final destination = await FilePicker.platform.saveFile(
        dialogTitle: 'Сохранить список музыки к загрузке',
        fileName: 'vellum-music-queue.csv',
        type: FileType.custom,
        allowedExtensions: const ['csv'],
        bytes: Uint8List.fromList(utf8.encode('\uFEFF${musicDownloadQueueCsv(pending)}')),
      );
      if (destination != null && context.mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          const SnackBar(content: Text('CSV сохранён')),
        );
      }
    }
  } catch (error) {
    if (context.mounted) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text('Не удалось экспортировать список: $error')),
      );
    }
  }
}

Future<void> showAddMusic(BuildContext context, WidgetRef ref) async {
  final vault=ref.read(vaultControllerProvider),session=ref.read(sessionControllerProvider);
  final sync=ref.read(syncControllerProvider);
  if(!vault.ready||session.locked||session.busy)return;
  final store=vault.store,profile=session.activeProfileId;
  bool current()=>context.mounted&&vault.ready&&identical(vault.store,store)&&
      !session.locked&&!session.busy&&session.activeProfileId==profile;
  var cachedRevision=-1;
  List<MusicTrack> cachedTracks=const [];
  List<MusicMatch> matches(String title,String artist,String album){
    if(!current())return const [];
    final index=vault.index;
    if(index.revision!=cachedRevision){
      cachedTracks=loadMusicLibrary(index.documents,index.notes);
      cachedRevision=index.revision;
    }
    return musicMatches(cachedTracks,title:title,artist:artist,album:album);
  }
  void verify(String title,String artist,String album,String confirmed){
    if(!current())throw StateError('Хранилище было переключено. Откройте форму заново.');
    final token=musicMatchConfirmation(matches(title,artist,album),title:title,artist:artist,album:album);
    if(token.isNotEmpty && token!=confirmed){
      throw StateError('Список возможных совпадений изменился. Подтвердите отдельную версию.');
    }
  }
  final saved=await showDialog<String>(
    context:context,barrierDismissible:false,
    builder:(_)=>_MusicAddDialog(changes:vault,matches:matches,save:(title,artist,album,genre,confirmed)async{
      verify(title,artist,album,confirmed);
      final now=DateTime.now(),baseId=lifeNewId(now,prefix:'manual-');
      for(var index=1;index<=1000;index++){
        if(!current())throw StateError('Хранилище было переключено');
        final id=index==1?baseId:'$baseId-$index';
        final path='$musicFolder/Треки/$id.md';
        if(await vault.read(path)!=null)continue;
        verify(title,artist,album,confirmed);
        try{
          await sync.saveNewNoteQueued(path,lifeMarkdown({
            'type':'music-track','track_id':id,'title':title.trim(),
            'artist':artist.trim(),'album':album.trim(),'genre':genre.trim(),
            'downloaded':false,'created':now.toUtc().toIso8601String(),
          },title.trim()),expectedStore:store);
          return path;
        }on NoteRevisionChanged{
          // Preserve another metadata record with the same generated name.
        }
      }
      throw StateError('Не удалось подобрать свободный ID трека');
    }),
  );
  if(saved!=null&&context.mounted&&current()){
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Трек добавлен в список к загрузке')));
  }
}

class _MusicAddDialog extends StatefulWidget {
  const _MusicAddDialog({required this.save,required this.matches,required this.changes,this.initial});
  final MusicMetadata? initial;
  final Future<String> Function(String title,String artist,String album,String genre,String confirmed) save;
  final List<MusicMatch> Function(String title,String artist,String album) matches;
  final Listenable changes;
  @override
  State<_MusicAddDialog> createState()=>_MusicAddDialogState();
}
class _MusicAddDialogState extends State<_MusicAddDialog>{
  final title=TextEditingController(),artist=TextEditingController(),album=TextEditingController(),genre=TextEditingController();
  final form=GlobalKey<FormState>();
  bool saving=false;
  String? error;
  String confirmed='';
  bool get editing=>widget.initial!=null;
  @override
  void initState(){
    super.initState();
    final initial=widget.initial;
    if(initial!=null){
      title.text=initial.title;artist.text=initial.artist;album.text=initial.album;genre.text=initial.genre;
    }
  }
  @override
  void dispose(){
    title.dispose();artist.dispose();album.dispose();genre.dispose();super.dispose();
  }
  void changed(String _)=>setState((){confirmed='';error=null;});
  String tokenFor(List<MusicMatch> matches)=>musicMatchConfirmation(matches,
    title:title.text,artist:artist.text,album:album.text);
  Future<void> submit()async{
    if(saving||!form.currentState!.validate())return;
    final token=tokenFor(widget.matches(title.text,artist.text,album.text));
    if(token.isNotEmpty&&token!=confirmed){
      setState(()=>error=editing?'Подтвердите сохранение отдельной версии.':'Подтвердите добавление отдельной версии.');
      return;
    }
    setState((){saving=true;error=null;});
    try{
      final path=await widget.save(title.text,artist.text,album.text,genre.text,confirmed);
      if(mounted){setState(()=>saving=false);Navigator.pop(context,path);}
    }catch(e){if(mounted)setState((){saving=false;error=e.toString();});}
  }
  @override
  Widget build(BuildContext context)=>AnimatedBuilder(animation:widget.changes,builder:(context,_){
    final matches=widget.matches(title.text,artist.text,album.text);
    final token=tokenFor(matches);
    final allowed=token.isEmpty||token==confirmed;
    return PopScope(canPop:!saving,child:AlertDialog(
      title:Text(editing?'Изменить метаданные':'Новый трек · К загрузке'),
      content:SizedBox(width:420,child:SingleChildScrollView(child:Form(key:form,child:Column(mainAxisSize:MainAxisSize.min,children:[
        TextFormField(controller:title,enabled:!saving,onChanged:changed,decoration:const InputDecoration(labelText:'Название'),
          validator:(value)=>value==null||value.trim().isEmpty?'Введите название':null),
        TextFormField(controller:artist,enabled:!saving,onChanged:changed,decoration:const InputDecoration(labelText:'Исполнитель'),
          validator:(value)=>value==null||value.trim().isEmpty?'Введите исполнителя':null),
        TextField(controller:album,enabled:!saving,onChanged:changed,decoration:const InputDecoration(labelText:'Альбом')),
        TextField(controller:genre,enabled:!saving,onChanged:changed,decoration:const InputDecoration(labelText:'Жанр')),
        if(matches.isNotEmpty)...[
          const SizedBox(height:12),
          Align(alignment:Alignment.centerLeft,child:Text('Возможное совпадение · ${matches.length}',
            style:Theme.of(context).textTheme.titleSmall)),
          const SizedBox(height:4),
          for(final match in matches.take(5))
            Padding(padding:const EdgeInsets.only(bottom:6),child:Align(alignment:Alignment.centerLeft,
              child:Text('${match.track.album.trim().isEmpty?'Альбом не указан':match.track.album} · ${match.track.downloaded?'Загружено':'К загрузке'}',
                style:Theme.of(context).textTheme.bodySmall))),
          if(matches.length>5)Text('Ещё ${matches.length-5} совпадений'),
          if(token.isNotEmpty)...[
            const Text('Совпадают название и исполнитель, альбом совпадает или не указан. Существующие записи останутся без изменений.'),
            CheckboxListTile(
              value:allowed,contentPadding:EdgeInsets.zero,dense:true,
              controlAffinity:ListTileControlAffinity.leading,
              title:Text(editing?'Сохранить как отдельную версию':'Добавить отдельную версию'),
              onChanged:saving?null:(value)=>setState(()=>confirmed=value==true?token:''),
            ),
          ]else const Text('Указан другой альбом — это может быть отдельное издание.'),
        ],
        if(error!=null)Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
      ])))),
      actions:[
        TextButton(onPressed:saving?null:()=>Navigator.pop(context),child:const Text('Отмена')),
        FilledButton(onPressed:saving||!allowed?null:submit,child:Text(saving?'Сохранение…':editing?'Сохранить':'Добавить')),
      ],
    ));
  });
}
