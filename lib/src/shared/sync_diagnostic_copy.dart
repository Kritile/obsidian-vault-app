import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/sync/sync_run_summary.dart';

class SyncDiagnosticCopy extends StatelessWidget {
  const SyncDiagnosticCopy({required this.summary,super.key});
  final SyncRunSummary summary;

  Future<void> _copy(BuildContext context)async{
    try{
      await Clipboard.setData(ClipboardData(text:summary.safeText));
      if(context.mounted){
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content:Text('Диагностика скопирована без личных данных')));
      }
    }catch(_){
      if(context.mounted){
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content:Text('Не удалось скопировать диагностику')));
      }
    }
  }

  @override
  Widget build(BuildContext context)=>LayoutBuilder(builder:(context,constraints){
    final hint=summary.suggestion;
    const label=Text('Скопировать безопасную диагностику',textAlign:TextAlign.center);
    return Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      if(hint!=null)...[
        Text(hint,style:Theme.of(context).textTheme.bodySmall),
        const SizedBox(height:6),
      ],
      if(constraints.maxWidth<320)
        OutlinedButton(onPressed:()=>_copy(context),child:label)
      else
        OutlinedButton.icon(icon:const Icon(Icons.copy),label:label,onPressed:()=>_copy(context)),
    ]);
  });
}
