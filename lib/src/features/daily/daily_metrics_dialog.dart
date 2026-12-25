import 'package:flutter/material.dart';

import '../../core/vault/daily_note_service.dart';
import '../../core/vault/vault_models.dart';

class DailyMetricsDialog extends StatefulWidget {
  const DailyMetricsDialog({required this.note,required this.save,super.key});
  final ParsedNote note;
  final Future<void> Function(Map<String,String>) save;

  @override
  State<DailyMetricsDialog> createState()=>_DailyMetricsDialogState();
}

class _DailyMetricsDialogState extends State<DailyMetricsDialog> {
  final form=GlobalKey<FormState>();
  late final initial={
    for(final key in DailyNoteService.metricLabels.keys)
      key:DailyNoteService.metricValue(widget.note,key),
  };
  late final controllers={
    for(final entry in initial.entries)
      entry.key:TextEditingController(text:entry.value),
  };
  bool busy=false;
  String? error;

  @override
  void dispose(){
    for(final controller in controllers.values){controller.dispose();}
    super.dispose();
  }

  Future<void> submit() async {
    if(busy || !form.currentState!.validate()) return;
    final changes={
      for(final entry in controllers.entries)
        if(entry.value.text.trim()!=initial[entry.key]) entry.key:entry.value.text.trim(),
    };
    setState((){busy=true;error=null;});
    try{
      await widget.save(changes);
      if(mounted){setState(()=>busy=false);Navigator.pop(context);}
    }catch(e){if(mounted)setState((){busy=false;error=e.toString();});}
  }

  @override
  Widget build(BuildContext context)=>PopScope(canPop:!busy,child:AlertDialog(
    title:const Text('Изменить показатели'),
    content:SingleChildScrollView(child:SizedBox(width:420,child:Form(
      key:form, child:Column(mainAxisSize:MainAxisSize.min,children:[
        for(final entry in DailyNoteService.metricLabels.entries)
          Padding(padding:const EdgeInsets.only(bottom:12), child:TextFormField(
            controller:controllers[entry.key],enabled:!busy,
            keyboardType:TextInputType.numberWithOptions(decimal:entry.key=='sleep'),
            decoration:InputDecoration(labelText:entry.value),
            // Preserve legacy or missing data of untouched metrics.
            validator:(value)=> (value??'').trim()==initial[entry.key] ? null :
                DailyNoteService.metricError(entry.key,value??''),
          )),
        const Text('Пустое поле — нет данных. Ноль — измеренное значение.'),
        if(error!=null)Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
      ]),
    ))),
    actions:[
      TextButton(onPressed:busy?null:()=>Navigator.pop(context),child:const Text('Отмена')),
      FilledButton(onPressed:busy?null:submit,child:Text(busy?'Сохранение…':'Сохранить показатели')),
    ],
  ));
}
