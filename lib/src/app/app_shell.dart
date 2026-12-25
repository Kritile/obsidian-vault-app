import 'dart:async';

import '../features/life_hub/life_log_screen.dart';
import '../features/life_hub/collections_hub_screen.dart';
import '../features/life_analytics/life_analytics_screen.dart';
import '../features/watch/watch_bridge_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/vault/workspace_navigation.dart';
import '../core/vault/workspace_recent_history.dart';
import '../features/command_center/command_palette.dart';
import '../features/command_center/vault_diagnostics_screen.dart';
import '../features/daily/daily_screen.dart';
import '../features/daily/create_daily_note_screen.dart';
import '../features/daily/training_form_screen.dart';
import '../features/life_hub/music_library_screen.dart';
import '../features/projects/project_forms.dart';
import '../features/dashboard/dashboard_screen.dart';
import '../features/projects/projects_screen.dart';
import '../features/quick_capture/capture_bridge.dart';
import '../features/quick_capture/capture_routes.dart';
import '../features/reports/reports_screen.dart';
import '../features/sync/sync_screen.dart';
import '../features/settings/settings_screen.dart';
import '../features/tasks/tasks_screen.dart';
import '../features/vault/note_screen.dart';
import '../features/vault/vault_browser_screen.dart';
import '../shared/app_motion.dart';
import 'providers.dart';
import 'task_controller.dart';

class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key});
  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell>
    with WidgetsBindingObserver {
  var _screenIndex = 0;
  var _openingNotification = false;
  var _openingCapture = false;
  final _captureBridge = QuickCaptureBridge();
  late final TaskController _taskController;
  static const _destinations = <NavigationDestination>[
    NavigationDestination(
      icon: Icon(Icons.timeline_outlined),
      selectedIcon: Icon(Icons.timeline),
      label: 'Лог',
    ),
    NavigationDestination(
      icon: Icon(Icons.folder_outlined),
      selectedIcon: Icon(Icons.folder),
      label: 'Vault',
    ),
    NavigationDestination(
      icon: Icon(Icons.today_outlined),
      selectedIcon: Icon(Icons.today),
      label: 'День',
    ),
    NavigationDestination(
      icon: Icon(Icons.task_alt_outlined),
      selectedIcon: Icon(Icons.task_alt),
      label: 'Задачи',
    ),
    NavigationDestination(
      icon: Icon(Icons.work_outline),
      selectedIcon: Icon(Icons.work),
      label: 'Проекты',
    ),
    NavigationDestination(
      icon: Icon(Icons.insights_outlined),
      selectedIcon: Icon(Icons.insights),
      label: 'Отчёты',
    ),
    NavigationDestination(
      icon: Icon(Icons.sync_outlined),
      selectedIcon: Icon(Icons.sync),
      label: 'Sync',
    ),
    NavigationDestination(
      icon: Icon(Icons.settings_outlined),
      selectedIcon: Icon(Icons.settings),
      label: 'Настройки',
    ),
    NavigationDestination(
      icon: Icon(Icons.space_dashboard_outlined),
      selectedIcon: Icon(Icons.space_dashboard),
      label: 'Обзор',
    ),
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _taskController = ref.read(taskControllerProvider)
      ..addListener(_openNotificationTask);
    _captureBridge.listen(_scheduleExternalCapture);
    _scheduleExternalCapture();
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _openNotificationTask(),
    );
  }

  Future<void> _openExternalCapture() async {
    if (!mounted ||
        _openingCapture ||
        _openingNotification ||
        !_captureBridge.available ||
        ref.read(sessionControllerProvider).locked) {
      return;
    }
    _openingCapture = true;
    try {
      while (mounted && !ref.read(sessionControllerProvider).locked) {
        final request = await _captureBridge.peek();
        if (request == null ||
            !mounted ||
            ref.read(sessionControllerProvider).locked) {
          break;
        }
        final handled = await handleCaptureRequest(
          context,
          ref,
          _captureBridge,
          request,
        );
        if (!handled || !await _captureBridge.acknowledge(request.id)) break;
      }
    } finally {
      _openingCapture = false;
      if (mounted) _openNotificationTask();
    }
  }

  void _scheduleExternalCapture() {
    if (!mounted || !_captureBridge.available) return;
    WidgetsBinding.instance.addPostFrameCallback((_) => _openExternalCapture());
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  Future<void> _showQuickActions() async {
    if (_openingCapture || _openingNotification || ref.read(sessionControllerProvider).locked) return;
    _openingCapture = true;
    var commands = false;
    try {
      commands = await showQuickActions(context, ref, _captureBridge);
    } finally {
      _openingCapture = false;
      if (!commands) {
        _scheduleExternalCapture();
        if (mounted) _openNotificationTask();
      }
    }
    if (commands && mounted) await _openCommandCenter();
  }

  Future<void> _openCommandCenter() async {
    if (!mounted || _openingCapture || _openingNotification) return;
    final vault = ref.read(vaultControllerProvider);
    final session = ref.read(sessionControllerProvider);
    if (!vault.ready || session.locked) return;
    final store = vault.store;
    final profileId = session.activeProfileId;
    bool available() => mounted && vault.ready && identical(vault.store, store) &&
        !session.locked && session.activeProfileId == profileId;
    _openingCapture = true;
    try {
      final WorkspacePins pins;
      try {
        pins = WorkspacePins.decode(await store.read(workspacePinsKey));
      } catch (_) {
        return;
      }
      final history=WorkspaceRecentHistory(store);
      List<String> recentPaths=const [];
      try {recentPaths=(await history.read()).paths;}catch(_){/* local history must not block search */}
      if (!available() || !mounted) return;
      final navigation = WorkspaceNavigation(vault.index.notes, vault.index.documents);
      final result = await showCommandPalette(
        context, navigation: navigation, pins: pins,recentPaths:recentPaths,
        onClearRecents:()async{
          if(!available())return false;
          try{await history.clear(current:available);return available();}catch(_){return false;}
        },
        onPinsChanged: (next) async {
          if (!available()) return false;
          try {
            await store.write(workspacePinsKey, next.encode());
            return available();
          } catch (_) {
            return false;
          }
        },
      );
      if (!available() || !mounted || result == null) return;
      final path = result.notePath;
      if (path != null) {
        final note = vault.index.byPath(path);
        if (note != null) {
          await _openWorkspaceRoute(NoteScreen(note: note));
        }
        return;
      }
      switch (result.command) {
        case WorkspaceCommand.note:
          await showQuickNote(context);
        case WorkspaceCommand.task:
          final projects = vault.index.projects
              .map((note) => note.frontmatter['project']?.toString() ?? note.title)
              .toList(growable: false);
          await _openWorkspaceRoute(CreateTaskScreen(projects: projects));
        case WorkspaceCommand.daily:
          await _openWorkspaceRoute(CreateDailyNoteScreen(date: DateTime.now()));
        case WorkspaceCommand.training:
          await _openWorkspaceRoute(TrainingFormScreen(date: DateTime.now()));
        case WorkspaceCommand.collections:
          await _openWorkspaceRoute(const CollectionsHubScreen());
        case WorkspaceCommand.lifeLog:
          _selectScreen(0);
        case WorkspaceCommand.analytics:
          await _openWorkspaceRoute(const LifeAnalyticsScreen());
        case WorkspaceCommand.music:
          await _openWorkspaceRoute(const MusicLibraryScreen());
        case WorkspaceCommand.watch:
          await _openWorkspaceRoute(const WatchBridgeScreen());
        case WorkspaceCommand.scan:
          await openQrScanner(context, ref, _captureBridge);
        case WorkspaceCommand.sync:
          _selectScreen(6);
        case WorkspaceCommand.diagnostics:
          await _openWorkspaceRoute(const VaultDiagnosticsScreen());
        case WorkspaceCommand.settings:
          _selectScreen(7);
        case null:
          break;
      }
    } finally {
      _openingCapture = false;
      _scheduleExternalCapture();
      if (mounted) _openNotificationTask();
    }
  }

  bool _keyboardAvailable(){
    if(!mounted||_openingCapture||_openingNotification||
        ModalRoute.of(context)?.isCurrent!=true){return false;}
    final session=ref.read(sessionControllerProvider);
    return !session.locked&&!session.busy;
  }

  void _keyboardNavigate(int screen){
    if(_keyboardAvailable())_selectScreen(screen);
  }

  Future<void> _keyboardQuickNote()async{
    if(!_keyboardAvailable()||!ref.read(vaultControllerProvider).ready)return;
    _openingCapture=true;
    try{
      await showQuickNote(context);
    }finally{
      _openingCapture=false;
      _scheduleExternalCapture();
      if(mounted)_openNotificationTask();
    }
  }

  Future<void> _keyboardHelp()async{
    if(!_keyboardAvailable())return;
    _openingCapture=true;
    try{
      await showDialog<void>(
        context:context,
        builder:(context)=>AlertDialog(
          title:const Text('Горячие клавиши'),
          content:SizedBox(width:420,child:SingleChildScrollView(child:Column(
            mainAxisSize:MainAxisSize.min,children:[
              for(final entry in const [
                ('Ctrl / Cmd + K','Командный центр'),
                ('Ctrl / Cmd + Shift + N','Быстрая заметка'),
                ('Alt + 1','Лог жизни'),('Alt + 2','Обзор'),
                ('Alt + 3','Коллекции'),('Alt + 4','День'),
                ('Alt + 5','Задачи'),('Alt + 6','Проекты'),
                ('Ctrl + /','Эта справка'),
              ])ListTile(dense:true,contentPadding:EdgeInsets.zero,
                title:Text(entry.$2),subtitle:Text(entry.$1,style:const TextStyle(fontFamily:'monospace'))),
              const Text('Переходы работают на основном экране; открытые формы и редакторы не закрываются горячими клавишами.'),
            ],
          ))),
          actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Закрыть'))],
        ),
      );
    }finally{
      _openingCapture=false;
      _scheduleExternalCapture();
      if(mounted)_openNotificationTask();
    }
  }

  Future<void> _openWorkspaceRoute(Widget screen) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));
  }

  @override
  void dispose() {
    _captureBridge.listen(null);
    WidgetsBinding.instance.removeObserver(this);
    _taskController.removeListener(_openNotificationTask);
    super.dispose();
  }

  void _openNotificationTask() {
    if (_openingNotification || _openingCapture || !mounted || ref.read(sessionControllerProvider).locked) return;
    final task = _taskController.takeOpenedTask();
    if (task == null) return;
    _openingNotification = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      await Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (_) => NoteScreen(note: task.note)));
      _openingNotification = false;
      _scheduleExternalCapture();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      ref.read(sessionControllerProvider).enterBackground();
    } else if (state == AppLifecycleState.resumed) {
      ref.read(sessionControllerProvider).resume();
      _scheduleExternalCapture();
    }
  }

  void _selectScreen(int index) {
    if (index == _screenIndex) return;

    // Dialogs, popup menus, bottom sheets and pushed note pages all use the
    // root navigator. Close them before changing a tab so an overlay from the
    // previous tab cannot remain above the newly selected screen.
    Navigator.of(context).popUntil((route) => route.isFirst);
    if (mounted) setState(() => _screenIndex = index);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(sessionControllerProvider,(_,state){
      if(!state.locked){_scheduleExternalCapture();_openNotificationTask();}
    });
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final cover = MediaQuery.sizeOf(context).width < 300;
    final visibleIndex = wide && _screenIndex == 8 ? 0 : _screenIndex;
    final screens = <Widget>[
      LifeLogScreen(onOpenQuickActions: _showQuickActions),
      const VaultBrowserScreen(),
      const DailyScreen(),
      const TasksScreen(),
      const ProjectsScreen(),
      const ReportsScreen(),
      const SyncScreen(),
      const SettingsScreen(),
      _MoreScreen(onSelect: _selectScreen, onOpenCommands: _openCommandCenter,onOpenHelp:_keyboardHelp),
      Scaffold(
        appBar: AppBar(title: const Text('Обзор')),
        body: DashboardScreen(onOpenLog: () => _selectScreen(0)),
      ),
    ];
    final motion = ref.watch(settingsControllerProvider).motionPreference;
    final tabDuration = motionDuration(
      context,
      motion,
      expressive: 360,
      balanced: 220,
    );
    // Mount exactly one tab. Keeping inactive render trees around caused stale
    // layers on some Android compositors even when IndexedStack skipped their
    // paint pass. The opaque surface also prevents a previous route/frame from
    // showing through while the selected tab is rebuilt.
    final content = ClipRect(
      child: RepaintBoundary(
        key: ValueKey('app-tab-boundary-$visibleIndex'),
        child: ColoredBox(
          color: Theme.of(context).scaffoldBackgroundColor,
          child: KeyedSubtree(
            key: ValueKey('app-tab-$visibleIndex'),
            child: _TabEntrance(
              duration: tabDuration,
              child: screens[visibleIndex],
            ),
          ),
        ),
      ),
    );
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyK, control: true): () => unawaited(_openCommandCenter()),
        const SingleActivator(LogicalKeyboardKey.keyK, meta: true): () => unawaited(_openCommandCenter()),
        const SingleActivator(LogicalKeyboardKey.keyN,control:true,shift:true):()=>unawaited(_keyboardQuickNote()),
        const SingleActivator(LogicalKeyboardKey.keyN,meta:true,shift:true):()=>unawaited(_keyboardQuickNote()),
        const SingleActivator(LogicalKeyboardKey.slash,control:true):()=>unawaited(_keyboardHelp()),
        const SingleActivator(LogicalKeyboardKey.digit1,alt:true):()=>_keyboardNavigate(0),
        const SingleActivator(LogicalKeyboardKey.digit2,alt:true):()=>_keyboardNavigate(9),
        const SingleActivator(LogicalKeyboardKey.digit3,alt:true):()=>_keyboardNavigate(1),
        const SingleActivator(LogicalKeyboardKey.digit4,alt:true):()=>_keyboardNavigate(2),
        const SingleActivator(LogicalKeyboardKey.digit5,alt:true):()=>_keyboardNavigate(3),
        const SingleActivator(LogicalKeyboardKey.digit6,alt:true):()=>_keyboardNavigate(4),
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
      floatingActionButton: visibleIndex == 0 ? null : FloatingActionButton(
        heroTag: 'vellum-quick-capture',
        tooltip: 'Быстрые действия',
        onPressed: _showQuickActions,
        child: const Icon(Icons.add),
      ),
      body: SafeArea(
        child: Row(
          children: [
            if (wide)
              NavigationRail(
                selectedIndex: visibleIndex == 9 ? 8 : visibleIndex.clamp(0, 7),
                onDestinationSelected: (index) => _selectScreen(index == 8 ? 9 : index),
                scrollable: true,
                extended: MediaQuery.sizeOf(context).width >= 1180,
                leading: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Column(mainAxisSize:MainAxisSize.min,children:[
                    IconButton.filledTonal(
                      tooltip: 'Командный центр (Ctrl+K)',
                      icon: const Icon(Icons.search),
                      onPressed: _openCommandCenter,
                    ),
                    IconButton(tooltip:'Горячие клавиши',icon:const Icon(Icons.keyboard_outlined),
                      onPressed:_keyboardHelp),
                  ]),
                ),
                destinations: _destinations
                    .map(
                      (item) => NavigationRailDestination(
                        icon: item.icon,
                        selectedIcon: item.selectedIcon,
                        label: Text(item.label),
                      ),
                    )
                    .toList(growable: false),
              ),
            Expanded(child: content),
          ],
        ),
      ),
      bottomNavigationBar: wide
          ? null
          : NavigationBar(
              labelBehavior: cover ? NavigationDestinationLabelBehavior.onlyShowSelected : NavigationDestinationLabelBehavior.alwaysShow,
              selectedIndex: _narrowIndex,
              onDestinationSelected: (value) =>
                  _selectScreen(const [0, 2, 1, 8][value]),
              destinations: [
                const NavigationDestination(
                  icon: Icon(Icons.timeline_outlined),
                  selectedIcon: Icon(Icons.timeline),
                  label: 'Лог',
                ),
                const NavigationDestination(
                  icon: Icon(Icons.today_outlined),
                  selectedIcon: Icon(Icons.today),
                  label: 'День',
                ),
                NavigationDestination(
                  icon: const Icon(Icons.collections_bookmark_outlined),
                  selectedIcon: const Icon(Icons.collections_bookmark),
                  label: cover ? 'Колл.' : 'Коллекции',
                  tooltip: 'Коллекции',
                ),
                const NavigationDestination(
                  icon: Icon(Icons.more_horiz),
                  label: 'Ещё',
                ),
              ],
            ),
        ),
      ),
    );
  }

  int get _narrowIndex => switch (_screenIndex) {
    0 => 0,
    2 => 1,
    1 => 2,
    _ => 3,
  };
}

class _TabEntrance extends StatelessWidget {
  const _TabEntrance({required this.duration, required this.child});

  final Duration duration;
  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 1, end: 0),
    duration: duration,
    curve: Curves.easeOutCubic,
    // Only the new, fully opaque tab exists during this animation. Translation
    // does not require an off-screen opacity layer or retain the previous tab.
    builder: (context, value, child) =>
        Transform.translate(offset: Offset(14 * value, 0), child: child),
    child: child,
  );
}

class _MoreScreen extends StatelessWidget {
  const _MoreScreen({required this.onSelect, required this.onOpenCommands,required this.onOpenHelp});
  final ValueChanged<int> onSelect;
  final VoidCallback onOpenCommands;
  final VoidCallback onOpenHelp;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 10, 8, 16),
          child: Text('Ещё', style: Theme.of(context).textTheme.headlineMedium),
        ),
        Expanded(
          child: GridView.count(
            crossAxisCount: MediaQuery.sizeOf(context).width < 330 ? 1 : 2,
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: MediaQuery.sizeOf(context).width < 330
                ? 2.4
                : 1.15,
            children: [
              _MoreCard(
                icon: Icons.search,
                title: 'Командный центр',
                subtitle: 'Поиск, избранное и команды',
                onTap: onOpenCommands,
              ),
              _MoreCard(icon:Icons.keyboard_outlined,title:'Горячие клавиши',
                subtitle:'Быстрые переходы и команды',onTap:onOpenHelp),
              _MoreCard(
                icon: Icons.health_and_safety_outlined,
                title: 'Диагностика Vault',
                subtitle: 'Ссылки, файлы и синхронизация',
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => const VaultDiagnosticsScreen()),
                ),
              ),
              _MoreCard(
                icon: Icons.space_dashboard_outlined,
                title: 'Обзор',
                subtitle: 'Сводка, проекты и метрики',
                onTap: () => onSelect(9),
              ),
              _MoreCard(
                icon: Icons.dashboard_customize_outlined,
                title: 'Личные коллекции',
                subtitle: 'Пауки, растения, музыка',
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => const CollectionsHubScreen(),
                  ),
                ),
              ),
              _MoreCard(
                icon: Icons.insights_outlined,
                title: 'Аналитика жизни',
                subtitle: 'Графики по журналам',
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const LifeAnalyticsScreen(),
                  ),
                ),
              ),
              _MoreCard(
                icon: Icons.watch_outlined,
                title: 'Vellum Watch',
                subtitle: 'Часы и импорт здоровья',
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const WatchBridgeScreen(),
                  ),
                ),
              ),
              _MoreCard(
                icon: Icons.task_alt_outlined,
                title: 'Задачи',
                subtitle: 'Inbox, сроки и календарь',
                onTap: () => onSelect(3),
              ),
              _MoreCard(
                icon: Icons.work_outline,
                title: 'Проекты',
                subtitle: 'Проекты и Kanban',
                onTap: () => onSelect(4),
              ),
              _MoreCard(
                icon: Icons.insights_outlined,
                title: 'Отчёты',
                subtitle: 'Периоды и экспорт',
                onTap: () => onSelect(5),
              ),
              _MoreCard(
                icon: Icons.sync,
                title: 'Синхронизация',
                subtitle: 'WebDAV и конфликты',
                onTap: () => onSelect(6),
              ),
              _MoreCard(
                icon: Icons.settings_outlined,
                title: 'Настройки',
                subtitle: 'Хранилища, память и интерфейс',
                onTap: () => onSelect(7),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _MoreCard extends StatelessWidget {
  const _MoreCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Card(
    child: InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: onTap,
      child: LayoutBuilder(builder: (context, constraints) {
        final compact = constraints.maxHeight < 120;
        final labels = Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, maxLines: compact ? 1 : 2, overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleMedium),
            Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis),
          ],
        );
        return Padding(
          padding: EdgeInsets.all(compact ? 10 : 16),
          child: compact
            ? Row(children: [Icon(icon, size: 26), const SizedBox(width: 8),
                Expanded(child: labels)])
            : Column(crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [Icon(icon, size: 32), const SizedBox(height: 10), labels]),
        );
      }),
    ),
  );
}
