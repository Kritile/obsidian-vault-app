import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/core/watch/watch_bridge_server.dart';
import 'package:pavel_vault/src/features/watch/watch_bridge_screen.dart';

void main(){
  testWidgets('watch diagnostics distinguish no requests, authentication and local acknowledgement on narrow screen',(tester)async{
    await tester.binding.setSurfaceSize(const Size(240,650));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    Future<void> render(WatchBridgeDiagnostics data) async {
      await tester.pumpWidget(MaterialApp(home:Scaffold(body:WatchDiagnosticsCard(data:data))));
      await tester.pumpAndSettle();
    }
    await render(const WatchBridgeDiagnostics());
    expect(find.text('Запросов пока нет'),findsOneWidget);
    expect(find.textContaining('HTTP'),findsNothing);
    await render(WatchBridgeDiagnostics(requests:1,lastStatus:401,lastResponseAt:DateTime.utc(2026,12,24,7)));
    expect(find.textContaining('HTTP 401'),findsOneWidget);
    expect(find.textContaining('Проверьте ключ'),findsOneWidget);
    await render(WatchBridgeDiagnostics(requests:2,lastStatus:200,lastResponseAt:DateTime.utc(2026,12,24,7,1),lastAcknowledged:2,lastErrors:1));
    expect(find.textContaining('Подтверждено: 2'),findsOneWidget);
    expect(find.textContaining('Ошибок: 1'),findsOneWidget);
    expect(find.textContaining('WebDAV выполняется отдельно'),findsOneWidget);
    expect(tester.takeException(),isNull);
  });
}
