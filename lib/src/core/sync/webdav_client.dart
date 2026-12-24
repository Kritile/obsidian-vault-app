import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:xml/xml.dart';

import '../../shared/app_log.dart';

class WebDavCredentials {
  const WebDavCredentials({
    required this.baseUrl,
    required this.username,
    required this.password,
  });
  final Uri baseUrl;
  final String username;
  final String password;
}

class WebDavPathCodec {
  const WebDavPathCodec._();

  static Uri? parseBaseUrl(String raw) {
    final sanitized = _sanitizePercent(raw.trim()).replaceAll(' ', '%20');
    final uri = Uri.tryParse(sanitized);
    if (uri == null || !isAllowed(uri)) return null;
    return uri.path.endsWith('/') ? uri : uri.replace(path: '${uri.path}/');
  }

  static String? securityWarning(Uri uri) => uri.scheme == 'http'
      ? 'HTTP разрешён только для localhost и локальной сети. Данные WebDAV передаются без TLS.'
      : null;

  static bool isAllowed(Uri uri) {
    if (!uri.hasAuthority || uri.host.isEmpty || uri.userInfo.isNotEmpty ||
        uri.hasQuery || uri.hasFragment ||
        !(uri.scheme == 'https' || (uri.scheme == 'http' && _isLocalHost(uri.host)))) {
      return false;
    }
    try {
      _pathSegments(uri);
      return true;
    } on FormatException {
      return false;
    }
  }

  static bool _isLocalHost(String source) {
    final host = source.toLowerCase();
    if (host == 'localhost' ||
        host.endsWith('.localhost') ||
        host.endsWith('.local')) {
      return true;
    }
    final address = InternetAddress.tryParse(host);
    if (address == null) return false;
    if (address.type == InternetAddressType.IPv4) {
      final parts = address.address.split('.').map(int.parse).toList();
      return parts[0] == 10 ||
          parts[0] == 127 ||
          parts[0] == 192 && parts[1] == 168 ||
          parts[0] == 172 && parts[1] >= 16 && parts[1] <= 31 ||
          parts[0] == 169 && parts[1] == 254;
    }
    return host == '::1' ||
        host.startsWith('fe8') ||
        host.startsWith('fe9') ||
        host.startsWith('fea') ||
        host.startsWith('feb') ||
        host.startsWith('fc') ||
        host.startsWith('fd');
  }

  static String relativePath(Uri base, String href) {
    final uri = Uri.parse(_sanitizePercent(href.trim()).replaceAll(' ', '%20'));
    if (uri.hasQuery || uri.hasFragment || uri.userInfo.isNotEmpty ||
        !uri.path.startsWith('/') ||
        (uri.hasAuthority || uri.hasScheme) &&
            (uri.scheme != base.scheme || uri.host != base.host ||
                uri.port != base.port)) {
      throw const FormatException('Ответ WebDAV содержит ссылку вне хранилища');
    }
    // pathSegments are decoded once by Uri. Reject decoded separators and
    // verify the actual base prefix, never merely its number of segments.
    final prefix = _pathSegments(base);
    final target = _pathSegments(uri);
    if (target.length < prefix.length) {
      throw const FormatException('Ответ WebDAV содержит ссылку вне хранилища');
    }
    for (var index = 0; index < prefix.length; index++) {
      if (target[index] != prefix[index]) {
        throw const FormatException('Ответ WebDAV содержит ссылку вне хранилища');
      }
    }
    return target.skip(prefix.length).join('/');
  }

  static List<String> _pathSegments(Uri uri) {
    final segments = [...uri.pathSegments];
    if (segments.isNotEmpty && segments.last.isEmpty) segments.removeLast();
    _validateSegments(segments);
    return segments;
  }

  static void _validateSegments(List<String> segments) {
    for (final segment in segments) {
      if (segment.isEmpty || segment == '.' || segment == '..' ||
          segment.contains('/') || segment.codeUnits.contains(92) ||
          segment.codeUnits.any((unit) => unit < 32 || unit == 127)) {
        throw const FormatException('Недопустимый сегмент пути WebDAV');
      }
    }
  }

  static String childUrl(Uri base, String path) {
    if (path.isEmpty) return base.toString();
    final segments = path.split('/');
    final directory = segments.last.isEmpty;
    if (directory) segments.removeLast();
    if (segments.isEmpty) {
      throw const FormatException('Недопустимый путь WebDAV');
    }
    _validateSegments(segments);
    final encoded = segments.map(Uri.encodeComponent).join('/');
    return base.resolve(directory ? '$encoded/' : encoded).toString();
  }

  static String _sanitizePercent(String value) =>
      value.replaceAllMapped(RegExp(r'%(?![0-9a-fA-F]{2})'), (_) => '%25');
}

class WebDavEntry {
  const WebDavEntry({
    required this.path,
    required this.isDirectory,
    required this.modifiedAt,
    required this.size,
    this.etag,
    this.sizeKnown = true,
  });
  final String path;
  final bool isDirectory;
  final DateTime modifiedAt;
  final int size;
  final bool sizeKnown;
  final String? etag;
}

class WebDavQuota {
  const WebDavQuota({this.availableBytes, this.usedBytes});
  final int? availableBytes;
  final int? usedBytes;
}

class WebDavListingCancelled implements Exception {
  const WebDavListingCancelled();
}

class WebDavClient {
  WebDavClient(WebDavCredentials credentials,{bool? bodylessMetadata})
    : bodylessMetadata=bodylessMetadata??usesBodylessMetadata(credentials.baseUrl),
      _base = _validatedBase(credentials.baseUrl),
      _dio = Dio(
        BaseOptions(
          connectTimeout: const Duration(seconds: 20),
          receiveTimeout: const Duration(minutes: 2),
          sendTimeout: const Duration(minutes: 2),
          // Do not let a server redirect a Basic-authenticated DAV request
          // to a different host, port or path. Configure the final URL explicitly.
          followRedirects: false,
          headers: {
            'Authorization':
                'Basic ${base64Encode(utf8.encode('${credentials.username}:${credentials.password}'))}',
          },
        ),
      ) {
    final warning = WebDavPathCodec.securityWarning(_base);
    if (warning != null) AppLog.warning('WebDAV', warning);
    AppLog.info('WebDAV', 'Клиент настроен: ${_displayUri(_base)}');
    _dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          AppLog.debug(
            'WebDAV',
            '→ ${options.method} ${_displayUri(options.uri)}',
          );
          handler.next(options);
        },
        onResponse: (response, handler) {
          AppLog.debug(
            'WebDAV',
            '← ${response.statusCode} ${response.requestOptions.method} ${_displayUri(response.requestOptions.uri)}',
          );
          handler.next(response);
        },
        onError: (error, handler) {
          AppLog.error(
            'WebDAV',
            'Сетевая ошибка ${error.requestOptions.method} ${_displayUri(error.requestOptions.uri)}; HTTP ${error.response?.statusCode ?? 'нет ответа'}',
            error.message,
          );
          handler.next(error);
        },
      ),
    );
  }

  /// Mail.ru's documented DAV endpoint and its legacy hostname support an
  /// empty PROPFIND body, as used by Remotely Save. Other providers keep the
  /// existing explicit-property request unless explicitly configured.
  static bool usesBodylessMetadata(Uri uri)=>uri.scheme=='https'&&
    const {'webdav.mail.ru','webdav.cloud.mail.ru'}.contains(uri.host.toLowerCase());

  final bool bodylessMetadata;
  final Uri _base;
  static Uri _validatedBase(Uri uri) {
    if (!WebDavPathCodec.isAllowed(uri)) {
      // Do not interpolate a rejected URL; it might itself contain credentials.
      throw ArgumentError('Недопустимый URL WebDAV. Используйте HTTPS, без встроенного логина, пароля, параметров и фрагмента.');
    }
    return uri.path.endsWith('/') ? uri : uri.replace(path: '${uri.path}/');
  }

  final Dio _dio;

  Future<WebDavQuota> quota() async {
    final response = await _dio.request<String>(
      _base.toString(),
      options: Options(
        method: 'PROPFIND',
        headers: {'Depth': '0', 'Content-Type': 'application/xml'},
        responseType: ResponseType.plain,
        validateStatus: (status) => status == 207,
      ),
      data:
          '<?xml version="1.0"?><d:propfind xmlns:d="DAV:"><d:prop><d:quota-available-bytes/><d:quota-used-bytes/></d:prop></d:propfind>',
    );
    final xml = XmlDocument.parse(response.data ?? '');
    String? value(String name) =>
        xml.findAllElements(name, namespace: 'DAV:').firstOrNull?.innerText;
    return WebDavQuota(
      availableBytes: int.tryParse(value('quota-available-bytes') ?? ''),
      usedBytes: int.tryParse(value('quota-used-bytes') ?? ''),
    );
  }

  /// Validate only the configured collection. No recursive listing, downloads
  /// or writes, so a denied root can be distinguished from a denied child.
  Future<void> probeRoot() async {
    final response = await _propfind(_base.toString(), '0');
    final entries = _parseEntries(response.data ?? '');
    if (entries.length != 1 || entries.single.path.isNotEmpty ||
        !entries.single.isDirectory) {
      throw const FormatException('WebDAV не подтвердил указанную папку');
    }
  }

  /// Confirm both the selected collection and the right to list its children.
  /// The actual sync will traverse the tree once, not once for validation and again for sync.
  Future<void> probeVaultAccess() async {
    await probeRoot();
    await _listDirectory('');
  }

  /// Releases the temporary HTTP client after a connection check.
  void close() => _dio.close(force: true);

  Future<List<WebDavEntry>> listTree({bool Function()? stopRequested}) async {
    AppLog.info(
      'WebDAV',
      'Начато рекурсивное чтение дерева через PROPFIND Depth: 1',
    );
    final result = <WebDavEntry>[];
    final pending = <String>[''];
    final visited = <String>{};
    while (pending.isNotEmpty) {
      if(stopRequested?.call()==true)throw const WebDavListingCancelled();
      final batch = pending.take(6).toList(growable: false);
      pending.removeRange(0, batch.length);
      final directories = batch.where(visited.add).toList(growable: false);
      final batches = await Future.wait(directories.map(_listDirectory));
      // A partial traversal is never a valid remote snapshot. Wait for this
      // bounded batch, then stop before launching another set of requests.
      if(stopRequested?.call()==true)throw const WebDavListingCancelled();
      for (var index = 0; index < directories.length; index++) {
        final directory = directories[index];
        for (final entry in batches[index]) {
          if (entry.path == directory || entry.path.isEmpty) continue;
          if (_ignoredTree(entry.path)) continue;
          result.add(entry);
          if (entry.isDirectory && !visited.contains(entry.path)) {
            pending.add(entry.path);
          }
        }
      }
    }
    AppLog.info('WebDAV', 'Дерево получено: ${result.length} объектов');
    return result;
  }

  bool _ignoredTree(String path) =>
      path == '.obsidian' ||
      path.startsWith('.obsidian/') ||
      path.contains('/.obsidian/') ||
      path == '.git' ||
      path.startsWith('.git/') ||
      path == '.trash' ||
      path.startsWith('.trash/');

  Future<List<WebDavEntry>> _listDirectory(String directory) async {
    final response = await _propfind(
      directory.isEmpty ? _base.toString() : _url('$directory/'),
      '1',
    );
    final entries = _parseEntries(response.data ?? '');
    final prefix=directory.isEmpty?'':'$directory/';
    for(final entry in entries){
      if(entry.path==directory){
        if(!entry.isDirectory)throw const FormatException('WebDAV не подтвердил тип запрошенной папки');
        continue;
      }
      if(!entry.path.startsWith(prefix)||entry.path.substring(prefix.length).isEmpty||
          entry.path.substring(prefix.length).contains('/')){
        throw const FormatException('WebDAV вернул ресурс за пределами запрошенной папки или глубины; синхронизация остановлена');
      }
    }
    AppLog.debug('WebDAV', 'Каталог /$directory: ${entries.length} объектов');
    return entries;
  }

  static const _metadataXml = '<?xml version="1.0"?><d:propfind xmlns:d="DAV:"><d:prop><d:getetag/><d:getlastmodified/><d:getcontentlength/><d:resourcetype/></d:prop></d:propfind>';

  /// An empty PROPFIND body requests all properties under RFC 4918 §9.1.
  /// Use the same read-only request form as Remotely Save on Mail.ru.
  Options _metadataOptions(String depth,{bool allowMissing=false})=>Options(
    method:'PROPFIND',
    headers:bodylessMetadata
      ? {'Depth':depth,'Accept':'text/plain,application/xml','Cache-Control':'no-cache'}
      : {'Depth':depth,'Content-Type':'application/xml'},
    responseType:ResponseType.plain,
    validateStatus:(status)=>status==207||(allowMissing&&status==404),
  );

  String? get _metadataBody=>bodylessMetadata?null:_metadataXml;

  Future<Response<String>> _propfind(String url, String depth) async {
    final Response<String> response;
    try {
      response = await _dio.request<String>(
        url,
        options: _metadataOptions(depth),
        data: _metadataBody,
      );
    } on DioException catch (error, stack) {
      final status = error.response?.statusCode;
      if (status != null && status >= 300 && status < 400) {
        Error.throwWithStackTrace(WebDavDirectoryReadException(
          'HTTP $status · PROPFIND · Depth: $depth\n'
          '${_displayUri(error.requestOptions.uri)}\n'
          'Сервер перенаправляет запрос. Автоматический переход отключён для защиты учётных данных. Укажите конечный адрес WebDAV.',
        ), stack);
      }
      // Keep other status codes as DioException so synchronization's retry policy
      // still sees HTTP 408, 429 and 5xx.
      if (status != 403) rethrow;
      final contentType = (error.response?.headers['content-type'] ?? const <String>[])
          .join(' ').toLowerCase();
      final format = contentType.contains('html') ? 'HTML'
          : contentType.contains('xml') ? 'XML'
          : contentType.contains('json') ? 'JSON'
          : 'неизвестный формат';
      const hint = 'Сервер запретил запрос. Это не обязательно ошибка синтаксиса. '
          'Проверьте доступ к указанной папке и сеть (Wi-Fi/VPN).';
      Error.throwWithStackTrace(
        WebDavDirectoryReadException(
          'HTTP $status · PROPFIND · Depth: $depth · $format\n'
          '${_displayUri(error.requestOptions.uri)}\n$hint',
        ),
        stack,
      );
    }
    return response;
  }

  Future<WebDavEntry?> entry(String path) async {
    final response = await _dio.request<String>(
      _url(path),
      options: _metadataOptions('0',allowMissing:true),
      data: _metadataBody,
    );
    if (response.statusCode == 404) return null;
    final entries = _parseEntries(response.data ?? '');
    final expected=path.endsWith('/')?path.substring(0,path.length-1):path;
    if(entries.length!=1||entries.single.path!=expected){
      throw const FormatException('WebDAV не подтвердил запрошенный ресурс; ответ Depth: 0 не соответствует запросу');
    }
    return entries.single;
  }

  List<WebDavEntry> _parseEntries(String source) {
    if (source.trim().isEmpty) {
      throw const FormatException('Пустой ответ WebDAV 207; синхронизация остановлена');
    }
    final xml = XmlDocument.parse(source);
    final root = xml.rootElement;
    if (root.name.local != 'multistatus' || root.name.namespaceUri != 'DAV:') {
      throw const FormatException('Некорректный ответ WebDAV 207');
    }
    final entries = <WebDavEntry>[];
    final seen=<String>{};
    final responses = root.findElements('response', namespace: 'DAV:').toList();
    if (responses.isEmpty) {
      throw const FormatException('Ответ WebDAV 207 не содержит ресурсов');
    }
    for (final item in responses) {
      final href = item.getElement('href', namespace: 'DAV:')?.innerText;
      if (href == null || href.trim().isEmpty) {
        throw const FormatException('Ответ WebDAV не содержит путь ресурса');
      }
      final path = WebDavPathCodec.relativePath(_base, href);
      if(!seen.add(path)){
        throw const FormatException('WebDAV вернул повторяющиеся адреса ресурсов; синхронизация остановлена');
      }
      final directStatus = item.getElement('status', namespace: 'DAV:')?.innerText;
      if (directStatus != null && !_successfulDavStatus(directStatus)) {
        throw const FormatException('WebDAV вернул неполный список ресурсов; синхронизация остановлена');
      }
      // A multistatus may put unsupported optional properties in a 404
      // propstat and the resource type/content length in a successful one.
      final properties = <XmlElement>[];
      for (final propstat in item.findElements('propstat', namespace: 'DAV:')) {
        final status = propstat.getElement('status', namespace: 'DAV:')?.innerText;
        if (status == null) {
          throw const FormatException('Отсутствует статус свойств WebDAV');
        }
        if (!_successfulDavStatus(status)) continue;
        final prop = propstat.getElement('prop', namespace: 'DAV:');
        if (prop != null) properties.add(prop);
      }
      XmlElement? property(String name) => properties
          .map((prop) => prop.getElement(name, namespace: 'DAV:'))
          .whereType<XmlElement>()
          .firstOrNull;
      final resourceType = property('resourcetype');
      if (resourceType == null) {
        throw const FormatException('WebDAV не подтвердил тип ресурса; синхронизация остановлена');
      }
      final isDirectory = resourceType
          .findAllElements('collection', namespace: 'DAV:')
          .isNotEmpty;
      final modified = _parseModified(property('getlastmodified')?.innerText);
      final size = int.tryParse(property('getcontentlength')?.innerText ?? '');
      entries.add(
        WebDavEntry(
          path: path,
          isDirectory: isDirectory,
          modifiedAt: modified,
          size: size ?? 0,
          sizeKnown: size != null,
          etag: _nonempty(property('getetag')?.innerText),
        ),
      );
    }
    return entries;
  }

  static bool _successfulDavStatus(String source) =>
      RegExp(r'^HTTP/[^\s]+\s+2\d\d(?:\s|$)').hasMatch(source.trim());

  static DateTime _parseModified(String? value) {
    final iso = DateTime.tryParse(value ?? '');
    if (iso != null) return iso.toUtc();
    try {
      return HttpDate.parse(value ?? '').toUtc();
    } on FormatException {
      return DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
    } on HttpException {
      return DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
    }
  }

  static String? _nonempty(String? value) {
    final trimmed = value?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }

  Future<Uint8List> download(String path) async {
    final response = await _dio.get<List<int>>(
      _url(path),
      options: Options(responseType: ResponseType.bytes),
    );
    final bytes = Uint8List.fromList(response.data ?? const []);
    AppLog.info('WebDAV', 'Скачан $path (${bytes.length} байт)');
    return bytes;
  }

  Future<String?> upload(
    String path,
    Uint8List bytes, {
    String? expectedEtag,
  }) async {
    final response = await _dio.put<void>(
      _url(path),
      data: Stream.value(bytes),
      options: Options(
        headers: {
          'Content-Type': 'application/octet-stream',
          'If-Match': ?expectedEtag,
          if (expectedEtag == null) 'If-None-Match': '*',
        },
        validateStatus: (status) =>
            status != null && (status >= 200 && status < 300 || status == 412),
      ),
    );
    if (response.statusCode == 412) throw WebDavPreconditionFailed(path);
    var etag = response.headers.value('etag');
    etag ??= (await entry(path))?.etag;
    AppLog.info(
      'WebDAV',
      'Отправлен $path (${bytes.length} байт), HTTP ${response.statusCode}, ETag ${etag == null ? 'не получен' : 'обновлён'}',
    );
    return etag;
  }

  Future<void> createDirectory(String path) async {
    await _dio.request<void>(
      _url(path),
      options: Options(
        method: 'MKCOL',
        validateStatus: (status) => status == 201 || status == 405,
      ),
    );
    AppLog.debug('WebDAV', 'Каталог готов: $path');
  }

  Future<void> move(String from, String to, {String? expectedEtag}) async {
    final response = await _dio.request<void>(
      _url(from),
      options: Options(
        method: 'MOVE',
        headers: {
          'Destination': _url(to),
          'Overwrite': 'F',
          'If-Match': ?expectedEtag,
        },
        validateStatus: (status) =>
            status != null && (status >= 200 && status < 300 || status == 412),
      ),
    );
    if (response.statusCode == 412) throw WebDavPreconditionFailed(from);
    AppLog.info('WebDAV', 'Перемещён $from → $to');
  }

  Future<void> delete(String path, {String? expectedEtag}) async {
    final response = await _dio.delete<void>(
      _url(path),
      options: Options(
        headers: {'If-Match': ?expectedEtag},
        validateStatus: (status) =>
            status != null &&
            (status >= 200 && status < 300 || status == 404 || status == 412),
      ),
    );
    if (response.statusCode == 412) throw WebDavPreconditionFailed(path);
    AppLog.info(
      'WebDAV',
      'Удалён удалённый объект $path (HTTP ${response.statusCode})',
    );
  }

  String _url(String path) => WebDavPathCodec.childUrl(_base, path);

  static String _displayUri(Uri uri) {
    final port = uri.hasPort ? ':${uri.port}' : '';
    return '${uri.scheme}://${uri.host}$port${uri.path}';
  }
}

class WebDavDirectoryReadException implements Exception {
  const WebDavDirectoryReadException(this.message);
  final String message;

  @override
  String toString() => message;
}

class WebDavPreconditionFailed implements Exception {
  const WebDavPreconditionFailed(this.path);
  final String path;
  @override
  String toString() => 'Remote file changed: $path';
}

extension _FirstOrNull<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;
}
