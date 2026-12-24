import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/app/providers.dart';
import 'package:pavel_vault/src/app/vault_controller.dart';
import 'package:pavel_vault/src/features/daily/training_form_screen.dart';
import 'package:pavel_vault/src/shared/duration_input_field.dart';

void main(){
  testWidgets('duration picker owns its controllers during reverse route animation at 240px',(tester)async{
    final controller=TextEditingController();
    addTearDown(controller.dispose);
    await tester.binding.setSurfaceSize(const Size(240,800));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:DurationInputField(controller:controller,
      label:'Длительность',unit:DurationValueUnit.minutes,required:true))));
    await tester.tap(find.byType(TextFormField));await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField,'Минуты'),'12');
    await tester.enterText(find.widgetWithText(TextFormField,'Секунды'),'30');
    await tester.tap(find.text('Готово'));await tester.pumpAndSettle();
    expect(double.parse(controller.text),12.5);
    expect(find.text('12 мин 30 сек'),findsOneWidget);
    expect(tester.takeException(),isNull);
    await tester.pumpWidget(const SizedBox());await tester.pump();
  });
  testWidgets('training form fits 240px and validates required duration before storage access',(tester)async{
    await tester.binding.setSurfaceSize(const Size(240,800));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(ProviderScope(overrides:[
      vaultControllerProvider.overrideWith((ref)=>VaultController()),
    ],child:MaterialApp(home:TrainingFormScreen(date:DateTime(2026,12,24)))));
    await tester.pumpAndSettle();
    expect(tester.takeException(),isNull);
    final save=find.widgetWithText(FilledButton,'Сохранить тренировку');
    await tester.ensureVisible(save);await tester.pumpAndSettle();
    await tester.tap(save);await tester.pumpAndSettle();
    final duration=find.text('Укажите длительность');
    await tester.ensureVisible(duration);await tester.pumpAndSettle();
    expect(duration,findsOneWidget);
    final durationField=find.byKey(const ValueKey('bike-duration'));
    await tester.ensureVisible(durationField);await tester.pumpAndSettle();
    await tester.tap(durationField);await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField,'Минуты'),'20');
    await tester.enterText(find.widgetWithText(TextFormField,'Секунды'),'0');
    await tester.tap(find.text('Готово'));await tester.pumpAndSettle();
    final distance=find.byKey(const ValueKey('bike-distance'));
    await tester.ensureVisible(distance);await tester.pumpAndSettle();
    await tester.enterText(distance,'NaN');
    await tester.ensureVisible(save);await tester.pumpAndSettle();
    await tester.tap(save);await tester.pumpAndSettle();
    expect(find.text('Требуется конечное число'),findsOneWidget);
    expect(tester.takeException(),isNull);
    await tester.pumpWidget(const SizedBox());await tester.pump();

  });
}
