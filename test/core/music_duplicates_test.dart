import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/core/markdown/obsidian_parser.dart';
import 'package:pavel_vault/src/core/vault/life_hub.dart';
import 'package:pavel_vault/src/core/vault/music_duplicates.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';

void main(){
  test('matches exact normalized artist/title from snapshot and notes, not punctuation or unrelated recording names',(){
    final parser=ObsidianParser();
    VaultDocument doc(String path,String source)=>VaultDocument(path:path,bytes:parser.encode(source),modifiedAt:DateTime(2026));
    final snapshot=doc(musicSnapshotPath,jsonEncode({'version':1,'tracks':[
      ['snapshot','Ёлка Song','Test Artist','Test Artist','Album','Genre','2024',0,0,'FLAC',120,'','','',''],
    ]}));
    final manual=parser.parse(doc('$musicFolder/Треки/manual-note.md',lifeMarkdown({
      'type':'music-track','track_id':'manual-note','title':'Ёлка Song','artist':'Test Artist','album':'Second Album','downloaded':false,
    },'Test')));
    final tracks=loadMusicLibrary([snapshot],[manual]);
    final matches=musicMatches(tracks,title:'елка  song ',artist:' TEST ARTIST',album:'Album');
    expect(matches.map((item)=>item.track.id),['snapshot','manual-note']);
    expect(matches.first.track.downloaded,isTrue);
    expect(matches.first.needsConfirmation,isTrue);
    expect(matches.last.needsConfirmation,isFalse);
    expect(musicMatches(tracks,title:'елка-song',artist:'Test Artist',album:'Album'),isEmpty);
    expect(musicMatches(tracks,title:'елка song',artist:'Other Artist',album:'Album'),isEmpty);
    expect(musicMatches(tracks,title:'елка song',artist:'Test Artist',album:'').every((item)=>item.needsConfirmation),isTrue);
  });

  test('confirmation binds the current potential match set and draft, not order or irrelevant different releases',(){
    final tracks=[
      const MusicTrack(id:'a',title:'Title',artist:'Artist',album:'Album',downloaded:true),
      const MusicTrack(id:'b',title:'Title',artist:'Artist',album:'Other'),
    ];
    String token(Iterable<MusicTrack> input,{String album='Album'})=>musicMatchConfirmation(
      musicMatches(input,title:'Title',artist:'Artist',album:album),title:'Title',artist:'Artist',album:album);
    final initial=token(tracks);
    expect(initial,isNotEmpty);
    expect(token(tracks.reversed),initial);
    expect(token([...tracks,const MusicTrack(id:'c',title:'Title',artist:'Artist',album:'Third')]),initial);
    expect(token([...tracks,const MusicTrack(id:'c',title:'Title',artist:'Artist')]),isNot(initial));
    expect(token([tracks.first.withStatus(false),tracks.last]),isNot(initial));
    expect(token(tracks,album:'Unknown'),isEmpty);
    expect(token(tracks,album:''),isNot(initial));
  });
}
