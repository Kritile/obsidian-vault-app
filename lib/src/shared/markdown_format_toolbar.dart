import 'package:flutter/material.dart';
import '../core/editor/markdown_toolbar.dart';

class MarkdownFormatToolbar extends StatelessWidget{
 const MarkdownFormatToolbar({super.key,required this.enabled,required this.onAction});
 final bool enabled;
 final ValueChanged<MarkdownEditAction> onAction;
 static const _actions=[
  (MarkdownEditAction.bold,Icons.format_bold,'Полужирный'),
  (MarkdownEditAction.italic,Icons.format_italic,'Курсив'),
  (MarkdownEditAction.heading,Icons.title,'Подзаголовок'),
  (MarkdownEditAction.bullet,Icons.format_list_bulleted,'Маркированный список'),
  (MarkdownEditAction.checkbox,Icons.check_box_outlined,'Добавить checkbox'),
  (MarkdownEditAction.quote,Icons.format_quote,'Цитата'),
  (MarkdownEditAction.inlineCode,Icons.code,'Код в строке'),
  (MarkdownEditAction.codeBlock,Icons.integration_instructions_outlined,'Блок кода'),
  (MarkdownEditAction.wikiLink,Icons.link,'Wiki-ссылка'),
 ];
 @override Widget build(BuildContext context)=>Material(
   color:Theme.of(context).colorScheme.surfaceContainerLow,
   child:SingleChildScrollView(scrollDirection:Axis.horizontal,child:Row(children:[
     for(final item in _actions)
       IconButton(tooltip:item.$3,icon:Icon(item.$2),
         onPressed:enabled?()=>onAction(item.$1):null),
   ])),
 );
}
