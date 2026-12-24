import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/core/vault/life_hub.dart';
import 'package:pavel_vault/src/core/vault/music_download_queue.dart';

void main() {
  test('queue exports pending track metadata only, deterministic order and safe CSV cells', () {
    const tracks=[
      MusicTrack(id:'done',title:'Downloaded track',artist:'Already',downloaded:true),
      MusicTrack(id:'pending2',title:'Second',artist:'Zebra',album:'Collection'),
      MusicTrack(id:'pending1',title:'Quote "title", test',artist:'=Formula',album:'Альбом',genre:'Rock',releaseMbid:'release-id'),
    ];
    final text=musicDownloadQueueText(tracks);
    expect(text.split('\n').where((s)=>s.isNotEmpty).toList(),[
      '=Formula — Quote "title", test · Альбом',
      'Zebra — Second · Collection',
    ]);
    final csv=musicDownloadQueueCsv(tracks);
    expect(csv,contains('artist,title,album,genre,release_mbid'));
    expect(csv,contains('"\'=Formula","Quote ""title"", test","Альбом","Rock","release-id"'));
    expect(csv,isNot(contains('Downloaded track')));
    expect(csv.split('\n').where((s)=>s.trim().isNotEmpty).length,3);
  });

  test('music status file path rejects malformed track IDs', () {
    expect(musicStatusPath(const MusicTrack(id:'manual-123',title:'Track',artist:'Artist')),
      '$musicFolder/Статусы/manual-123.md');
    for (final id in ['../bad','bad/child',r'bad\child','..','','C:bad']) {
      expect(()=>musicStatusPath(MusicTrack(id:id,title:'Track',artist:'Artist')),
          throwsA(isA<FormatException>()));
    }
  });
}
