import '../../core/vault/life_hub.dart';

enum MusicSort {
  artist('Исполнитель'),
  title('Название'),
  album('Альбом'),
  duration('Длительность'),
  pending('Сначала очередь');

  const MusicSort(this.label);
  final String label;
}

String _normal(String value)=>value.toLowerCase().replaceAll('ё','е').trim();
String _albumKey(MusicTrack t)=>'${t.albumArtist.isEmpty?t.artist:t.albumArtist}\u001f${t.album}';

List<MusicTrack> filterMusicTracks(Iterable<MusicTrack> tracks,{
  String query='',String status='',String artist='',String album='',
  String format='',MusicSort sort=MusicSort.artist,
}){
  final terms=_normal(query).split(RegExp(r'\s+')).where((value)=>value.isNotEmpty);
  final result=tracks.where((t){
    final haystack=_normal([t.title,t.artist,t.album,t.albumArtist,t.genre,t.year,t.format].join(' '));
    return (status.isEmpty||t.downloaded==(status=='yes'))&&
      (artist.isEmpty||t.artist==artist)&&(album.isEmpty||_albumKey(t)==album)&&
      (format.isEmpty||t.format.trim().toUpperCase()==format)&&terms.every(haystack.contains);
  }).toList();
  int compare(MusicTrack a,MusicTrack b){
    int primary=switch(sort){
      MusicSort.artist=>_normal(a.artist).compareTo(_normal(b.artist)),
      MusicSort.title=>_normal(a.title).compareTo(_normal(b.title)),
      MusicSort.album=>_normal(a.album).compareTo(_normal(b.album)),
      MusicSort.duration=>b.duration.compareTo(a.duration),
      MusicSort.pending=>(a.downloaded?1:0).compareTo(b.downloaded?1:0),
    };
    if(primary!=0)return primary;
    primary=_normal(a.artist).compareTo(_normal(b.artist));
    if(primary!=0)return primary;
    primary=_normal(a.title).compareTo(_normal(b.title));
    return primary==0?a.id.compareTo(b.id):primary;
  }
  return result..sort(compare);
}

/// Unknown durations are omitted by the caller, rather than represented
/// as played/saved time of zero.
String formatMusicDuration(int seconds){
  final hours=seconds~/3600,minutes=(seconds%3600)~/60,rest=seconds%60;
  if(hours==0)return '$minutes:${rest.toString().padLeft(2,'0')}';
  return '$hours ч ${minutes.toString().padLeft(2,'0')} мин';
}
