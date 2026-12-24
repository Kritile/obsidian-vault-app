import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/core/vault/life_hub.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';

VaultDocument doc(String path, String content) => VaultDocument(
  path: path,
  bytes: Uint8List.fromList(utf8.encode(content)),
  modifiedAt: DateTime(2026, 12, 23),
);
ParsedNote note(String path, Map<String, Object?> fields, [String text = '']) =>
    ParsedNote(
      document: doc(path, text),
      frontmatter: fields,
      body: text,
      type: VaultEntityType.note,
      tags: [],
      links: [],
      tasks: [],
    );

void main() {
  test('care journal follows a renamed specimen only when historical ID is unique',(){
    const old='Areas/Паукообразные/Животные/old.md';
    const renamed='Areas/Паукообразные/Животные/renamed.md';
    final care=appendCareJournal(
      '# Care\n\n| Дата | Особь | Событие | Результат | Комментарий |\n| --- | --- | --- | --- | --- |\n',
      path:old,id:'LP-01',action:'Наблюдение',at:DateTime(2026,12,23));
    final journal=note(careJournalPath,{},care);
    final specimen=note(renamed,{'type':'specimen','id':'LP-01'});
    final event=lifeHistory([journal,specimen]).single;
    expect(event.path,renamed);
    expect(event.sourcePath,careJournalPath);
    final duplicate=note('Areas/Паукообразные/Животные/duplicate.md',{'type':'specimen','id':'LP-01'});
    expect(lifeHistory([journal,specimen,duplicate]).single.path,old);
    final other=note('Areas/Растения/Plant.md',{'type':'plant','id':'LP-01'});
    expect(lifeHistory([journal,specimen,other]).single.path,renamed);
    expect(lifeHistory([journal,specimen],excluded:[renamed]),isEmpty);
  });


  test('care and collection log rows identify actual journals separately from targets', () {
    const target = 'Areas/Паукообразные/Животные/A.md';
    const action = '$actionJournalFolder/a.md';
    const technical = '$lifeTechnicalFolder/day.md';
    final care = appendCareJournal(
      '# Care\n\n| Дата | Особь | Событие | Результат | Комментарий |\n| --- | --- | --- | --- | --- |\n',
      path: target, id: 'TEST', action: 'Наблюдение', at: DateTime(2026,12,23,12),
    );
    final events = lifeHistory([
      note(careJournalPath, {}, care),
      note(action, {'type':'vault-action','day':'2026-12-23','target_path':target,
        'target_title':'TEST','action':'Наблюдение'}),
      note(technical, {}, jsonEncode({'type':'edit','title':'Edit','path':target,'at':'2026-12-23T12:15:00'})),
      note('Areas/Test.md', {'created':'2026-12-23'}),
    ]);
    expect(events.firstWhere((e)=>e.type=='care').sourcePath, careJournalPath);
    expect(events.firstWhere((e)=>e.type=='collection').sourcePath, action);
    expect(events.firstWhere((e)=>e.type=='edit').sourcePath, technical);
    expect(events.firstWhere((e)=>e.type=='note').sourcePath, 'Areas/Test.md');
    expect(events.where((e)=>e.type!='note').every((e)=>e.path==target),isTrue);
  });

  test(
    'care journal round trips escaped cells and preserves previous content',
    () {
      const source =
          '# Care\n\n| Дата | Особь | Событие | Результат | Комментарий |\n| --- | --- | --- | --- | --- |\n\nAfter table';
      final out = appendCareJournal(
        source,
        path: 'Areas/Паукообразные/Животные/A.md',
        id: 'TEST-1',
        action: 'Наблюдение',
        at: DateTime(2026, 12, 23, 18, 30),
        result: 'a|b',
        comment: 'line 1\nline 2',
      );
      final events = readCareJournal(out);
      expect(events.single.path, 'Areas/Паукообразные/Животные/A.md');
      expect(events.single.detail, 'a|b · line 1 · line 2');
      expect(events.single.hasTime, true);
      expect(out.endsWith('After table'), true);
    },
  );
  test(
    'history uses explicit dates, not cache timestamps, and excludes archive',
    () {
      final events = lifeHistory([
        note('Areas/Test.md', {'created': '2026-12-22'}),
        note('Areas/Undated.md', {}),
        note('Archive/Old.md', {'created': '2026-12-23'}),
        note('$actionJournalFolder/a.md', {
          'type': 'vault-action',
          'day': '2026-12-20',
          'created': '2026-12-23T12:00:00',
          'target_path': 'Areas/Test.md',
          'target_title': 'Test',
          'action': 'Наблюдение',
        }),
      ]);
      expect(events.length, 2);
      expect(events.every((e) => !e.hasTime), true);
      expect(events.first.date.day, 22);
      expect(events.last.date.day, 20);
    },
  );
  test(
    'music snapshot and separate status override match shared vault schema',
    () {
      final snapshot = doc(
        musicSnapshotPath,
        jsonEncode({
          'version': 1,
          'tracks': [
            [
              't1',
              'Track',
              'Artist',
              'Artist',
              'Album',
              'Genre',
              '2024',
              1,
              1,
              'FLAC',
              120,
              '',
              '',
              'media',
              false,
            ],
          ],
        }),
      );
      final tracks = loadMusicLibrary(
        [snapshot],
        [
          note('$musicFolder/Статусы/t1.md', {
            'type': 'music-status',
            'track_id': 't1',
            'downloaded': false,
          }),
          note('$musicFolder/Треки/t2.md', {
            'type': 'music-track',
            'track_id': 't2',
            'title': 'Second',
            'artist': 'Artist',
            'downloaded': false,
          }),
        ],
      );
      expect(tracks.length, 2);
      expect(tracks.every((t) => !t.downloaded), true);
      expect(tracks.firstWhere((t) => t.id == 't1').duration, 120);
    },
  );
}
