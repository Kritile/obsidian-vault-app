import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/core/sync/sync_history_codec.dart';
import 'package:pavel_vault/src/core/sync/sync_run_summary.dart';
import 'package:pavel_vault/src/core/vault/vault_repository.dart';

void main(){
  SyncRunSummary row(int i)=>SyncRunSummary(startedAt:DateTime.utc(2026,12,24,0,i),
    elapsed:const Duration(milliseconds:123),outcome:SyncRunOutcome.failed,errorKind:SyncFailureKind.http,
    httpStatus:403,method:'PROPFIND',depth:'1');

  test('safe history is bounded, internal and retained across cache refresh',(){
    expect(isInternalVaultStoreKey(safeSyncHistoryKey),isTrue);
    expect(isLocalVaultPreferenceKey(safeSyncHistoryKey),isTrue);
    final rows=List.generate(20,row).reversed.toList();
    final roundTrip=SyncHistoryCodec.decode(SyncHistoryCodec.encode(rows));
    expect(roundTrip,hasLength(12));
    expect(roundTrip.first.startedAt,rows.first.startedAt);
    expect(roundTrip.first.safeText,contains('HTTP 403 · PROPFIND · Depth: 1'));
  });

  test('arbitrary method or depth can never be stored or decoded as private text',(){
    final unsafe=SyncRunSummary(startedAt:DateTime.utc(2026),elapsed:Duration.zero,
      outcome:SyncRunOutcome.failed,method:'private-token',depth:'private-password',httpStatus:900);
    final bytes=SyncHistoryCodec.encode([unsafe]);
    expect(utf8.decode(bytes),isNot(contains('private-')));
    final restored=SyncHistoryCodec.decode(bytes).single;
    expect(restored.method,isNull);expect(restored.depth,isNull);expect(restored.httpStatus,isNull);
    expect(SyncHistoryCodec.decode(Uint8List.fromList(utf8.encode('not json'))),isEmpty);
    expect(SyncHistoryCodec.decode(Uint8List(32769)),isEmpty);
  });
}
