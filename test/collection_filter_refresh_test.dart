import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/app/providers.dart';
import 'package:pavel_vault/src/app/vault_controller.dart';
import 'package:pavel_vault/src/core/vault/life_hub.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';
import 'package:pavel_vault/src/features/life_hub/collections_hub_screen.dart';

class _Vault extends VaultController{
  void replace(List<VaultDocument> docs){index.rebuild(docs);notifyListeners();}
}
VaultDocument _book(String status)=>VaultDocument(
  path:'Areas/Книги/Test.md',modifiedAt:DateTime(2026,12,24),
  bytes:Uint8List.fromList(utf8.encode('---\nstatus: $status\n---\n# Test book\n')));
void main(){
  testWidgets('a collection group removed by refresh resets visible and actual filter',(tester)async{
    final vault=_Vault()..replace([_book('reading')]);
    await tester.pumpWidget(ProviderScope(overrides:[
      vaultControllerProvider.overrideWith((ref)=>vault),
    ],child:MaterialApp(home:LifeSectionScreen(section:lifeSections.firstWhere((s)=>s.key=='books')))));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButton<String>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('reading').last);
    await tester.pumpAndSettle();
    expect(find.text('Test book'),findsOneWidget);
    vault.replace([_book('read')]);
    await tester.pumpAndSettle();
    expect(find.text('Test book'),findsOneWidget);
    expect(find.text('Нет записей по фильтру'),findsNothing);
    expect(tester.takeException(),isNull);
  });
}
