import 'dart:convert';

import 'life_hub.dart';

/// Guess neither identity nor recording equivalence. Equal normalized titles
/// and artists are only candidates; two explicitly different albums may be
/// different releases of the same recording.
class MusicMatch {
  const MusicMatch(this.track,{required this.needsConfirmation});
  final MusicTrack track;
  final bool needsConfirmation;
}

String musicMatchText(String value)=>value.trim().toLowerCase()
    .replaceAll('ё','е').replaceAll(RegExp(r'\s+'),' ');

List<MusicMatch> musicMatches(Iterable<MusicTrack> tracks,{
  required String title,required String artist,required String album,
}){
  final t=musicMatchText(title),a=musicMatchText(artist),b=musicMatchText(album);
  if(t.isEmpty||a.isEmpty)return const [];
  final result=<MusicMatch>[];
  for(final track in tracks){
    if(musicMatchText(track.title)!=t||musicMatchText(track.artist)!=a)continue;
    final known=musicMatchText(track.album);
    result.add(MusicMatch(track,needsConfirmation:b.isEmpty||known.isEmpty||known==b));
  }
  result.sort((left,right){
    if(left.needsConfirmation!=right.needsConfirmation)return left.needsConfirmation?-1:1;
    final album=musicMatchText(left.track.album).compareTo(musicMatchText(right.track.album));
    if(album!=0)return album;
    final id=left.track.id.compareTo(right.track.id);
    return id==0?(left.track.path??'').compareTo(right.track.path??''):id;
  });
  return List.unmodifiable(result);
}

/// A local ephemeral token for the exact potential-duplicate set and draft.
/// An empty token means no explicit separate-version confirmation is needed.
String musicMatchConfirmation(Iterable<MusicMatch> matches,{
  required String title,required String artist,required String album,
}){
  final rows=matches.where((match)=>match.needsConfirmation).map((match){
    final track=match.track;
    return jsonEncode([track.id,track.path,musicMatchText(track.title),
      musicMatchText(track.artist),musicMatchText(track.album),track.downloaded]);
  }).toList()..sort();
  if(rows.isEmpty)return '';
  return jsonEncode([musicMatchText(title),musicMatchText(artist),musicMatchText(album),rows]);
}
