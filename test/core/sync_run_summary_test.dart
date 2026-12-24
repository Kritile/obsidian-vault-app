import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/core/sync/sync_run_summary.dart';
import 'package:pavel_vault/src/core/sync/webdav_client.dart';

void main(){
  final now=DateTime.utc(2026,12,24,8);
  test('403 guidance distinguishes root from listing, and never guesses a successful connection',(){
    SyncRunSummary failed(int status,{String? depth,String method='PROPFIND'})=>SyncRunSummary(
      startedAt:now,elapsed:Duration.zero,outcome:SyncRunOutcome.failed,errorKind:SyncFailureKind.http,
      httpStatus:status,method:method,depth:depth);
    expect(failed(403,depth:'0').suggestion,contains('корневой папки'));
    expect(failed(403,depth:'1').suggestion,contains('списка файлов'));
    expect(failed(403,depth:'0').suggestion,isNot(failed(403,depth:'1').suggestion));
    expect(failed(302).suggestion,contains('конечный HTTPS'));
    expect(failed(401).suggestion,contains('пароль приложения'));
    expect(failed(429).suggestion,contains('позже'));
    final certificate=SyncRunSummary(startedAt:now,elapsed:Duration.zero,outcome:SyncRunOutcome.failed,errorKind:SyncFailureKind.certificate);
    expect(certificate.suggestion,contains('сертификат'));
    expect(certificate.suggestion,isNot(contains('отключите')));
    expect(SyncRunSummary(startedAt:now,elapsed:Duration.zero,outcome:SyncRunOutcome.completed).suggestion,isNull);
    expect(failed(403,depth:'0').safeText,isNot(contains('корневой папки')));
  });
  test('diagnostic copy contains only safe status, method and depth, never path or credentials',(){
    final request=RequestOptions(path:'https://private-host.invalid/private-vault?token=TOKEN_SECRET',
      method:'PROPFIND',headers:{'Depth':'1','Authorization':'Basic AUTH_SECRET'});
    final error=DioException(requestOptions:request,type:DioExceptionType.badResponse,
      response:Response(requestOptions:request,statusCode:403,data:'PRIVATE_NOTE'));
    final summary=SyncRunSummary.failure(now,const Duration(milliseconds:1200),error);
    expect(summary.httpStatus,403);
    expect(summary.method,'PROPFIND');expect(summary.depth,'1');
    expect(summary.safeText,contains('HTTP 403'));
    expect(summary.safeText,contains('PROPFIND'));
    for(final value in ['private-host','private-vault','TOKEN_SECRET','AUTH_SECRET','PRIVATE_NOTE','Authorization']){
      expect(summary.safeText,isNot(contains(value)));
    }
  });
  test('directory diagnostic strips entire raw WebDAV message except verified error tuple',(){
    const error=WebDavDirectoryReadException('HTTP 403 · PROPFIND · Depth: 0 · HTML\nhttps://secret-host/private\nSECRET_DETAIL');
    final summary=SyncRunSummary.failure(now,const Duration(seconds:1),error);
    expect(summary.httpStatus,403);expect(summary.depth,'0');
    expect(summary.safeText,isNot(contains('secret-host')));
    expect(summary.safeText,isNot(contains('SECRET_DETAIL')));
  });
  test('unrecognized exception text is not copied into diagnostic export',(){
    final summary=SyncRunSummary.failure(now,const Duration(milliseconds:10),StateError('PRIVATE_FILE'));
    expect(summary.safeText,isNot(contains('PRIVATE_FILE')));
  });
}
