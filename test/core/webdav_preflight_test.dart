import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/core/sync/webdav_client.dart';

void main() {
  test('connection probe checks only the configured root collection', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final requests = <String>[];
    server.listen((request) async {
      await request.drain<void>();
      requests.add('${request.method} ${request.uri.path} ${request.headers.value('depth')}');
      request.response.statusCode = 207;
      request.response.headers.contentType = ContentType('application','xml');
      request.response.write('''
<d:multistatus xmlns:d="DAV:"><d:response><d:href>/vault/</d:href>
<d:propstat><d:prop><d:resourcetype><d:collection/></d:resourcetype></d:prop>
<d:status>HTTP/1.1 200 OK</d:status></d:propstat></d:response></d:multistatus>''');
      await request.response.close();
    });
    final client = WebDavClient(WebDavCredentials(baseUrl: Uri.parse('http://127.0.0.1:${server.port}/vault/'), username:'u', password:'p'));
    await client.probeRoot();
    expect(requests, ['PROPFIND /vault/ 0']);
  });

  test('forbidden preflight identifies HTTP 403 and Depth 0, not nested traversal', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      await request.drain<void>();
      request.response.statusCode = 403;
      request.response.headers.contentType = ContentType.html;
      request.response.write('<html>do not display response body</html>');
      await request.response.close();
    });
    final client = WebDavClient(WebDavCredentials(baseUrl: Uri.parse('http://127.0.0.1:${server.port}/vault/'), username:'u', password:'p'));
    await expectLater(client.probeRoot(), throwsA(predicate<Object>((error) {
      final text=error.toString();
      return text.contains('HTTP 403') && text.contains('Depth: 0') &&
          text.contains('/vault/') && !text.contains('do not display response body');
    })));
  });

  test('207 for a file cannot validate it as a vault collection', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      await request.drain<void>();
      request.response.statusCode = 207;
      request.response.headers.contentType = ContentType('application','xml');
      request.response.write('''
<d:multistatus xmlns:d="DAV:"><d:response><d:href>/vault/</d:href>
<d:propstat><d:prop><d:resourcetype/></d:prop>
<d:status>HTTP/1.1 200 OK</d:status></d:propstat></d:response></d:multistatus>''');
      await request.response.close();
    });
    final client = WebDavClient(WebDavCredentials(baseUrl: Uri.parse('http://127.0.0.1:${server.port}/vault/'), username:'u', password:'p'));
    await expectLater(client.probeRoot(), throwsA(isA<FormatException>()));
  });
}
