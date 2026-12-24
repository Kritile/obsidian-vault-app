import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/sync/sync_run_summary.dart';

class SyncDiagnosticCopy extends StatelessWidget {
  const SyncDiagnosticCopy({required this.summary,super.key});
  final SyncRunSummary summary;

  @override
  Widget build(BuildContext context)=>OutlinedButton.icon(
    icon:const Icon(Icons.copy),
    label:const Text('Скопировать безопасную диагностику'),
    onPressed:()async{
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
    },
  );
}
