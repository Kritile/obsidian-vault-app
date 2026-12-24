import 'package:flutter/material.dart';
import '../../core/cache/storage_models.dart';
import '../../shared/app_motion.dart';

class _CaptureEntry {
  const _CaptureEntry(this.key, this.title, this.subtitle, this.icon);
  final String key, title, subtitle;
  final IconData icon;
}

const _entries = [
  _CaptureEntry('event','Событие дня','Запись в журнал',Icons.auto_awesome_outlined),
  _CaptureEntry('note','Быстрая заметка','Сохранить мысль',Icons.note_add_outlined),
  _CaptureEntry('care:arachnids','Уход за пауками','Выбрать особь',Icons.bug_report_outlined),
  _CaptureEntry('care:plants','Уход за растениями','Выбрать растение',Icons.eco_outlined),
  _CaptureEntry('task','Задача','Запланировать дело',Icons.task_alt),
  _CaptureEntry('daily','Дневник','Ежедневная запись',Icons.today_outlined),
  _CaptureEntry('training','Тренировка','Записать занятие',Icons.directions_bike),
  _CaptureEntry('music','Трек к загрузке','Музыкальная библиотека',Icons.music_note_outlined),
  _CaptureEntry('collection','Все коллекции','Книги, фильмы, чай, модели',Icons.collections_bookmark_outlined),
  _CaptureEntry('report','Отчёты','Периоды и статистика',Icons.insights_outlined),
];

/// Only selects a capture type. The original workspace validation and write
/// guards remain in showLifeCapture, after this route resolves.
Future<String?> showLifeCaptureMenu(BuildContext context,
    {required MotionPreference motion}) => showModalBottomSheet<String>(
  context:context,
  useSafeArea:true,
  isScrollControlled:true,
  showDragHandle:true,
  builder:(context)=>FractionallySizedBox(
    heightFactor:.84,
    child:_CaptureGrid(motion:motion),
  ),
);

class _CaptureGrid extends StatelessWidget {
  const _CaptureGrid({required this.motion});
  final MotionPreference motion;

  @override
  Widget build(BuildContext context) {
    final theme=Theme.of(context), colors=theme.colorScheme;
    final duration=motionDuration(context,motion,expressive:350,balanced:200);
    return SafeArea(
      top:false,
      child:LayoutBuilder(builder:(context,constraints){
        final columns=constraints.maxWidth<340?1:constraints.maxWidth<620?2:3;
        return Column(children:[
          Padding(
            padding:const EdgeInsets.fromLTRB(16,0,16,12),
            child:Row(children:[
              Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                Text('Новая запись',style:theme.textTheme.titleLarge),
                Text('Что произошло?',style:theme.textTheme.bodyMedium),
              ])),
              IconButton(tooltip:'Закрыть',onPressed:()=>Navigator.pop(context),
                icon:const Icon(Icons.close)),
            ]),
          ),
          Expanded(child:GridView.builder(
            padding:const EdgeInsets.fromLTRB(12,0,12,16),
            gridDelegate:SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount:columns,mainAxisExtent:columns==1?77:110,
              crossAxisSpacing:8,mainAxisSpacing:8,
            ),
            itemCount:_entries.length,
            itemBuilder:(context,index){
              final entry=_entries[index],compact=columns==1;
              final color=index<2?colors.primaryContainer:
                index<4?colors.tertiaryContainer:colors.surfaceContainerHigh;
              final foreground=index<2?colors.onPrimaryContainer:
                index<4?colors.onTertiaryContainer:colors.onSurface;
              final labels=Column(
                mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,
                children:[
                  Text(entry.title,maxLines:2,overflow:TextOverflow.ellipsis,
                    style:theme.textTheme.titleSmall?.copyWith(color:foreground)),
                  Text(entry.subtitle,maxLines:1,overflow:TextOverflow.ellipsis,
                    style:theme.textTheme.labelSmall?.copyWith(color:foreground)),
                ],
              );
              return TweenAnimationBuilder<double>(
                tween:Tween(begin:1,end:0),duration:duration,curve:Curves.easeOutCubic,
                builder:(context,value,child)=>Transform.translate(
                  offset:Offset(0,8*value),child:child),
                child:Material(
                  key:ValueKey('capture-${entry.key}'),
                  color:color,
                  borderRadius:BorderRadius.circular(14),
                  clipBehavior:Clip.antiAlias,
                  child:InkWell(
                    onTap:()=>Navigator.pop(context,entry.key),
                    child:Padding(
                      padding:const EdgeInsets.all(10),
                      child:compact?Row(children:[
                        Icon(entry.icon,color:foreground,size:25),
                        const SizedBox(width:10),Expanded(child:labels),
                        Icon(Icons.chevron_right,color:foreground,size:18),
                      ]):Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                        Icon(entry.icon,color:foreground,size:24),
                        const Spacer(),labels,
                      ]),
                    ),
                  ),
                ),
              );
            },
          )),
        ]);
      }),
    );
  }
}
