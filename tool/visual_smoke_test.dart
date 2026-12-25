import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:pavel_vault/src/app/pavel_vault_app.dart';
import 'package:pavel_vault/src/app/providers.dart';
import 'package:pavel_vault/src/app/report_controller.dart';
import 'package:pavel_vault/src/app/session_controller.dart';
import 'package:pavel_vault/src/app/settings_controller.dart';
import 'package:pavel_vault/src/app/sync_controller.dart';
import 'package:pavel_vault/src/app/vault_controller.dart';
import 'package:pavel_vault/src/core/cache/storage_models.dart';
import 'package:pavel_vault/src/core/crypto/credential_store.dart';
import 'package:pavel_vault/src/core/crypto/encrypted_object_store.dart';
import 'package:pavel_vault/src/core/vault/life_hub.dart';
import 'package:pavel_vault/src/core/vault/vault_models.dart';
import 'package:pavel_vault/src/features/life_hub/life_log_screen.dart';

class _DemoStore extends EncryptedObjectStore {
  final values=<String,Uint8List>{};
  @override Future<Uint8List?> read(String key) async => values[key];
  @override Future<void> write(String key, Uint8List bytes) async { values[key]=Uint8List.fromList(bytes); }
  @override Future<void> remove(String key) async { values.remove(key); }
}

Future<void> _loadFont(String family, String location) async {
  final file=File(location);
  if (!await file.exists()) return;
  final loader=FontLoader(family)
    ..addFont(file.readAsBytes().then(ByteData.sublistView));
  await loader.load();
}

Future<GlobalKey> _demo(WidgetTester tester, Size size, AppThemePreference theme, AppAccentPreference accent) async {
  tester.view.devicePixelRatio=1;
  tester.view.physicalSize=size;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  final vault=VaultController()..ready=true..store=_DemoStore();
  final now=DateTime.now();
  final ids=['DEMO-01','DEMO-02','DEMO-03'];
  final paths=ids.map((id)=>'Areas/Паукообразные/Животные/$id.md').toList();
  var journal='# Демонстрация\n\n| Дата | Особь | Событие | Результат | Комментарий |\n| --- | --- | --- | --- | --- |\n';
  for (var i=0;i<ids.length;i++) {
    journal=appendCareJournal(journal,path:paths[i],id:ids[i],action:'Наблюдение',
      at:now.subtract(Duration(minutes:(i+1)*7)),comment:'Демонстрационная запись');
  }
  vault.index.rebuild([
    for(var i=0;i<ids.length;i++)
      VaultDocument(path:paths[i],bytes:vault.parser.encode('---\ntype: specimen\nid: ${ids[i]}\nspecies: Демо-вид\n---\n# Демо-особь ${i+1}'),modifiedAt:now),
    VaultDocument(path:careJournalPath,bytes:vault.parser.encode(journal),modifiedAt:now),
  ]);
  final credentials=CredentialStore(),sync=SyncController(vault);
  final settings=SettingsController(credentials,vault)
    ..appTheme=theme..appAccent=accent..motionPreference=MotionPreference.minimal;
  final reports=ReportController(vault);
  final session=SessionController(credentials:credentials,vault:vault,sync:sync,
    settings:settings,reports:reports)..activeProfileId=localWorkspaceId..initialized=true;
  final boundary=GlobalKey();
  await tester.pumpWidget(RepaintBoundary(key:boundary,child:ProviderScope(overrides:[
    vaultControllerProvider.overrideWith((ref)=>vault),
    syncControllerProvider.overrideWith((ref)=>sync),
    settingsControllerProvider.overrideWith((ref)=>settings),
    sessionControllerProvider.overrideWith((ref)=>session),
    reportControllerProvider.overrideWith((ref)=>reports),
  ],child:const PavelVaultApp())));
  await tester.pumpAndSettle();
  expect(find.byType(LifeLogScreen),findsOneWidget);
  return boundary;
}

Future<void> _capture(WidgetTester tester, GlobalKey boundary, String name) async {
  final shadows=debugDisableShadows;
  debugDisableShadows=false;
  final boundaryRender=boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  boundaryRender.markNeedsPaint();
  await tester.pumpAndSettle();
  expect(tester.takeException(),isNull);
  try { await tester.runAsync(() async {
    final render=boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image=await render.toImage(pixelRatio:1);
    final bytes=await image.toByteData(format:ui.ImageByteFormat.png);
    final dir=Directory('build/visual-smoke');
    await dir.create(recursive:true);
    await File('${dir.path}/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
    image.dispose();
  }); } finally { debugDisableShadows=shadows; }
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('ru');
    await _loadFont('Roboto','/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf');
    await _loadFont('monospace','/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf');
    final icons=FontLoader('MaterialIcons')..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await icons.load();
  });
  testWidgets('synthetic mobile layout and capture sheet', (tester) async {
    final boundary=await _demo(tester,const Size(420,860),AppThemePreference.dark,AppAccentPreference.typewriter);
    final collapse=find.byTooltip('Свернуть фильтры');
    await tester.ensureVisible(collapse);
    await tester.tap(collapse);
    await _capture(tester,boundary,'01-mobile-typewriter-log');
    await tester.tap(find.text('Запись'));
    await _capture(tester,boundary,'02-mobile-capture-menu');
  });
  testWidgets('synthetic desktop light layout', (tester) async {
    final boundary=await _demo(tester,const Size(1240,860),AppThemePreference.light,AppAccentPreference.typewriter);
    await _capture(tester,boundary,'03-desktop-typewriter-log');
  });
  testWidgets('synthetic Fold cover width', (tester) async {
    final boundary=await _demo(tester,const Size(240,720),AppThemePreference.dark,AppAccentPreference.original);
    final collapse=find.byTooltip('Свернуть фильтры');
    await tester.ensureVisible(collapse);
    await tester.tap(collapse);
    await tester.pumpAndSettle();
    await tester.drag(find.byType(CustomScrollView),const Offset(0,800));
    await _capture(tester,boundary,'04-cover-compact-log');
    await tester.tap(find.byTooltip('Действия журнала'));
    await _capture(tester,boundary,'05-cover-actions-menu');
    await tester.tap(find.text('Компактный журнал'));
    await tester.pumpAndSettle();
    await _capture(tester,boundary,'06-cover-compact-density');
  });
}
