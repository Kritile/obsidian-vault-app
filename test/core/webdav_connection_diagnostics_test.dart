import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/core/sync/webdav_client.dart';

void main() {
  test('downloads never follow a redirect outside the configured WebDAV origin', () async {
    final destination=await HttpServer.bind(InternetAddress.loopbackIPv4,0);
    final source=await HttpServer.bind(InternetAddress.loopbackIPv4,0);
    addTearDown(()=>destination.close(force:true));
    addTearDown(()=>source.close(force:true));
    var redirected=0;
    destination.listen((request) async {
      redirected++;
      await request.drain<void>();
      request.response.write('unexpected');
      await request.response.close();
    });
    source.listen((request) async {
      await request.drain<void>();
      request.response.statusCode=HttpStatus.found;
      request.response.headers.set(HttpHeaders.locationHeader,'http://127.0.0.1:${destination.port}/outside');
      await request.response.close();
    });
    final client=WebDavClient(WebDavCredentials(
      baseUrl:Uri.parse('http://127.0.0.1:${source.port}/vault/'),username:'test-user',password:'test-secret'));
    addTearDown(client.close);
    await expectLater(client.download('note.md'),throwsA(anything));
    expect(redirected,0);
  });

  test('root redirect reports method and status without returning private redirect URL', () async {
    final server=await HttpServer.bind(InternetAddress.loopbackIPv4,0);
    addTearDown(()=>server.close(force:true));
    server.listen((request) async {
      await request.drain<void>();
      request.response.statusCode=HttpStatus.temporaryRedirect;
      request.response.headers.set(HttpHeaders.locationHeader,'http://127.0.0.1:1/private?token=dummy');
      await request.response.close();
    });
    final client=WebDavClient(WebDavCredentials(
      baseUrl:Uri.parse('http://127.0.0.1:${server.port}/vault/'),username:'test-user',password:'test-secret'));
    addTearDown(client.close);
    await expectLater(client.probeRoot(),throwsA(predicate<Object>((error) {
      final message=error.toString();
      return message.contains('HTTP 307') && message.contains('PROPFIND') &&
        message.contains('Depth: 0') && message.contains('перенаправ') &&
        !message.contains('dummy') && !message.contains('test-secret');
    })));
  });

  test('403 on the vault root reports method, scope and status without secrets', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      await request.drain<void>();
      request.response.statusCode = HttpStatus.forbidden;
      request.response.headers.contentType = ContentType.html;
      request.response.write('<html>private-server-body</html>');
      await request.response.close();
    });
    final client = WebDavClient(WebDavCredentials(
      baseUrl: Uri.parse('http://127.0.0.1:${server.port}/vault/'),
      username: 'test-user',
      password: 'test-secret',
    ));

    await expectLater(
      client.listTree(),
      throwsA(predicate<Object>((error) {
        final message = error.toString();
        return message.contains('HTTP 403') &&
            message.contains('PROPFIND') &&
            message.contains('/vault/') &&
            message.contains('Depth: 1') &&
            message.contains('HTML') &&
            !message.contains('private-server-body') &&
            !message.contains('test-user') &&
            !message.contains('test-secret') &&
            !message.contains('DioException');
      })),
    );
  });

  test('403 on a nested directory identifies the failing directory', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      await request.drain<void>();
      if (request.uri.path == '/vault/') {
        request.response.statusCode = 207;
        request.response.headers.contentType = ContentType('application', 'xml');
        request.response.write('''
<d:multistatus xmlns:d="DAV:">
  <d:response>
    <d:href>/vault/locked/</d:href>
    <d:propstat><d:prop><d:resourcetype><d:collection/></d:resourcetype></d:prop><d:status>HTTP/1.1 200 OK</d:status></d:propstat>
  </d:response>
</d:multistatus>''');
      } else {
        request.response.statusCode = HttpStatus.forbidden;
      }
      await request.response.close();
    });
    final client = WebDavClient(WebDavCredentials(
      baseUrl: Uri.parse('http://127.0.0.1:${server.port}/vault/'),
      username: 'test-user',
      password: 'test-secret',
    ));

    await expectLater(
      client.listTree(),
      throwsA(predicate<Object>((error) {
        final message = error.toString();
        return message.contains('HTTP 403') &&
            message.contains('PROPFIND') &&
            message.contains('/vault/locked/');
      })),
    );
  });
}
