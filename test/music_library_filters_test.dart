import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/core/vault/life_hub.dart';
import 'package:pavel_vault/src/features/life_hub/music_library_filters.dart';

void main(){
  const tracks=[
    MusicTrack(id:'b',title:'Second',artist:'Artist',album:'Album',format:'flac',duration:180,downloaded:true),
    MusicTrack(id:'a',title:'First',artist:'Artist',album:'Album',format:'mp3',duration:0),
    MusicTrack(id:'z',title:'Another',artist:'Other',album:'Other',format:'FLAC',duration:360,downloaded:true),
  ];
  test('multiword local search combines format and status',(){
    expect(filterMusicTracks(tracks,query:'artist album',format:'FLAC').single.id,'b');
    expect(filterMusicTracks(tracks,query:'artist album',status:'no').single.id,'a');
    expect(filterMusicTracks(tracks,query:'mp3 first').single.id,'a');
  });
  test('duration and queue sort are deterministic and unknown durations last',(){
    expect(filterMusicTracks(tracks,sort:MusicSort.duration).map((t)=>t.id),['z','b','a']);
    expect(filterMusicTracks(tracks,sort:MusicSort.pending).first.id,'a');
    expect(formatMusicDuration(3660),'1 ч 01 мин');
    expect(formatMusicDuration(180),'3:00');
  });
}
