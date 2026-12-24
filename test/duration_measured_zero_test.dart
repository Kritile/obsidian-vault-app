import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/shared/duration_input_field.dart';

void main(){
  testWidgets('measured zero duration is distinct from clearing optional duration',(tester)async{
    final controller=TextEditingController();
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:DurationInputField(
      controller:controller,label:'Сон',unit:DurationValueUnit.hours))));
    await tester.tap(find.byType(TextFormField));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Готово'));
    await tester.pumpAndSettle();
    final zero=controller.text;
    expect(zero,'0');
    expect(find.text('0 ч 0 мин'),findsOneWidget);
    await tester.tap(find.byType(TextFormField));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Очистить'));
    await tester.pumpAndSettle();
    expect(controller.text,isEmpty);
    expect(tester.takeException(),isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });
}
