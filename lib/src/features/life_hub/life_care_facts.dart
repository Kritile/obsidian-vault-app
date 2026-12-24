import 'package:flutter/material.dart';
import '../../core/vault/life_hub.dart';

/// Exact recorded action only. Missing history is unknown, never overdue.
DateTime? lastCareFact(Iterable<LifeEvent> events,String action,DateTime now){
  DateTime? latest;
  final upper=now.add(const Duration(minutes:1));
  for(final event in events){
    if(event.title.split(' · ').first!=action||event.date.isAfter(upper))continue;
    if(latest==null||event.date.isAfter(latest))latest=event.date;
  }
  return latest;
}

int compareCareFactsOldest(DateTime? a,DateTime? b){
  if(a==null)return b==null?0:-1;
  if(b==null)return 1;
  return a.compareTo(b);
}

class CareQuickFacts extends StatelessWidget{
  const CareQuickFacts({super.key,required this.section,required this.events,required this.now});
  final String section;
  final Iterable<LifeEvent> events;
  final DateTime now;
  @override
  Widget build(BuildContext context){
    final actions=section=='arachnids'
      ? [('Корм принят','Корм',Icons.restaurant_outlined),
        ('Грунт увлажнён','Грунт',Icons.water_drop_outlined)]
      : [('Полил','Полив',Icons.water_drop_outlined)];
    final theme=Theme.of(context);
    return Wrap(spacing:6,runSpacing:5,children:[
      for(final action in actions)
        DecoratedBox(
          decoration:BoxDecoration(color:theme.colorScheme.surfaceContainerHigh,
            borderRadius:BorderRadius.circular(8)),
          child:Padding(padding:const EdgeInsets.symmetric(horizontal:7,vertical:5),
            child:Row(mainAxisSize:MainAxisSize.min,children:[
              Icon(action.$3,size:14,color:theme.colorScheme.primary),const SizedBox(width:4),
              Flexible(child:Text('${action.$2}: ${_fact(action.$1)}',
                style:theme.textTheme.labelSmall,maxLines:2,overflow:TextOverflow.ellipsis)),
            ])),
        ),
    ]);
  }
  String _fact(String action){
    final last=lastCareFact(events,action,now);
    return last==null?'нет записи':lifeDay(last);
  }
}
