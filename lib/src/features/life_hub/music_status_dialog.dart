import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/vault/life_hub.dart';
import '../../core/vault/music_status_service.dart';

Future<void> showMusicBatchStatus(BuildContext context,WidgetRef ref,List<MusicTrack> pending)async{
  final vault=ref.read(vaultControllerProvider),session=ref.read(sessionControllerProvider);
  if(!vault.ready||session.locked||session.busy||pending.isEmpty)return;
  final store=vault.store,profile=session.activeProfileId;
  final service=MusicStatusService(vault,ref.read(syncControllerProvider));
  final count=await showDialog<int>(context:context,barrierDismissible:false,
    builder:(_)=>MusicBatchStatusEditor(tracks:pending,save:(tracks,progress){
      if(!context.mounted||!vault.ready||!identical(vault.store,store)||session.locked||session.busy||session.activeProfileId!=profile){
        throw StateError('Хранилище было переключено. Откройте список заново.');
      }
      return service.record(selected:tracks,downloaded:true,expectedStore:store,onProgress:progress);
    }));
  if(count!=null&&count>0&&context.mounted){
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Отмечено загруженными: $count')));
  }
}

class MusicBatchStatusEditor extends StatefulWidget {
  const MusicBatchStatusEditor({required this.tracks,required this.save,super.key});
  final List<MusicTrack> tracks;
  final Future<MusicBatchResult> Function(List<MusicTrack>,void Function(int,int)) save;
  @override
  State<MusicBatchStatusEditor> createState()=>_MusicBatchStatusEditorState();
}
class _MusicBatchStatusEditorState extends State<MusicBatchStatusEditor>{
  final selected=<String>{},done=<String>{};
  String query='';
  String? error;
  bool busy=false;
  int progress=0,total=0;
  Future<void> submit()async{
    if(busy||selected.isEmpty)return;
    final batch=widget.tracks.where((t)=>selected.contains(t.id)).toList();
    setState((){busy=true;error=null;progress=0;total=batch.length;});
    try{
      final result=await widget.save(batch,(value,max){
        if(mounted)setState((){progress=value;total=max;});
      });
      if(!mounted)return;
      setState((){done.addAll(result.completed);selected.removeAll(result.completed);busy=false;error=result.error;});
      if(result.remaining.isEmpty&&error==null)Navigator.pop(context,done.length);
    }catch(e){if(mounted)setState((){busy=false;error=e.toString();});}
  }
  @override
  Widget build(BuildContext context){
    final shown=widget.tracks.where((t)=>'${t.artist} ${t.title} ${t.album}'.toLowerCase().contains(query.toLowerCase().trim())).toList();
    return PopScope(canPop:!busy,child:AlertDialog(
      title:const Text('Отметить загруженные треки'),
      content:SizedBox(width:460,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        const Text('Выберите только те композиции, которые уже перенесли в плеер. Меняются только метаданные.'),
        const SizedBox(height:8),
        Text('Выбрано: ${selected.length} · Отмечено: ${done.length}'),
        TextField(enabled:!busy,onChanged:(value)=>setState(()=>query=value),decoration:const InputDecoration(prefixIcon:Icon(Icons.search),labelText:'Поиск треков')),
        Wrap(spacing:4,children:[
          TextButton(onPressed:busy||shown.isEmpty?null:()=>setState(()=>selected.addAll(shown.map((t)=>t.id).where((id)=>!done.contains(id)))),child:const Text('Выбрать видимые')),
          TextButton(onPressed:busy||selected.isEmpty?null:()=>setState(selected.clear),child:const Text('Снять выбор')),
        ]),
        SizedBox(height:MediaQuery.sizeOf(context).height*.34,child:ListView.builder(
          itemCount:shown.length,itemBuilder:(context,index){
            final t=shown[index];
            return CheckboxListTile(key:ValueKey(t.id),contentPadding:EdgeInsets.zero,dense:true,
              controlAffinity:ListTileControlAffinity.leading,title:Text(t.title),subtitle:Text(t.artist),
              value:done.contains(t.id)||selected.contains(t.id),
              onChanged:busy||done.contains(t.id)?null:(value)=>setState((){
                if(value==true){selected.add(t.id);}else{selected.remove(t.id);}
              }));
          },
        )),
        if(busy)...[
          LinearProgressIndicator(value:total==0?null:progress/total),
          Text('Отмечено $progress из $total'),
        ],
        if(error!=null)Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
      ]))),
      actions:[
        TextButton(onPressed:busy?null:()=>Navigator.pop(context,done.length),child:Text(done.isEmpty?'Отмена':'Закрыть')),
        FilledButton(onPressed:busy||selected.isEmpty?null:submit,child:Text(done.isEmpty?'Отметить':'Отметить оставшиеся')),
      ],
    ));
  }
}
