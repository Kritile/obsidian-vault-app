import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/sync/webdav_client.dart';
import '../../core/sync/sync_run_summary.dart';
import '../../shared/sync_diagnostic_copy.dart';
import '../../core/sync/connection_template.dart';
import '../../core/sync/attachment_policy.dart';

class ConnectScreen extends ConsumerStatefulWidget {
  const ConnectScreen({this.readTemplate, super.key});
  final Future<String?> Function()? readTemplate;
  @override
  ConsumerState<ConnectScreen> createState() => _ConnectScreenState();
}

class _ConnectScreenState extends ConsumerState<ConnectScreen> {
  final _url = TextEditingController();
  final _username = TextEditingController();
  final _password = TextEditingController();
  final _pin = TextEditingController();
  String? _validationError;
  String? _securityWarning;
  String? _probeResult;
  SyncRunSummary? _probeSummary;
  bool _probeSucceeded = false;
  bool _probing = false;
  bool _importingTemplate = false;
  bool _passwordVisible = false;
  bool _connectAttempted = false;
  var _offlineMode = AttachmentOfflineMode.full;

  @override
  void dispose() {
    _url.dispose();
    _username.dispose();
    _password.dispose();
    _pin.dispose();
    super.dispose();
  }

  Uri? _validate({required bool requiresPin}) {
    final uri = WebDavPathCodec.parseBaseUrl(_url.text);
    String? error;
    if (uri == null) {
      error = 'Укажи корректный URL WebDAV без логина, пароля, параметров и #фрагмента';
    } else if (_username.text.trim().isEmpty || _password.text.isEmpty) {
      error = 'Укажи логин и пароль WebDAV';
    } else if (requiresPin && !RegExp(r'^\d{4,}$').hasMatch(_pin.text)) {
      error = 'PIN должен содержать не менее 4 цифр';
    }
    setState(() => _validationError = error);
    return error == null ? uri : null;
  }

  Future<void> _importTemplate() async {
    final session = ref.read(sessionControllerProvider);
    if (_probing || _importingTemplate || session.busy || session.locked) return;
    setState(() => _importingTemplate = true);
    try {
      final raw = await (widget.readTemplate?.call() ??
          Clipboard.getData(Clipboard.kTextPlain).then((value) => value?.text));
      if (!mounted || session.locked || session.busy) return;
      if (raw == null || raw.trim().isEmpty) throw const FormatException('Буфер обмена пуст');
      final template = ConnectionTemplate.decode(raw);
      setState(() {
        _url.text = template.baseUrl.toString();
        _username.text = template.username;
        // Password belongs to the old endpoint; never reuse it implicitly.
        _password.clear();
        _passwordVisible = false;
        if (template.offlineMode != null) _offlineMode = template.offlineMode!;
        _probeResult = null;
        _probeSummary = null;
        _probeSucceeded = false;
        _connectAttempted = false;
        _validationError = null;
        _securityWarning = WebDavPathCodec.securityWarning(template.baseUrl);
      });
    } on FormatException catch (error) {
      if (mounted) setState(() => _validationError = error.message);
    } catch (_) {
      if (mounted) setState(() => _validationError = 'Не удалось прочитать шаблон подключения');
    } finally {
      if (mounted) setState(() => _importingTemplate = false);
    }
  }

  Future<void> _probe() async {
    if (_probing || _importingTemplate || ref.read(sessionControllerProvider).busy) return;
    final uri = _validate(requiresPin: false);
    if (uri == null) return;
    setState(() {
      _probing = true;
      _probeResult = null;
        _probeSummary = null;
      _connectAttempted = false;
    });
    final started=DateTime.now().toUtc(),elapsed=Stopwatch()..start();
    WebDavClient? client;
    try {
      client = WebDavClient(WebDavCredentials(
        baseUrl: uri,
        username: _username.text.trim(),
        password: _password.text,
      ));
      await client.probeVaultAccess();
      if (!mounted) return;
      setState(() {
        _probeSucceeded = true;
        _probeSummary=SyncRunSummary(startedAt:started,elapsed:elapsed.elapsed,outcome:SyncRunOutcome.completed);
        _probeResult = 'HTTP 207: доступ к папке и её списку подтверждён. '
            'Вложенные папки проверяются при синхронизации.';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _probeSucceeded = false;
        _probeSummary=SyncRunSummary.failure(started,elapsed.elapsed,error);
        _probeResult = error.toString();
      });
    } finally {
      client?.close();
      if (mounted) setState(() => _probing = false);
    }
  }

  Future<void> _connect() async {
    final controller = ref.read(sessionControllerProvider);
    if (_probing || _importingTemplate || controller.busy) return;
    final uri = _validate(requiresPin: !controller.hasConfiguredPin);
    if (uri == null) return;
    setState(() {
      _connectAttempted = true;
      _probeResult = null;
        _probeSummary = null;
    });
    await controller.connect(
      url: uri,
      username: _username.text.trim(),
      password: _password.text,
      pin: _pin.text,
      offlineMode: _offlineMode,
    );
  }

  Future<void> _startLocal() async {
    final controller = ref.read(sessionControllerProvider);
    if (_probing || _importingTemplate || controller.busy) return;
    if (!controller.hasConfiguredPin && !RegExp(r'^\d{4,}$').hasMatch(_pin.text)) {
      setState(() => _validationError = 'PIN должен содержать не менее 4 цифр');
      return;
    }
    setState(() {
      _connectAttempted = true;
      _validationError = null;
      _probeResult = null;
        _probeSummary = null;
    });
    try {
      await controller.startLocalWorkspace(pin: _pin.text);
    } catch (error) {
      if (mounted) setState(() => _validationError = error.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = ref.watch(sessionControllerProvider);
    final busy = controller.busy || _probing || _importingTemplate;
    final narrow = MediaQuery.sizeOf(context).width < 380;
    final error = _validationError ?? (_connectAttempted ? controller.error : null);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: EdgeInsets.all(narrow ? 12 : 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Card(
                child: Padding(
                  padding: EdgeInsets.all(narrow ? 16 : 28),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Icon(Icons.cloud_sync_outlined, size: 58),
                      const SizedBox(height: 16),
                      Text(
                        'Подключить Obsidian vault',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Файлы останутся обычными Markdown/YAML на WebDAV. Локальная копия приложения будет зашифрована.',
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 24),
                      OutlinedButton.icon(onPressed: busy ? null : _importTemplate,
                        icon: const Icon(Icons.content_paste), label: const Text('Вставить настройки (без пароля)')),
                      const SizedBox(height: 8),
                      TextField(
                        enabled: !busy,
                        controller: _url,
                        keyboardType: TextInputType.url,
                        autocorrect: false,
                        enableSuggestions: false,
                        onChanged: (_) => _invalidate(),
                        decoration: const InputDecoration(
                          labelText: 'WebDAV URL',
                          hintText: 'https://cloud.example.com/vault/',
                        ),
                      ),
                      if (_securityWarning != null) ...[
                        const SizedBox(height: 8),
                        Text(
                          _securityWarning!,
                          style: TextStyle(color: Theme.of(context).colorScheme.tertiary),
                        ),
                      ],
                      const SizedBox(height: 12),
                      TextField(
                        enabled: !busy,
                        controller: _username,
                        keyboardType: TextInputType.emailAddress,
                        autocorrect: false,
                        enableSuggestions: false,
                        onChanged: (_) => _invalidate(),
                        decoration: const InputDecoration(labelText: 'Логин'),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        enabled: !busy,
                        controller: _password,
                        obscureText: !_passwordVisible,
                        autocorrect: false,
                        enableSuggestions: false,
                        onChanged: (_) => _invalidate(),
                        decoration: InputDecoration(
                          labelText: 'Пароль WebDAV',
                          suffixIcon: IconButton(
                            tooltip: _passwordVisible ? 'Скрыть пароль' : 'Показать пароль',
                            onPressed: busy ? null : () =>
                              setState(() => _passwordVisible = !_passwordVisible),
                            icon: Icon(_passwordVisible ? Icons.visibility_off : Icons.visibility),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        onPressed: busy ? null : _probe,
                        icon: _probing
                            ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
                            : const Icon(Icons.network_check),
                        label: const Text('Проверить сервер'),
                      ),
                      if (_probeResult != null) ...[
                        const SizedBox(height: 8),
                        SelectableText(
                          _probeResult!,
                          style: TextStyle(
                            color: _probeSucceeded ? Theme.of(context).colorScheme.primary
                              : Theme.of(context).colorScheme.error,
                          ),
                        ),
                        if(_probeSummary!=null)SyncDiagnosticCopy(summary:_probeSummary!),
                      ],
                      const SizedBox(height: 12),
                      if (controller.hasConfiguredPin)
                        const Text('PIN уже настроен; при подключении он не меняется.')
                      else
                        TextField(
                          enabled: !busy,
                          controller: _pin,
                          obscureText: true,
                          keyboardType: TextInputType.number,
                          enableSuggestions: false,
                          autocorrect: false,
                          onChanged: (_) => setState(() => _validationError = null),
                          decoration: const InputDecoration(
                            labelText: 'PIN приложения',
                            helperText: 'Не менее 4 цифр; для разблокировки',
                            helperMaxLines: 2,
                          ),
                        ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<AttachmentOfflineMode>(
                        isExpanded: true,
                        key: ValueKey(_offlineMode),
                        initialValue: _offlineMode,
                        decoration: const InputDecoration(labelText: 'Первичная загрузка'),
                        items: const [
                          DropdownMenuItem(value: AttachmentOfflineMode.full,
                              child: Text('Все вложения офлайн')),
                          DropdownMenuItem(value: AttachmentOfflineMode.onDemand,
                              child: Text('Вложения по запросу')),
                          DropdownMenuItem(value: AttachmentOfflineMode.hybrid,
                              child: Text('Выбор папок для офлайна')),
                        ],
                        onChanged: busy ? null : (value) {
                          if (value != null) setState(() => _offlineMode = value);
                        },
                      ),
                      const SizedBox(height: 6),
                      const Text('Заметки загружаются всегда. Режим можно изменить позже.'),
                      if (error != null) ...[
                        const SizedBox(height: 12),
                        SelectableText(error, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                        if(_connectAttempted&&controller.lastConnectionSummary?.outcome==SyncRunOutcome.failed)
                          SyncDiagnosticCopy(summary:controller.lastConnectionSummary!),
                      ],
                      const SizedBox(height: 20),
                      FilledButton.icon(
                        onPressed: busy ? null : _connect,
                        icon: controller.busy
                            ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
                            : const Icon(Icons.link),
                        label: const Text('Проверить и подключить'),
                      ),
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        onPressed: busy ? null : _startLocal,
                        icon: const Icon(Icons.folder_outlined),
                        label: const Text('Работать локально'),
                      ),
                      const Text(
                        'Отдельное зашифрованное хранилище без облака. '
                        'Его заметки не сливаются автоматически с WebDAV.',
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _invalidate() {
    final uri = WebDavPathCodec.parseBaseUrl(_url.text);
    setState(() {
      _validationError = null;
      _probeResult = null;
        _probeSummary = null;
      _connectAttempted = false;
      _securityWarning = uri == null ? null : WebDavPathCodec.securityWarning(uri);
    });
  }
}
