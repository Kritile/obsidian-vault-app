import 'package:flutter/material.dart';
import '../../core/markdown/markdown_outline.dart';

Future<MarkdownHeading?> showMarkdownOutline(
  BuildContext context,List<MarkdownHeading> headings,
)=>showDialog<MarkdownHeading>(context:context,
  builder:(_)=>_OutlineDialog(headings:headings));

class _OutlineDialog extends StatefulWidget {
  const _OutlineDialog({required this.headings});
  final List<MarkdownHeading> headings;
  @override State<_OutlineDialog> createState()=>_OutlineDialogState();
}
class _OutlineDialogState extends State<_OutlineDialog>{
  String _query='';
  @override Widget build(BuildContext context){
    String normalize(String value)=>value.trim().toLowerCase().replaceAll('ё','е');
    final q=normalize(_query);
    final entries=widget.headings.where((heading)=>normalize(heading.title).contains(q)).toList(growable:false);
    return Dialog(insetPadding:const EdgeInsets.symmetric(horizontal:10,vertical:16),
      child:SizedBox(width:540,height:500,child:Column(children:[
        Padding(padding:const EdgeInsets.fromLTRB(14,12,8,2),child:Row(children:[
          Expanded(child:Text('Оглавление',style:Theme.of(context).textTheme.titleLarge)),
          IconButton(tooltip:'Закрыть',onPressed:()=>Navigator.pop(context),icon:const Icon(Icons.close)),
        ])),
        const Padding(padding:EdgeInsets.symmetric(horizontal:14),child:Text('Переход к заголовку в редакторе')),
        Padding(padding:const EdgeInsets.fromLTRB(12,10,12,8),child:TextField(
          onChanged:(value)=>setState(()=>_query=value),
          decoration:const InputDecoration(prefixIcon:Icon(Icons.search),hintText:'Найти заголовок'),
        )),
        Expanded(child:entries.isEmpty?const Center(child:Text('Нет заголовков по запросу')):
          ListView.builder(itemCount:entries.length,itemBuilder:(context,index){
            final heading=entries[index];
            return ListTile(
              key:ValueKey(heading.offset),dense:true,
              leading:Text('H${heading.level}',style:Theme.of(context).textTheme.labelLarge),
              title:Text(heading.title,maxLines:2,overflow:TextOverflow.ellipsis),
              subtitle:Text('Строка ${heading.line}'),
              onTap:()=>Navigator.pop(context,heading),
            );
          })),
      ])),
    );
  }
}
