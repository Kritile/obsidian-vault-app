import 'dart:io';
import 'dart:async';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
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
import 'package:pavel_vault/src/features/projects/project_workspace_screen.dart';
import 'package:pavel_vault/src/features/tasks/tasks_screen.dart';
import 'package:pavel_vault/src/features/daily/daily_screen.dart';
import 'package:pavel_vault/src/features/life_hub/care_schedule_screen.dart';
import 'package:pavel_vault/src/core/vault/care_check_plan.dart';
import 'package:pavel_vault/src/features/life_hub/film_watch_screen.dart';
import 'package:pavel_vault/src/features/life_hub/music_library_screen.dart';
import 'package:pavel_vault/src/features/vault/note_screen.dart';
import 'package:pavel_vault/src/features/vault/vault_browser_screen.dart';
import 'package:pavel_vault/src/core/markdown/obsidian_parser.dart';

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
  VaultDocument fake(String path,String source)=>VaultDocument(
    path:path,bytes:vault.parser.encode(source),modifiedAt:now);
  final plan=CareCheckPlan(section:'arachnids',targetPath:paths.first,action:'Корм предложен',
    intervalDays:7,firstCheck:lifeDay(now.subtract(const Duration(days:2))));
  final project='Projects/Демонстрация';
  vault.index.rebuild([
    fake(await carePlanPath(plan),serializeCareCheckPlan(plan)),
    fake('Daily/${DateFormat('dd MMMM yyyy','en').format(now)}.md',
      '---\ncreated: ${lifeDay(now)}\nstep: 6400\nsleep: 7.5\ncalories: 1800\n---\n# Демо-день\n\n### Что было сделано\n\n- Пример работы - 2ч - #Демо\n\n### Что нужно сделать завтра\n\n- [ ] Проверить проект\n- [ ] Обновить заметку\n\n### Тренировки\n'),
    fake('$project/_Project.md',lifeMarkdown({'type':'project','project':'Демонстрация','status':'active'},'Демонстрация')),
    fake('$project/Task1.md',lifeMarkdown({'type':'task','project':'Демонстрация','status':'todo','complete':false,'priority':'high'},'Подготовить черновик')),
    fake('$project/Task2.md',lifeMarkdown({'type':'task','project':'Демонстрация','status':'done','complete':true},'Собрать материалы')),
    fake('$project/Material.md',lifeMarkdown({'type':'project-note','project':'Демонстрация','note_type':'general'},'Демо-спецификация')),
    fake('Areas/Фильмы/Queue.md',lifeMarkdown({'title':'Демо-фильм 1','status':'planned','year':'2026'},'Демо-фильм 1')),
    fake('Areas/Фильмы/History.md',lifeMarkdown({'title':'Демо-фильм 2','status':'watched','date_watched':lifeDay(now.subtract(const Duration(days:3)))},'Демо-фильм 2')),
    fake('$musicFolder/Треки/demo.md',lifeMarkdown({'type':'music-track','track_id':'demo','title':'Демо-трек','artist':'Демо-исполнитель','album':'Демо-альбом','downloaded':true},'Демо-трек')),
    fake('Templates/Demo.md','## Задачи\n- [ ] Проверить\nДата: {{date}}'),
    fake('Notes/Демо-теги.md','---\ntags: [проект, проект/код]\n---\n# Демо-теги'),
    fake('Notes/Демо-заметка.md','---\ntags: [проект/дизайн]\n---\n# Демо-заметка'),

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

Future<void> _openDemo(WidgetTester tester,Widget child)async{
  final nav=tester.state<NavigatorState>(find.byType(Navigator).first);
  unawaited(nav.push<void>(MaterialPageRoute(builder:(_)=>child)));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('ru');
    await _loadFont('Roboto','/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf');
    await _loadFont('monospace','/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf');
    final icons=FontLoader('MaterialIcons')..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await icons.load();
  });
  testWidgets('synthetic short Fold task filters and result retain scroll access', (tester) async {
    final boundary=await _demo(tester,const Size(240,800),AppThemePreference.dark,AppAccentPreference.typewriter);
    await _openDemo(tester,const Scaffold(body:TasksScreen()));
    final all=find.widgetWithText(ChoiceChip,'Все');
    for(var i=0;i<5&&all.hitTestable().evaluate().isEmpty;i++){
      await tester.drag(find.byType(ListView).first,const Offset(-180,0));await tester.pumpAndSettle();
    }
    await tester.tap(all.hitTestable());await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Поиск задач'));await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField),'Подготовить');await tester.pumpAndSettle();
    tester.view.physicalSize=const Size(240,420);await tester.pumpAndSettle();
    expect(find.text('Подготовить'),findsOneWidget);
    await _capture(tester,boundary,'21-short-task-search');
    final task=find.widgetWithText(ListTile,'Подготовить черновик');
    final list=find.byType(CustomScrollView).first;
    for(var i=0;i<5&&task.hitTestable().evaluate().isEmpty;i++){
      await tester.drag(list,const Offset(0,-150));await tester.pumpAndSettle();
    }
    expect(task.hitTestable(),findsOneWidget);
    await _capture(tester,boundary,'22-short-task-result');
  });
  testWidgets('synthetic exact project facet in task list', (tester) async {
    final boundary=await _demo(tester,const Size(420,860),AppThemePreference.dark,AppAccentPreference.typewriter);
    await _openDemo(tester,const Scaffold(body:TasksScreen()));
    final all=find.widgetWithText(ChoiceChip,'Все');
    for(var i=0;i<5&&all.hitTestable().evaluate().isEmpty;i++){
      await tester.drag(find.byType(ListView).first,const Offset(-180,0));await tester.pumpAndSettle();
    }
    await tester.tap(all.hitTestable());await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Поиск задач'));await tester.pumpAndSettle();
    final project=find.byKey(const ValueKey('task-project:Демонстрация'));
    await tester.ensureVisible(project);await tester.tap(project);await tester.pumpAndSettle();
    await _capture(tester,boundary,'20-task-project-facet');
  });
  testWidgets('synthetic project workspace on Fold', (tester) async {
    final boundary=await _demo(tester,const Size(240,800),AppThemePreference.dark,AppAccentPreference.typewriter);
    await _openDemo(tester,const ProjectWorkspaceScreen(path:'Projects/Демонстрация/_Project.md'));
    expect(find.text('Рабочее пространство проекта'),findsOneWidget);
    await _capture(tester,boundary,'07-folder-project-workspace');
  });
  testWidgets('synthetic daily metrics and plan on mobile', (tester) async {
    final boundary=await _demo(tester,const Size(420,860),AppThemePreference.dark,AppAccentPreference.typewriter);
    await _openDemo(tester,const Scaffold(body:DailyScreen()));
    expect(find.text('Показатели дня'),findsOneWidget);
    await _capture(tester,boundary,'08-daily-metrics');
    final edit=find.byTooltip('Изменить показатели');
    await tester.ensureVisible(edit);await tester.tap(edit);
    await _capture(tester,boundary,'09-daily-metrics-form');
    await tester.tap(find.text('Отмена'));await tester.pumpAndSettle();
    final tomorrow=find.byWidgetPredicate((w)=>w is IconButton&&w.tooltip=='Изменить планы на завтра');
    for(var i=0;i<6&&tomorrow.hitTestable().evaluate().isEmpty;i++){
      await tester.drag(find.byType(ListView),const Offset(0,-260));await tester.pumpAndSettle();
    }
    await tester.tap(tomorrow.hitTestable());
    await _capture(tester,boundary,'14-tomorrow-plan');
    await tester.tap(find.text('Отмена'));await tester.pumpAndSettle();
    final task=find.widgetWithText(CheckboxListTile,'Проверить проект');
    await tester.ensureVisible(task);await tester.pumpAndSettle();
    await _capture(tester,boundary,'19-daily-plan-checklist');
  });
  testWidgets('synthetic factual film queue and history', (tester) async {
    final boundary=await _demo(tester,const Size(420,860),AppThemePreference.light,AppAccentPreference.typewriter);
    await _openDemo(tester,const FilmWatchScreen());
    expect(find.text('К просмотру: 1'),findsOneWidget);
    await _capture(tester,boundary,'10-films-queue');
    await tester.tap(find.text('История'));
    await _capture(tester,boundary,'11-films-history');
  });
  testWidgets('synthetic care schedule on Fold', (tester) async {
    final boundary=await _demo(tester,const Size(240,800),AppThemePreference.dark,AppAccentPreference.typewriter);
    await _openDemo(tester,const CareScheduleScreen());
    await _capture(tester,boundary,'12-care-schedule');
  });
  testWidgets('synthetic music duplicate form', (tester) async {
    final boundary=await _demo(tester,const Size(420,860),AppThemePreference.dark,AppAccentPreference.typewriter);
    await _openDemo(tester,const MusicLibraryScreen());
    await tester.tap(find.byTooltip('Добавить трек'));await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField,'Название'),'Демо-трек');
    await tester.enterText(find.widgetWithText(TextFormField,'Исполнитель'),'Демо-исполнитель');
    await _capture(tester,boundary,'13-music-match');
  });
  testWidgets('synthetic vault tag scope', (tester) async {
    final boundary=await _demo(tester,const Size(420,860),AppThemePreference.dark,AppAccentPreference.typewriter);
    await _openDemo(tester,const Scaffold(body:VaultBrowserScreen()));
    await tester.tap(find.byTooltip('Теги'));await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField,'Найти тег'),'проект');await tester.pumpAndSettle();
    await _capture(tester,boundary,'16-vault-tag-picker');
    await tester.tap(find.text('Включать вложенные теги'));await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile,'#проект'));await tester.pumpAndSettle();
    await _capture(tester,boundary,'17-vault-tag-results');
  });
  testWidgets('synthetic manual track metadata editor', (tester) async {
    final boundary=await _demo(tester,const Size(420,860),AppThemePreference.dark,AppAccentPreference.typewriter);
    await _openDemo(tester,const MusicLibraryScreen());
    await tester.ensureVisible(find.text('Демо-трек'));
    await tester.tap(find.text('Демо-трек'));await tester.pumpAndSettle();
    await tester.tap(find.text('Изменить метаданные'));
    await _capture(tester,boundary,'18-music-metadata-edit');
  });
  testWidgets('synthetic literal note search on Fold', (tester) async {
    final boundary=await _demo(tester,const Size(240,800),AppThemePreference.dark,AppAccentPreference.typewriter);
    final parser=ObsidianParser();
    final long=List.generate(25,(index)=>'Демонстрационная строка $index').join('\n\n');
    final note=parser.parse(VaultDocument(path:'Notes/DemoSearch.md',
      bytes:parser.encode('# Демонстрация\n\nМаркер\n\n$long\n\nМаркер — конец.'),modifiedAt:DateTime.now()));
    await _openDemo(tester,NoteScreen(note:note));
    await tester.tap(find.byTooltip('Действия заметки'));await tester.pumpAndSettle();
    await tester.tap(find.text('Найти в заметке'));await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField,'Найти'),'маркер');await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Следующее совпадение'));await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Следующее совпадение'));
    await _capture(tester,boundary,'15-note-literal-find');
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
