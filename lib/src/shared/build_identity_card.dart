import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../core/build_identity.dart';

class BuildIdentityCard extends StatelessWidget{
  const BuildIdentityCard({this.identity=BuildIdentity.current,super.key});
  final BuildIdentity identity;
  Future<void> _copy(BuildContext context,String value)async{
    try{
      await Clipboard.setData(ClipboardData(text:value));
      if(context.mounted)ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content:Text('Скопировано')));
    }catch(_){
      if(context.mounted)ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content:Text('Не удалось скопировать')));
    }
  }
  @override
  Widget build(BuildContext context)=>Card(child:Padding(padding:const EdgeInsets.all(14),child:Column(
    crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Text(identity.label,style:Theme.of(context).textTheme.titleMedium),
      if(identity.sourceSha!=null)SelectableText('Commit: ${identity.sourceSha!}'),
      if(identity.preview)const Text('Предварительная сборка. Сначала сохраните несинхронизированные данные в прежнем приложении.'),
      const SizedBox(height:8),
      OutlinedButton(onPressed:()=>_copy(context,identity.safeText),child:const Text('Копировать сведения о сборке')),
      TextButton(onPressed:()=>_copy(context,BuildIdentity.releasesUrl),child:const Text('Копировать ссылку на релизы')),
    ],
  )));
}
