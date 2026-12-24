import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import '../../core/vault/life_hub.dart';

const lifeLogPresetsKey='__vellum_life_log_presets_v1__';
const _periods=['Последние','30 минут','Сегодня','2 дня','Неделя','Период'];
const _modes=['events','edits','all'];
const _kinds=['','event','note','task','daily','training','care','collection','music','archive','edit','report'];
const _limits=[20,30,50,100];

class LifeLogPreset {
  const LifeLogPreset({required this.name,required this.period,required this.mode,
    required this.kind,required this.limit,this.range});
  final String name,period,mode,kind;
  final int limit;
  final DateTimeRange? range;
  Map<String,Object?> toJson()=>{'name':name,'period':period,'mode':mode,'kind':kind,'limit':limit,
    if(range!=null&&period=='Период')...{'start':lifeDay(range!.start),'end':lifeDay(range!.end)}};
  static DateTime? _day(Object? value){
    if(value is! String)return null;
    final parsed=DateTime.tryParse(value);
    return parsed!=null&&lifeDay(parsed)==value?parsed:null;
  }
  static List<LifeLogPreset> decode(Uint8List? bytes){
    if(bytes==null||bytes.length>100000)return [];
    try{
      final raw=jsonDecode(utf8.decode(bytes));
      if(raw is! List)return [];
      final result=<LifeLogPreset>[],seen=<String>{};
      for(final entry in raw){
        if(entry is! Map)continue;
        final rawName=entry['name'],period=entry['period'],mode=entry['mode'],kind=entry['kind'],limit=entry['limit'];
        if(rawName is! String||period is! String||mode is! String||kind is! String||limit is! int)continue;
        final name=rawName.trim();
        if(name.isEmpty||name.length>60||!_periods.contains(period)||!_modes.contains(mode)||
            !_kinds.contains(kind)||!_limits.contains(limit)) {
          continue;
        }
        DateTimeRange? range;
        if(period=='Период'){
          final start=_day(entry['start']),end=_day(entry['end']);
          if(start==null||end==null||end.isBefore(start))continue;
          range=DateTimeRange(start:start,end:end);
        }
        if(!seen.add(name.toLowerCase()))continue;
        result.add(LifeLogPreset(name:name,period:period,mode:mode,kind:kind,limit:limit,range:range));
        if(result.length==12)break;
      }
      return result;
    }catch(_){return [];}
  }
  static Uint8List encode(Iterable<LifeLogPreset> values)=>Uint8List.fromList(
    utf8.encode(jsonEncode(values.take(12).map((value)=>value.toJson()).toList())));
}
enum PresetChoice {apply,save,delete}

Future<(PresetChoice,LifeLogPreset?)?> showLifeLogPresetPicker(
  BuildContext context,List<LifeLogPreset> presets, {required Map<String,String> kindLabels, bool canSave = true})=>
  showModalBottomSheet<(PresetChoice,LifeLogPreset?)>(
    context:context,showDragHandle:true,isScrollControlled:true,useSafeArea:true,
    builder:(context)=>FractionallySizedBox(heightFactor:.72,child:SafeArea(top:false,child:Column(children:[
      Padding(padding:const EdgeInsets.fromLTRB(16,0,16,8),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Text('Сохранённые фильтры',style:Theme.of(context).textTheme.titleLarge),
        const Text('Тип, период и лимит сохраняются локально. Текст поиска не сохраняется.'),
        if (!canSave) const Text('Снимите фильтр объекта, чтобы сохранить набор.'),
      ])),
      ListTile(leading:const Icon(Icons.bookmark_add_outlined),
        title:const Text('Сохранить текущий фильтр'),
        enabled:canSave&&presets.length<12,
        onTap:!canSave||presets.length>=12?null:()=>Navigator.pop(context,(PresetChoice.save,null))),
      const Divider(height:1),
      Expanded(child:presets.isEmpty?const Center(child:Text('Пока нет сохранённых фильтров')):ListView.builder(
        itemCount:presets.length,itemBuilder:(context,index){
          final item=presets[index],mode=switch(presets[index].mode){'edits'=>'Правки','all'=>'Все','events'=>'События',_=>'События'};
          return ListTile(leading:const Icon(Icons.bookmark_outline),
            title:Text(item.name,maxLines:2,overflow:TextOverflow.ellipsis),
            subtitle:Text('$mode · ${kindLabels[item.kind]??'Все типы'} · ${item.period} · ${item.limit}'),
            onTap:()=>Navigator.pop(context,(PresetChoice.apply,item)),
            trailing:IconButton(tooltip:'Удалить фильтр ${item.name}',icon:const Icon(Icons.delete_outline),
              onPressed:()=>Navigator.pop(context,(PresetChoice.delete,item))),
          );
        })),
    ]))),
  );

Future<String?> showLifeLogPresetName(BuildContext context,{required String initial})=>
  showDialog<String>(context:context,builder:(_)=>_PresetNameDialog(initial:initial));

class _PresetNameDialog extends StatefulWidget {
  const _PresetNameDialog({required this.initial});
  final String initial;
  @override State<_PresetNameDialog> createState()=>_PresetNameDialogState();
}
class _PresetNameDialogState extends State<_PresetNameDialog>{
  late final _controller=TextEditingController(text:widget.initial);
  @override void dispose(){_controller.dispose();super.dispose();}
  @override Widget build(BuildContext context)=>AlertDialog(
    title:const Text('Название фильтра'),
    content:TextField(controller:_controller,maxLength:60,
      decoration:const InputDecoration(labelText:'Название'),onChanged:(_)=>setState((){})),
    actions:[
      TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Отмена')),
      FilledButton(onPressed:_controller.text.trim().isEmpty?null:()=>Navigator.pop(context,_controller.text.trim()),
        child:const Text('Сохранить')),
    ],
  );
}
