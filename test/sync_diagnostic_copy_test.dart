import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/core/sync/sync_run_summary.dart';
import 'package:pavel_vault/src/core/sync/webdav_client.dart';
import 'package:pavel_vault/src/shared/sync_diagnostic_copy.dart';
void main(){
  testWidgets('diagnostic copy sends only sanitized fields to clipboard',(tester)async{
    String? copied;
    final binding=TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    binding.setMockMethodCallHandler(SystemChannels.platform,(call)async{
      if(call.method=='Clipboard.setData')copied=(call.arguments as Map)['text'] as String?;
      return null;
    });
    addTearDown(()=>binding.setMockMethodCallHandler(SystemChannels.platform,null));
    final summary=SyncRunSummary.failure(DateTime.utc(2026,12,24),const Duration(milliseconds:500),
      const WebDavDirectoryReadException('HTTP 403 · PROPFIND · Depth: 1 · HTML\nhttps://SECRET_HOST/vault\nSECRET_DETAIL'));
    await tester.binding.setSurfaceSize(const Size(240,800));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:SyncDiagnosticCopy(summary:summary))));
    expect(find.textContaining('списка файлов'),findsOneWidget);
    await tester.tap(find.text('Скопировать безопасную диагностику'));await tester.pumpAndSettle();
    expect(copied,contains('Vellum'));
    expect(copied,contains('сборка разработки'));
    expect(copied,contains('HTTP 403'));
    expect(copied,contains('Depth: 1'));
    expect(copied,isNot(contains('SECRET_HOST')));
    expect(copied,isNot(contains('SECRET_DETAIL')));
    expect(tester.takeException(),isNull);
  });
}
