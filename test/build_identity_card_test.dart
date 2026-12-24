import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/core/build_identity.dart';
import 'package:pavel_vault/src/shared/build_identity_card.dart';

void main(){
  testWidgets('build identity fits 240px and copies only public release metadata',(tester)async{
    String? copied;
    final messenger=tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform,(call)async{
      if(call.method=='Clipboard.setData')copied=(call.arguments as Map)['text'] as String?;
      return null;
    });
    addTearDown(()=>messenger.setMockMethodCallHandler(SystemChannels.platform,null));
    await tester.binding.setSurfaceSize(const Size(240,800));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    final identity=BuildIdentity(tag:'v0.15.0-preview',source:List.filled(40,'a').join());
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:BuildIdentityCard(identity:identity))));
    await tester.pumpAndSettle();
    expect(find.text('Vellum v0.15.0-preview'),findsOneWidget);
    await tester.tap(find.text('Копировать сведения о сборке'));await tester.pumpAndSettle();
    expect(copied,identity.safeText);
    await tester.tap(find.text('Копировать ссылку на релизы'));await tester.pumpAndSettle();
    expect(copied,BuildIdentity.releasesUrl);
    expect(tester.takeException(),isNull);
  });
}
