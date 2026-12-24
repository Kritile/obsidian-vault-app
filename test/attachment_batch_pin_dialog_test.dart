import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';
import 'package:pavel_vault/src/features/vault/attachment_batch_pin_dialog.dart';

void main(){
  testWidgets('240px selection requires explicit files and shows known/unknown offline volume',(tester)async{
    await tester.binding.setSurfaceSize(const Size(240,800));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    Set<String>? selected;
    const catalogue=[
      VaultFileMetadata(path:'Assets/a.pdf',contentHash:null,size:1024*1024,remoteOnly:true),
      VaultFileMetadata(path:'Assets/b.jpg',contentHash:null,size:null,remoteOnly:true),
      VaultFileMetadata(path:'Assets/local.png',contentHash:'local',size:128),
      VaultFileMetadata(path:'Notes/skip.md',contentHash:null,size:100,remoteOnly:true),
    ];
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:Builder(builder:(context)=>TextButton(
      onPressed:()async{selected=await showDialog<Set<String>>(context:context,builder:(_)=>const AttachmentBatchPinDialog(catalogue:catalogue));},
      child:const Text('Выбор'))))));
    await tester.tap(find.text('Выбор'));await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton,'Закрепить (0)')).onPressed,isNull);
    await tester.tap(find.text('Выбрать все'));await tester.pumpAndSettle();
    expect(find.text('Известный объём: 1.0 МБ'),findsOneWidget);
    expect(find.text('Без размера: 1'),findsOneWidget);
    expect(find.text('Выбрано облачных: 2 · офлайн: 1'),findsOneWidget);
    expect(find.text('Notes/skip.md'),findsNothing);
    await tester.tap(find.text('Закрепить (3)'));await tester.pumpAndSettle();
    expect(selected,{'Assets/a.pdf','Assets/b.jpg','Assets/local.png'});
    expect(tester.takeException(),isNull);
  });
}
