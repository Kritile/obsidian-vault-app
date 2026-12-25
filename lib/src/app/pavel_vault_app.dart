import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/settings/connect_screen.dart';
import '../shared/app_lock_screen.dart';
import '../shared/app_appearance.dart';
import '../shared/sync_progress_overlay.dart';
import 'app_shell.dart';
import 'providers.dart';
import '../core/cache/storage_models.dart';
import '../core/sync/sync_models.dart';

class PavelVaultApp extends ConsumerStatefulWidget {
  const PavelVaultApp({super.key});
  @override
  ConsumerState<PavelVaultApp> createState()=>_PavelVaultAppState();
}

class _PavelVaultAppState extends ConsumerState<PavelVaultApp> with WidgetsBindingObserver {
  bool _hasPresentedUnlocked=false;
  bool _syncMinimized=false;

  @override
  void initState(){
    super.initState();WidgetsBinding.instance.addObserver(this);
  }
  @override
  void dispose(){
    WidgetsBinding.instance.removeObserver(this);super.dispose();
  }
  @override
  Future<bool> didPopRoute()async=>mounted&&ref.read(sessionControllerProvider).locked;

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionControllerProvider);
    final settings = ref.watch(settingsControllerProvider);
    final sync = ref.watch(syncControllerProvider);
    final locked=session.initialized&&session.locked;
    if(sync.progress==null||!sync.fullSyncActive)_syncMinimized=false;
    if(session.initialized&&!locked)_hasPresentedUnlocked=true;
    return MaterialApp(
      title: 'Vellum',
      debugShowCheckedModeBanner: false,
      themeMode: appThemeMode(settings.appTheme),
      theme: _theme(Brightness.light, settings.appAccent),
      darkTheme: _theme(Brightness.dark, settings.appAccent),
      builder: (context, child) {
        final content = ColoredBox(
          color: Theme.of(context).scaffoldBackgroundColor,
          child: HeroMode(
            // HeroController keeps GlobalKey-backed repaint boundaries for the
            // outgoing route. They are unnecessary here and can race with the
            // frequent controller rebuilds produced by WebDAV progress.
            enabled: false,
            child: child ?? const SizedBox.expand(),
          ),
        );
        // Only an explicitly requested full sync owns the modal progress UI.
        // Point uploads (including the technical log and queued saves) run
        // without intercepting input or exposing private filenames.
        final progress = locked||!session.initialized||!sync.fullSyncActive?null:sync.progress;
        final notice = locked||!session.initialized?null:sync.operationNotice;

        // Keep this hierarchy stable even when progress/notice values change.
        // Reparenting the Navigator while a route is being popped temporarily
        // makes HeroController's render object inactive and causes a crash.
        return Stack(
          fit: StackFit.expand,
          children: [
            // Keep the entire route tree mounted to preserve unsaved drafts, but
            // never expose a pushed note/dialog, pointer, focus or semantics while locked.
            Offstage(offstage:locked,child:TickerMode(enabled:!locked,child:
              ExcludeSemantics(excluding:locked,child:ExcludeFocus(excluding:locked,child:
                IgnorePointer(ignoring:locked,child:content))))),
            if(locked)Positioned.fill(child:HeroControllerScope.none(
              // EditableText needs its own Overlay; the private Navigator remains offstage.
              child:Navigator(onGenerateRoute:(_)=>PageRouteBuilder<void>(
                transitionDuration:Duration.zero,reverseTransitionDuration:Duration.zero,
                pageBuilder:(_,_,_)=>const PopScope(canPop:false,child:AppLockScreen()),
              )),
            )),
            if (progress != null&&!_syncMinimized) SyncProgressOverlay(progress: progress,
              onStop: sync.fullSyncActive ? sync.stopFullSync : null,
              onMinimize:sync.fullSyncActive?()=>setState(()=>_syncMinimized=true):null,
              stopping: sync.fullSyncStopping),
            if(progress!=null&&_syncMinimized)Positioned(top:8,left:12,right:12,child:SafeArea(
              child:Center(child:_MinimizedSyncBanner(progress:progress,onOpen:()=>setState(()=>_syncMinimized=false))),
            )),
            if (notice != null)
              Positioned(
                top: progress!=null&&_syncMinimized?78:10,
                left: 12,
                right: 12,
                child: SafeArea(
                  child: TweenAnimationBuilder<double>(
                    key: ValueKey(notice),
                    tween: Tween(begin: 1, end: 0),
                    duration:
                        settings.motionPreference == MotionPreference.minimal
                        ? const Duration(milliseconds: 1)
                        : const Duration(milliseconds: 320),
                    curve: Curves.easeOutCubic,
                    builder: (context, value, child) => Transform.translate(
                      offset: Offset(0, -18 * value),
                      child: child,
                    ),
                    child: Center(
                      child: _OperationNotice(
                        message: notice,
                        isError: sync.operationNoticeIsError,
                        inProgress: sync.operationNoticeInProgress,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
      home: !session.initialized || (locked&&!_hasPresentedUnlocked)
          ? const _LoadingScreen()
          : session.webDav == null && !session.localWorkspaceActive
          ? const ConnectScreen()
          : const AppShell(),
    );
  }

  ThemeData _theme(Brightness brightness, AppAccentPreference accent) {
    final scheme = appColorScheme(brightness,accent);
    final theme = ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      // Route zoom/fade transitions keep the previous route in a translucent
      // layer. Component-level animations remain enabled, while pages are
      // always replaced as a single opaque frame.
      pageTransitionsTheme: PageTransitionsTheme(
        builders: {
          for (final platform in TargetPlatform.values)
            platform: const _NoPageTransitionsBuilder(),
        },
      ),
      scaffoldBackgroundColor: scheme.surface,
      searchBarTheme: SearchBarThemeData(
        elevation: const WidgetStatePropertyAll<double>(0),
        backgroundColor: WidgetStatePropertyAll(scheme.surfaceContainerHigh),
        side: WidgetStatePropertyAll(BorderSide(color: scheme.outlineVariant)),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        elevation: 0,
        focusElevation: 1,
        hoverElevation: 2,
        highlightElevation: 1,
        disabledElevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: scheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
      ),
    );
    return theme.copyWith(textTheme:appTextTheme(theme.textTheme,accent));
  }
}

class _NoPageTransitionsBuilder extends PageTransitionsBuilder {
  const _NoPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => child;
}

class _MinimizedSyncBanner extends StatelessWidget {
  const _MinimizedSyncBanner({required this.progress,required this.onOpen});
  final SyncProgress progress;
  final VoidCallback onOpen;
  @override
  Widget build(BuildContext context)=>ConstrainedBox(constraints:const BoxConstraints(maxWidth:520),
    child:Card(elevation:5,child:Padding(padding:const EdgeInsets.fromLTRB(8,6,6,6),child:Row(children:[
      const Icon(Icons.cloud_sync_outlined,size:20),
      const SizedBox(width:8),
      Expanded(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text('Синхронизация${progress.counter==null?'':' · ${progress.counter}'}',
          maxLines:1,overflow:TextOverflow.ellipsis,style:Theme.of(context).textTheme.labelMedium),
        const SizedBox(height:4),
        LinearProgressIndicator(value:progress.total==0&&progress.completed==0?1:progress.fraction),
      ])),
      TextButton(onPressed:onOpen,child:const Text('Подробно')),
    ]))));
}

class _OperationNotice extends StatelessWidget {
  const _OperationNotice({
    required this.message,
    required this.isError,
    required this.inProgress,
  });
  final String message;
  final bool isError;
  final bool inProgress;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return IgnorePointer(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Card(
          elevation: 6,
          color: isError ? colors.errorContainer : colors.primaryContainer,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (inProgress)
                  const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2.5),
                  )
                else
                  Icon(
                    isError
                        ? Icons.cloud_off_outlined
                        : Icons.cloud_done_outlined,
                  ),
                const SizedBox(width: 10),
                Flexible(child: Text(message)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _LoadingScreen extends StatelessWidget {
  const _LoadingScreen();
  @override
  Widget build(BuildContext context) =>
      const Scaffold(body: Center(child: CircularProgressIndicator()));
}
