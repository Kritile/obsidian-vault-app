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
import 'music_status_dialog.dart';

class MusicLibraryScreen extends ConsumerStatefulWidget {
  const MusicLibraryScreen({super.key});
  @override
  ConsumerState<MusicLibraryScreen> createState() => _MusicLibraryState();
}

class _MusicLibraryState extends ConsumerState<MusicLibraryScreen> {
  String query = '', status = '', mode = 'Треки', artist = '', album = '';
  bool saving = false;
  @override
  Widget build(BuildContext context) {
    final vault = ref.watch(vaultControllerProvider);
    final store = vault.ready ? vault.store : null;
    final idx = vault.index;
    final tracks = loadMusicLibrary(idx.documents, idx.notes);
    final filtered = tracks
        .where(
          (t) =>
              (status.isEmpty || t.downloaded == (status == 'yes')) &&
              (artist.isEmpty || t.artist == artist) &&
              (album.isEmpty ||
                  '${t.albumArtist.isEmpty ? t.artist : t.albumArtist}\u001f${t.album}' ==
                      album) &&
              [
                t.title,
                t.artist,
                t.album,
                t.genre,
              ].join(' ').toLowerCase().contains(query.toLowerCase().trim()),
        )
        .toList();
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
                                'Загружено: ${tracks.where((x) => x.downloaded).length} · К загрузке: ${tracks.where((x) => !x.downloaded).length}',
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  SearchBar(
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
                  if (artist.isNotEmpty || album.isNotEmpty)
                    InputChip(
                      label: Text(
                        artist.isNotEmpty ? artist : album.split('\u001f').last,
                      ),
                      onDeleted: () => setState(() => artist = album = ''),
                    ),
                ],
              ),
            ),
            Expanded(
              child: filtered.isEmpty
                  ? const Center(child: Text('Нет треков по фильтру'))
                  : mode == 'Треки'
                  ? ListView.builder(
                      itemCount: filtered.length,
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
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
                            onTap: () => showDialog<void>(
                              context: context,
                              builder: (c) => AlertDialog(
                                title: Text(t.title),
                                content: Text(
                                  '${t.artist}\n${t.album}\n${t.genre}\n${t.downloaded ? 'Загружено' : 'К загрузке'}',
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () => Navigator.pop(c),
                                    child: const Text('Закрыть'),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    )
                  : GridView.builder(
                      padding: const EdgeInsets.all(12),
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
                    ),
            ),
          ],
        ),
      ),
    );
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
  final saved=await showDialog<String>(
    context:context,barrierDismissible:false,
    builder:(_)=>_MusicAddDialog(save:(title,artist,album,genre)async{
      if(!current())throw StateError('Хранилище было переключено. Откройте форму заново.');
      final now=DateTime.now(),baseId=lifeNewId(now,prefix:'manual-');
      for(var index=1;index<=1000;index++){
        if(!current())throw StateError('Хранилище было переключено');
        final id=index==1?baseId:'$baseId-$index';
        final path='$musicFolder/Треки/$id.md';
        if(await vault.read(path)!=null)continue;
        if(!current())throw StateError('Хранилище было переключено');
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
  const _MusicAddDialog({required this.save});
  final Future<String> Function(String title,String artist,String album,String genre) save;
  @override
  State<_MusicAddDialog> createState()=>_MusicAddDialogState();
}
class _MusicAddDialogState extends State<_MusicAddDialog>{
  final title=TextEditingController(),artist=TextEditingController(),album=TextEditingController(),genre=TextEditingController();
  final form=GlobalKey<FormState>();
  bool saving=false;
  String? error;
  @override
  void dispose(){
    title.dispose();artist.dispose();album.dispose();genre.dispose();super.dispose();
  }
  Future<void> submit()async{
    if(saving||!form.currentState!.validate())return;
    setState((){saving=true;error=null;});
    try{
      final path=await widget.save(title.text,artist.text,album.text,genre.text);
      if(mounted){setState(()=>saving=false);Navigator.pop(context,path);}
    }catch(e){if(mounted)setState((){saving=false;error=e.toString();});}
  }
  @override
  Widget build(BuildContext context)=>PopScope(canPop:!saving,child:AlertDialog(
    title:const Text('Новый трек · К загрузке'),
    content:SizedBox(width:420,child:SingleChildScrollView(child:Form(key:form,child:Column(mainAxisSize:MainAxisSize.min,children:[
      TextFormField(controller:title,enabled:!saving,decoration:const InputDecoration(labelText:'Название'),
        validator:(value)=>value==null||value.trim().isEmpty?'Введите название':null),
      TextFormField(controller:artist,enabled:!saving,decoration:const InputDecoration(labelText:'Исполнитель'),
        validator:(value)=>value==null||value.trim().isEmpty?'Введите исполнителя':null),
      TextField(controller:album,enabled:!saving,decoration:const InputDecoration(labelText:'Альбом')),
      TextField(controller:genre,enabled:!saving,decoration:const InputDecoration(labelText:'Жанр')),
      if(error!=null)Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
    ])))),
    actions:[
      TextButton(onPressed:saving?null:()=>Navigator.pop(context),child:const Text('Отмена')),
      FilledButton(onPressed:saving?null:submit,child:Text(saving?'Сохранение…':'Добавить')),
    ],
  ));
}
