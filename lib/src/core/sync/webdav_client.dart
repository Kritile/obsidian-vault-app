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
    if (uri == null ||
        !uri.hasAuthority ||
        (uri.scheme != 'https' && uri.scheme != 'http')) {
      return null;
    }
    if (uri.scheme == 'http' && !_isLocalHost(uri.host)) return null;
    return uri.path.endsWith('/') ? uri : uri.replace(path: '${uri.path}/');
  }

  static String? securityWarning(Uri uri) => uri.scheme == 'http'
      ? 'HTTP разрешён только для localhost и локальной сети. Данные WebDAV передаются без TLS.'
      : null;

  static bool isAllowed(Uri uri) =>
      uri.scheme == 'https' || (uri.scheme == 'http' && _isLocalHost(uri.host));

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
    final baseSegments = base.pathSegments
        .where((part) => part.isNotEmpty)
        .length;
    // Uri.pathSegments are already percent-decoded. Decoding them a second time
    // breaks valid Obsidian names such as "Кетопрофен 2.5%.md".
    return uri.pathSegments
        .skip(baseSegments)
        .where((part) => part.isNotEmpty)
        .join('/');
  }

  static String childUrl(Uri base, String path) {
    final encoded = path.split('/').map(Uri.encodeComponent).join('/');
    return base.resolve(encoded).toString();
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

class WebDavClient {
  WebDavClient(WebDavCredentials credentials)
    : _base = credentials.baseUrl.path.endsWith('/')
          ? credentials.baseUrl
          : credentials.baseUrl.replace(path: '${credentials.baseUrl.path}/'),
      _dio = Dio(
        BaseOptions(
          connectTimeout: const Duration(seconds: 20),
          receiveTimeout: const Duration(minutes: 2),
          sendTimeout: const Duration(minutes: 2),
          headers: {
            'Authorization':
                'Basic ${base64Encode(utf8.encode('${credentials.username}:${credentials.password}'))}',
          },
        ),
      ) {
    if (!WebDavPathCodec.isAllowed(_base)) {
      throw ArgumentError.value(
        _base,
        'baseUrl',
        'Публичный WebDAV должен использовать HTTPS',
      );
    }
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

  final Uri _base;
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

  Future<List<WebDavEntry>> listTree() async {
    AppLog.info(
      'WebDAV',
      'Начато рекурсивное чтение дерева через PROPFIND Depth: 1',
    );
    final result = <WebDavEntry>[];
    final pending = <String>[''];
    final visited = <String>{};
    while (pending.isNotEmpty) {
      final batch = pending.take(6).toList(growable: false);
      pending.removeRange(0, batch.length);
      final directories = batch.where(visited.add).toList(growable: false);
      final batches = await Future.wait(directories.map(_listDirectory));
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
    final Response<String> response;
    try {
      response = await _dio.request<String>(
        directory.isEmpty ? _base.toString() : _url('$directory/'),
        options: Options(
          method: 'PROPFIND',
          headers: {'Depth': '1', 'Content-Type': 'application/xml'},
          responseType: ResponseType.plain,
          validateStatus: (status) => status == 207,
        ),
        data:
            '<?xml version="1.0"?><d:propfind xmlns:d="DAV:"><d:prop><d:getetag/><d:getlastmodified/><d:getcontentlength/><d:resourcetype/></d:prop></d:propfind>',
      );
    } on DioException catch (error, stack) {
      final status = error.response?.statusCode;
      if (status == null) rethrow;
      final contentType = (error.response?.headers['content-type'] ?? const <String>[])
          .join(' ').toLowerCase();
      final format = contentType.contains('html') ? 'HTML'
          : contentType.contains('xml') ? 'XML'
          : contentType.contains('json') ? 'JSON'
          : 'неизвестный формат';
      final hint = switch (status) {
        401 => 'Сервер не принял авторизацию. Проверьте логин и пароль приложения.',
        403 => 'Сервер запретил запрос. Это не обязательно ошибка синтаксиса. Проверьте доступ к указанной папке и сеть (Wi-Fi/VPN).',
        404 => 'Сервер не нашёл папку. Проверьте полный адрес WebDAV.',
        _ => 'Сервер не смог вернуть список папки.',
      };
      Error.throwWithStackTrace(
        WebDavDirectoryReadException(
          'HTTP $status · PROPFIND · Depth: 1 · $format\n'
          '${_displayUri(error.requestOptions.uri)}\n$hint',
        ),
        stack,
      );
    }
    final entries = _parseEntries(response.data ?? '');
    AppLog.debug('WebDAV', 'Каталог /$directory: ${entries.length} объектов');
    return entries;
  }

  Future<WebDavEntry?> entry(String path) async {
    final response = await _dio.request<String>(
      _url(path),
      options: Options(
        method: 'PROPFIND',
        headers: {'Depth': '0', 'Content-Type': 'application/xml'},
        responseType: ResponseType.plain,
        validateStatus: (status) => status == 207 || status == 404,
      ),
      data:
          '<?xml version="1.0"?><d:propfind xmlns:d="DAV:"><d:prop><d:getetag/><d:getlastmodified/><d:getcontentlength/><d:resourcetype/></d:prop></d:propfind>',
    );
    if (response.statusCode == 404) return null;
    final entries = _parseEntries(response.data ?? '');
    return entries.where((item) => item.path == path).firstOrNull;
  }

  List<WebDavEntry> _parseEntries(String source) {
    if (source.trim().isEmpty) return const [];
    final xml = XmlDocument.parse(source);
    final entries = <WebDavEntry>[];
    for (final item in xml.findAllElements('response', namespace: 'DAV:')) {
      final href = item.getElement('href', namespace: 'DAV:')?.innerText;
      if (href == null) continue;
      final path = WebDavPathCodec.relativePath(_base, href);
      if (path.isEmpty) continue;
      final property = item
          .findAllElements('prop', namespace: 'DAV:')
          .firstOrNull;
      if (property == null) continue;
      final isDirectory = property
          .findAllElements('collection', namespace: 'DAV:')
          .isNotEmpty;
      final rawModified =
          property.getElement('getlastmodified', namespace: 'DAV:')?.innerText;
      final modified = _parseModified(rawModified);
      final size = int.tryParse(
        property.getElement('getcontentlength', namespace: 'DAV:')?.innerText ?? '',
      );
      entries.add(
        WebDavEntry(
          path: path,
          isDirectory: isDirectory,
          modifiedAt: modified,
          size: size ?? 0,
          sizeKnown: size != null,
          etag: _nonempty(property.getElement('getetag', namespace: 'DAV:')?.innerText),
        ),
      );
    }
    return entries;
  }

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
