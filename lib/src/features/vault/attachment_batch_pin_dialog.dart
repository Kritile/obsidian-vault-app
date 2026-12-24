import 'package:flutter/material.dart';
import '../../core/sync/attachment_download_plan.dart';
import '../../core/sync/attachment_policy.dart';
import '../../core/vault/vault_models.dart';

class AttachmentBatchPinDialog extends StatefulWidget {
  const AttachmentBatchPinDialog({required this.catalogue,super.key});
  final List<VaultFileMetadata> catalogue;
  @override
  State<AttachmentBatchPinDialog> createState()=>_AttachmentBatchPinDialogState();
}
class _AttachmentBatchPinDialogState extends State<AttachmentBatchPinDialog>{
  final selected=<String>{};
  String _size(int value){
    if(value<1024)return '$value Б';
    if(value<1024*1024)return '${(value/1024).toStringAsFixed(1)} КБ';
    if(value<1024*1024*1024)return '${(value/1024/1024).toStringAsFixed(1)} МБ';
    return '${(value/1024/1024/1024).toStringAsFixed(2)} ГБ';
  }

  @override
  Widget build(BuildContext context){
    final choices={for(final item in widget.catalogue)if(AttachmentPolicy.isAttachment(item.path))item.path:item}.values.toList();
    final plan=AttachmentDownloadPlan.fromCatalogue(choices.where((item)=>selected.contains(item.path)),const AttachmentPolicy());
    return AlertDialog(
      insetPadding:const EdgeInsets.symmetric(horizontal:10,vertical:16),
      titlePadding:const EdgeInsets.fromLTRB(12,16,12,4),
      contentPadding:const EdgeInsets.fromLTRB(12,8,12,4),
      title:const Text('Вложения офлайн'),
      content:SizedBox(width:420,height:420,child:ListView.builder(
        itemCount:choices.length+1,
        itemBuilder:(context,index){
          if(index==0){return Column(crossAxisAlignment:CrossAxisAlignment.start,mainAxisSize:MainAxisSize.min,children:[
            const Text('Выберите файлы. Закрепление сохраняет план для следующего обмена.'),
            Wrap(spacing:4,children:[
              TextButton(onPressed:()=>setState(()=>selected.addAll(choices.map((item)=>item.path))),child:const Text('Выбрать все')),
              TextButton(onPressed:()=>setState(selected.clear),child:const Text('Снять выбор')),
            ]),
            Text('Выбрано облачных: ${plan.selectedCloud} · офлайн: ${plan.alreadyLocal}'),
            Text('Известный объём: ${_size(plan.knownBytes)}'),
            if(plan.unknownSizes>0)Text('Без размера: ${plan.unknownSizes}'),
            const Divider(height:8),
          ]);}
          final item=choices[index-1];
          return CheckboxListTile(dense:true,contentPadding:EdgeInsets.zero,
            value:selected.contains(item.path),title:Text(item.path,maxLines:2,overflow:TextOverflow.ellipsis),
            subtitle:Text(item.remoteOnly?(item.size==null?'В облаке · размер неизвестен':'В облаке · ${_size(item.size!)}'):'Уже офлайн'),
            onChanged:(value)=>setState((){if(value==true){selected.add(item.path);}else{selected.remove(item.path);}}));
        },
      )),
      actions:[
        TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Отмена')),
        FilledButton(onPressed:selected.isEmpty?null:()=>Navigator.pop(context,Set<String>.unmodifiable(selected)),
          child:Text('Закрепить (${selected.length})')),
      ]);
  }
}
