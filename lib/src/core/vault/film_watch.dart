import 'life_hub.dart';
import 'vault_models.dart';

enum FilmWatchState {planned,watched,unknown,ambiguous}

class FilmWatchFact {
  FilmWatchFact({required this.note,required this.state,required this.latestStatus,
    required Iterable<LifeEvent> watchRecords}):watchRecords=List.unmodifiable(watchRecords);
  final ParsedNote note;
  final FilmWatchState state;
  final LifeEvent? latestStatus;
  /// These are source records, not an inferred number of distinct viewings.
  final List<LifeEvent> watchRecords;
  LifeEvent? get lastWatched=>watchRecords.firstOrNull;
  bool get inHistory=>watchRecords.isNotEmpty||state==FilmWatchState.watched;
}

FilmWatchState _metadataState(ParsedNote note){
  final status=lifeText(note.frontmatter['status']).trim().toLowerCase().replaceAll('ё','е');
  return switch(status){
    'planned'||'watchlist'||'to watch'||'to-watch'||'в планах'||'к просмотру'||'запланировано'||'запланирован'=>FilmWatchState.planned,
    'watched'||'seen'||'просмотрен'||'просмотрено'||'посмотрел'||'посмотрено'||'посмотрен'=>FilmWatchState.watched,
    _=>FilmWatchState.unknown,
  };
}

FilmWatchState? _action(LifeEvent event){
  if(event.type!='collection')return null;
  if(event.title.startsWith('Посмотрел · '))return FilmWatchState.watched;
  if(event.title.startsWith('В планах · '))return FilmWatchState.planned;
  return null;
}

List<FilmWatchFact> filmWatchFacts(Iterable<ParsedNote> notes,Iterable<LifeEvent> events,DateTime now){
  final section=lifeSections.firstWhere((section)=>section.key=='films');
  final films={for(final note in notes.where(section.includes))note.document.path:note};
  final byPath=<String,List<LifeEvent>>{};
  final seen=<({String path,String source,String title,int time,bool precise})>{};
  for(final event in events){
    if(!films.containsKey(event.path)||_action(event)==null||
        event.date.isAfter(now.add(const Duration(minutes:1)))){continue;}
    final key=(path:event.path,source:event.sourcePath,title:event.title,time:event.date.microsecondsSinceEpoch,precise:event.hasTime);
    if(seen.add(key))byPath.putIfAbsent(event.path,()=>[]).add(event);
  }
  final result=<FilmWatchFact>[];
  for(final entry in films.entries){
    final actions=byPath[entry.key]??<LifeEvent>[];
    actions.sort((a,b){
      final order=b.date.compareTo(a.date);
      if(order!=0)return order;
      return a.sourcePath.compareTo(b.sourcePath);
    });
    final latest=actions.firstOrNull;
    var state=latest==null?_metadataState(entry.value):_action(latest)!;
    if(latest!=null){
      final sameDay=actions.where((event)=>lifeDay(event.date)==lifeDay(latest.date)).toList();
      // A date-only record cannot establish an ordering relative to a
      // precise event on that day. Conflicting states must not be guessed.
      final simultaneous=sameDay.where((event)=>event.date.isAtSameMomentAs(latest.date))
          .any((event)=>_action(event)!=state);
      final imprecise=sameDay.any((event)=>!event.hasTime)&&sameDay.any((event)=>_action(event)!=state);
      if(simultaneous||imprecise)state=FilmWatchState.ambiguous;
    }
    result.add(FilmWatchFact(note:entry.value,state:state,latestStatus:latest,
      watchRecords:actions.where((event)=>_action(event)==FilmWatchState.watched)));
  }
  return List.unmodifiable(result);
}

String _fold(String value)=>value.toLowerCase().replaceAll('ё','е');
int _dateDescending(DateTime? a,DateTime? b)=>a==null?(b==null?0:1):b==null?-1:b.compareTo(a);
List<FilmWatchFact> filterFilmWatchFacts(Iterable<FilmWatchFact> facts,{required String filter,String query=''}){
  final terms=_fold(query.trim()).split(RegExp(r'\s+')).where((item)=>item.isNotEmpty).toList();
  final result=facts.where((item){
    final selected=switch(filter){
      'planned'=>item.state==FilmWatchState.planned,
      'history'=>item.inHistory,
      'unknown'=>item.state==FilmWatchState.unknown||item.state==FilmWatchState.ambiguous,
      _=>true,
    };
    final fields=_fold([lifeTitle(item.note),item.note.document.path,
      lifeText(item.note.frontmatter['year']),lifeText(item.note.frontmatter['director']),
      lifeText(item.note.frontmatter['genre'])].join(' '));
    return selected&&terms.every(fields.contains);
  }).toList();
  result.sort((a,b){
    final order=filter=='history'?_dateDescending(a.lastWatched?.date,b.lastWatched?.date):
        filter=='planned'?_dateDescending(a.latestStatus?.date,b.latestStatus?.date):0;
    if(order!=0)return order;
    final title=_fold(lifeTitle(a.note)).compareTo(_fold(lifeTitle(b.note)));
    return title==0?a.note.document.path.compareTo(b.note.document.path):title;
  });
  return result;
}
