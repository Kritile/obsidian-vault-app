import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/watch/vault_watch_bridge.dart';
import '../../core/watch/watch_bridge_server.dart';

/// Explicitly enabled local companion service. Leaving this screen, locking
/// Vellum or switching its vault profile revokes this running listener.
typedef WatchBridgeStarter=Future<WatchBridgeServer> Function({required WatchBridgeBackend backend,required String token});

class WatchBridgeScreen extends ConsumerStatefulWidget {
  const WatchBridgeScreen({super.key,this.androidAvailable,this.startServer});
  @visibleForTesting final bool? androidAvailable;
  @visibleForTesting final WatchBridgeStarter? startServer;

  @override
  ConsumerState<WatchBridgeScreen> createState() => _WatchBridgeScreenState();
}

class _WatchBridgeScreenState extends ConsumerState<WatchBridgeScreen> {
  WatchBridgeServer? _server;
  VaultWatchBridge? _backend;
  String? _token;
  String? _error;
  bool _enabled = false;
  bool _busy = false;
  bool _showToken = false;
  Timer? _timer;
  String? _pairedDevice;
  WatchBridgeDiagnostics _diagnostics = const WatchBridgeDiagnostics();

  bool get _androidAvailable=>widget.androidAvailable??Platform.isAndroid;

  void _revokeHiddenRoute(){
    if(!_enabled)return;
    // Revoke immediately, even while the server is still starting or closing.
    _enabled=false;
    WidgetsBinding.instance.addPostFrameCallback((_) {if(mounted)unawaited(_stop());});
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  Future<void> _start() async {
    final route=ModalRoute.of(context);
    if (_busy || _server != null || !_androidAvailable || route?.isCurrent!=true) return;
    final session = ref.read(sessionControllerProvider);
    final vault = ref.read(vaultControllerProvider);
    if (!vault.ready || session.locked) {
      setState(() => _error = 'Откройте хранилище и разблокируйте Vellum.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _enabled = true;
      _showToken = false;
    });
    final backend = VaultWatchBridge(
      vault: vault,
      sync: ref.read(syncControllerProvider),
      tasks: ref.read(taskControllerProvider),
      sessionAvailable: () {
        if(!mounted||!_enabled||session.locked)return false;
        if(route?.isCurrent!=true){_revokeHiddenRoute();return false;}
        return true;
      },
    );
    WatchBridgeServer? server;
    try {
      final token = await backend.pairing.token();
      final paired = await backend.pairing.device();
      if (!mounted || !backend.available) return;
      final starter=widget.startServer;
      server=starter==null?await WatchBridgeServer.start(backend:backend,token:token):await starter(backend:backend,token:token);
      if (!mounted || !backend.available) {
        await server.close();
        return;
      }
      setState(() {
        _backend = backend;
        _server = server;
        _token = token;
        _pairedDevice = paired;
        _diagnostics = server!.diagnostics;
      });
      _timer = Timer.periodic(
        const Duration(seconds: 3),
        (_) => unawaited(_poll()),
      );
    } catch (_) {
      await server?.close();
      if (mounted) {
        setState(() {
          final wasEnabled=_enabled;
          _enabled = false;
          if(wasEnabled){_error='Не удалось запустить локальное подключение. Проверьте порт 8765.';}
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          if (_server == null) _enabled = false;
        });
      }
    }
  }

  Future<void> _poll() async {
    final backend = _backend;
    if (!mounted || backend == null) return;
    if (!backend.available) {
      await _stop();
      return;
    }
    try {
      final paired = await backend.pairing.device();
      final snapshot = _server?.diagnostics;
      if (mounted && identical(backend, _backend) && snapshot != null &&
          (paired != _pairedDevice || snapshot.requests != _diagnostics.requests ||
           snapshot.lastResponseAt != _diagnostics.lastResponseAt)) {
        setState(() {
          _pairedDevice = paired;
          _diagnostics = snapshot;
        });
      }
    } catch (_) {
      if (mounted) await _stop();
    }
  }

  Future<void> _stop() async {
    if (!_enabled && _server == null && _backend == null) return;
    _enabled = false;
    _timer?.cancel();
    _timer = null;
    final server = _server;
    _server = null;
    _backend = null;
    _token = null;
    _pairedDevice = null;
    _diagnostics = const WatchBridgeDiagnostics();
    _showToken = false;
    if (mounted) setState(() => _busy = true);
    try {
      await server?.close();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _resetPairing() async {
    final vault = ref.read(vaultControllerProvider);
    if (!vault.ready || ref.read(sessionControllerProvider).locked) return;
    final pairing = WatchPairing(vault.store);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Отозвать подключение часов?'),
        content: const Text(
          'Старый ключ перестанет работать. '
          'Настройте подключение на часах заново; проверьте несинхронизированные действия перед сбросом.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Отозвать'),
          ),
        ],
      ),
    );
    if (confirmed != true ||
        !mounted ||
        ref.read(sessionControllerProvider).locked ||
        !identical(vault.store, pairing.store)) {
      return;
    }
    await _stop();
    if (!mounted || ref.read(sessionControllerProvider).locked || !identical(vault.store, pairing.store)) return;
    try {
      await pairing.reset();
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Ключ отозван')));
      }
    } catch (_) {
      if (mounted) setState(() => _error = 'Не удалось отозвать ключ.');
    }
  }

  @override
  void dispose() {
    _enabled = false;
    _timer?.cancel();
    unawaited(_server?.close() ?? Future<void>.value());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if(_enabled&&ModalRoute.of(context)?.isCurrent!=true)_revokeHiddenRoute();
    ref.listen(sessionControllerProvider, (_, next) {
      if (_enabled && next.locked) unawaited(_stop());
    });
    ref.listen(vaultControllerProvider, (_, next) {
      if (_enabled && _backend != null && !_backend!.available) unawaited(_stop());
    });
    final uri = _server?.uri.origin;
    final token = _token;
    final ready = uri != null && token != null;
    return Scaffold(
      appBar: AppBar(title: const Text('Vellum Watch')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.watch_outlined,
                    size: 40,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Amazfit GTR 4',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    ready
                        ? (_pairedDevice == null
                              ? 'Ожидание часов'
                              : 'Часы привязаны')
                        : 'Локальное подключение остановлено',
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Экспериментальный мост через Zepp на Android. '
                    'Пока открыт этот экран и хранилище разблокировано, Vellum принимает данные часов. '
                    'Если телефон отключён, часы продолжают копить действия офлайн.',
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _androidAvailable
                        ? 'Сначала заполните настройки Zepp. Затем вернитесь к мосту Vellum и запустите синхронизацию на часах, пока телефон разблокирован.'
                        : 'Настройка выполняется в Vellum на Android-телефоне, где установлен Zepp. Компьютер не может принять запрос локального Zepp на другом устройстве.',
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilledButton.icon(
                        onPressed: _busy || !_androidAvailable
                            ? null
                            : (ready ? _stop : _start),
                        icon: Icon(
                          ready
                              ? Icons.stop_circle_outlined
                              : Icons.play_circle_outline,
                        ),
                        label: Text(ready ? 'Остановить' : 'Запустить'),
                      ),
                      OutlinedButton.icon(
                        onPressed: _busy || !_androidAvailable
                            ? null
                            : _resetPairing,
                        icon: const Icon(Icons.key_off_outlined),
                        label: const Text('Отозвать ключ'),
                      ),
                    ],
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      _error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (uri != null && token != null) ...[
            const SizedBox(height: 12),
            WatchDiagnosticsCard(data: _diagnostics),
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Подключение в Zepp',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'В настройках мини-приложения на телефоне укажите адрес и ключ.',
                    ),
                    const SizedBox(height: 8),
                    SelectableText(uri),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: () =>
                          Clipboard.setData(ClipboardData(text: uri)),
                      icon: const Icon(Icons.copy),
                      label: const Text('Скопировать адрес'),
                    ),
                    const SizedBox(height: 8),
                    SelectableText(
                      _showToken ? token : '••••••••••••••••••••••••',
                    ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        TextButton(
                          onPressed: () =>
                              setState(() => _showToken = !_showToken),
                          child: Text(
                            _showToken ? 'Скрыть ключ' : 'Показать ключ',
                          ),
                        ),
                        OutlinedButton.icon(
                          onPressed: () =>
                              Clipboard.setData(ClipboardData(text: token)),
                          icon: const Icon(Icons.copy),
                          label: const Text('Скопировать ключ'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Не отправляйте ключ другим. Сервер доступен только на этом телефоне, '
                      'никакой порт в домашней сети не открывается. Совместимость с Zepp на реальных часах '
                      'ещё нужно проверить.',
                    ),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: 16),
          Text(
            'Что сохраняется',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.monitor_heart_outlined),
            title: Text('Здоровье'),
            subtitle: Text(
              'Шаги, сон (часы), расход калорий, последнее доступное значение пульса. '
              'Ручные значения не перезаписываются.',
            ),
          ),
          const ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.directions_run_outlined),
            title: Text('Тренировки'),
            subtitle: Text(
              'Реальное время старта и длительность без выдуманного типа тренировки.',
            ),
          ),
          const ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.checklist),
            title: Text('Действия'),
            subtitle: Text(
              'Отметки задач, уход за коллекциями и быстрые события Лога жизни.',
            ),
          ),
          const ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.cloud_done_outlined),
            title: Text('Офлайн'),
            subtitle: Text(
              'Подтверждение на часах означает сохранение в локальном хранилище. '
              'Загрузка в WebDAV выполняется обычной синхронизацией Vellum.',
            ),
          ),
        ],
      ),
    );
  }
}

class WatchDiagnosticsCard extends StatelessWidget {
  const WatchDiagnosticsCard({required this.data, super.key});
  final WatchBridgeDiagnostics data;

  @override
  Widget build(BuildContext context) {
    final at = data.lastResponseAt;
    final status = data.lastStatus;
    final hint = switch (status) {
      401 => 'Проверьте ключ подключения в Zepp.',
      403 => 'Проверьте привязку часов и локальный адрес.',
      503 => 'Мост или хранилище недоступны.',
      200 => 'Ответ сформирован локально. Отправка в WebDAV выполняется отдельно.',
      null => 'Если часы не подключаются, сначала проверьте настройки Zepp.',
      _ => 'Проверьте состояние моста и повторите синхронизацию.',
    };
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Диагностика связи', style: Theme.of(context).textTheme.titleMedium),
            Text(data.requests == 0 ? 'Запросов пока нет' : 'Запросов: ${data.requests}'),
            if (at != null && status != null)
              Text('Последний ответ: HTTP $status · ${TimeOfDay.fromDateTime(at.toLocal()).format(context)}'),
            if (status == 200)
              Text('Подтверждено: ${data.lastAcknowledged} · Ошибок: ${data.lastErrors}'),
            const SizedBox(height: 6),
            Text(hint),
          ],
        ),
      ),
    );
  }
}
