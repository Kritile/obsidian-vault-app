import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/core/sync/webdav_client.dart';

void main() {
  test('Depth 0 response with unrelated resource must not mean a missing file',()async{
    final server=await HttpServer.bind(InternetAddress.loopbackIPv4,0);
    addTearDown(()=>server.close(force:true));
    server.listen((request)async{
      await request.drain<void>();
      request.response.statusCode=207;
      request.response.write('<d:multistatus xmlns:d="DAV:"><d:response><d:href>/vault/other.md</d:href><d:propstat><d:prop><d:resourcetype/></d:prop><d:status>HTTP/1.1 200 OK</d:status></d:propstat></d:response></d:multistatus>');
      await request.response.close();
    });
    final client=WebDavClient(WebDavCredentials(baseUrl:Uri.parse('http://127.0.0.1:${server.port}/vault/'),username:'u',password:'p'));
    addTearDown(client.close);
    await expectLater(client.entry('wanted.md'),throwsA(isA<FormatException>()));
  });

  test('Depth 1 must not include siblings or deeper descendants of the requested directory',()async{
    for(final wrong in ['/vault/outside.md','/vault/Area/deeper/hidden.md']){
      final server=await HttpServer.bind(InternetAddress.loopbackIPv4,0);
      addTearDown(()=>server.close(force:true));
      String row(String path,{bool directory=false})=>'<d:response><d:href>$path</d:href><d:propstat><d:prop><d:resourcetype>${directory?'<d:collection/>':''}</d:resourcetype></d:prop><d:status>HTTP/1.1 200 OK</d:status></d:propstat></d:response>';
      server.listen((request)async{
        await request.drain<void>();
        final path=request.uri.path;
        final rows=path=='/vault/'?[row(path,directory:true),row('/vault/Area/',directory:true)]:[row(path,directory:true),row(wrong)];
        request.response.statusCode=207;
        request.response.write('<d:multistatus xmlns:d="DAV:">${rows.join()}</d:multistatus>');
        await request.response.close();
      });
      final client=WebDavClient(WebDavCredentials(baseUrl:Uri.parse('http://127.0.0.1:${server.port}/vault/'),username:'u',password:'p'));
      addTearDown(client.close);
      await expectLater(client.listTree(),throwsA(isA<FormatException>()),reason:wrong);
    }
  });

  test('duplicate normalized hrefs cannot masquerade as two different resources',()async{
    final server=await HttpServer.bind(InternetAddress.loopbackIPv4,0);
    addTearDown(()=>server.close(force:true));
    server.listen((request)async{
      await request.drain<void>();
      String row(String href)=>'<d:response><d:href>$href</d:href><d:propstat><d:prop><d:resourcetype/></d:prop><d:status>HTTP/1.1 200 OK</d:status></d:propstat></d:response>';
      request.response.statusCode=207;
      request.response.write('<d:multistatus xmlns:d="DAV:">${row('/vault/a.md')}${row('/vault/%61.md')}</d:multistatus>');
      await request.response.close();
    });
    final client=WebDavClient(WebDavCredentials(baseUrl:Uri.parse('http://127.0.0.1:${server.port}/vault/'),username:'u',password:'p'));
    addTearDown(client.close);
    await expectLater(client.listTree(),throwsA(isA<FormatException>()));
  });


  final base = Uri.parse('https://cloud.example.com/users/pavel/vault/');

  test('stop during a directory batch aborts traversal instead of returning partial tree',()async{
    final server=await HttpServer.bind(InternetAddress.loopbackIPv4,0);
    addTearDown(()=>server.close(force:true));
    final paths=<String>[];
    var stop=false;
    server.listen((request)async{
      await request.drain<void>();
      final path=request.uri.path;paths.add(path);
      String folder(String name)=>'<d:response><d:href>$name</d:href><d:propstat><d:prop><d:resourcetype><d:collection/></d:resourcetype></d:prop><d:status>HTTP/1.1 200 OK</d:status></d:propstat></d:response>';
      final rows=path=='/vault/'?[folder(path),for(var i=0;i<8;i++)folder('/vault/d$i/')]:[folder(path)];
      if(path!='/vault/')stop=true;
      request.response.statusCode=207;
      request.response.headers.contentType=ContentType('application','xml');
      request.response.write('<d:multistatus xmlns:d="DAV:">${rows.join()}</d:multistatus>');
      await request.response.close();
    });
    final client=WebDavClient(WebDavCredentials(baseUrl:Uri.parse('http://127.0.0.1:${server.port}/vault/'),username:'u',password:'p'));
    addTearDown(client.close);
    await expectLater(client.listTree(stopRequested:()=>stop),throwsA(isA<WebDavListingCancelled>()));
    expect(paths,hasLength(7));
    expect(paths,isNot(contains('/vault/d6/')));
    expect(paths,isNot(contains('/vault/d7/')));
  });

  test('a WebDAV href must stay within the configured origin and vault', () {
    expect(
      WebDavPathCodec.relativePath(base, '/users/pavel/vault/Areas/Note.md'),
      'Areas/Note.md',
    );
    expect(
      WebDavPathCodec.relativePath(base,
          'https://cloud.example.com/users/pavel/vault/Areas/Note.md'),
      'Areas/Note.md',
    );
    expect(WebDavPathCodec.relativePath(base, '/users/pavel/vault/'), '');
    for (final href in [
      '/users/pavel/other/Note.md',
      '/users/pavel/vault2/Note.md',
      'https://other.example.com/users/pavel/vault/Note.md',
      'http://cloud.example.com/users/pavel/vault/Note.md',
      'https://cloud.example.com:8443/users/pavel/vault/Note.md',
      '/users/pavel/vault/Area%2FNote.md',
      '/users/pavel/vault/Area%5CNote.md',
    ]) {
      expect(() => WebDavPathCodec.relativePath(base, href),
          throwsA(isA<FormatException>()), reason: href);
    }
  });

  test('child requests cannot escape the configured vault', () {
    expect(WebDavPathCodec.childUrl(base, 'Areas/Note.md'),
        'https://cloud.example.com/users/pavel/vault/Areas/Note.md');
    expect(WebDavPathCodec.childUrl(base, 'Areas/'),
        'https://cloud.example.com/users/pavel/vault/Areas/');
    for (final path in ['../Note.md', 'Area/../../Note.md', '/Note.md', 'Area//Note.md', r'Area\Note.md']) {
      expect(() => WebDavPathCodec.childUrl(base, path),
          throwsA(isA<FormatException>()), reason: path);
    }
  });

  test('a forbidden response within HTTP 207 aborts a tree scan', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      await request.drain<void>();
      request.response.statusCode = 207;
      request.response.headers.contentType = ContentType('application', 'xml');
      request.response.write('''
<d:multistatus xmlns:d="DAV:">
  <d:response><d:href>/vault/ok.md</d:href>
    <d:propstat><d:prop><d:resourcetype/></d:prop>
      <d:status>HTTP/1.1 200 OK</d:status></d:propstat>
  </d:response>
  <d:response><d:href>/vault/hidden.md</d:href>
    <d:status>HTTP/1.1 403 Forbidden</d:status>
  </d:response>
</d:multistatus>''');
      await request.response.close();
    });
    final client = WebDavClient(WebDavCredentials(
        baseUrl: Uri.parse('http://127.0.0.1:${server.port}/vault/'),
        username: 'test-user', password: 'test-secret'));
    await expectLater(client.listTree(), throwsA(isA<FormatException>()));
  });

  test('optional 404 metadata does not hide a successful file propstat', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      await request.drain<void>();
      request.response.statusCode = 207;
      request.response.headers.contentType = ContentType('application', 'xml');
      request.response.write('''
<d:multistatus xmlns:d="DAV:">
  <d:response><d:href>/vault/note.md</d:href>
    <d:propstat><d:prop><d:getetag/></d:prop>
      <d:status>HTTP/1.1 404 Not Found</d:status></d:propstat>
    <d:propstat><d:prop><d:resourcetype/><d:getcontentlength>15</d:getcontentlength></d:prop>
      <d:status>HTTP/1.1 200 OK</d:status></d:propstat>
  </d:response>
</d:multistatus>''');
      await request.response.close();
    });
    final client = WebDavClient(WebDavCredentials(
        baseUrl: Uri.parse('http://127.0.0.1:${server.port}/vault/'),
        username: 'test-user', password: 'test-secret'));
    final entries = await client.listTree();
    expect(entries.single.path, 'note.md');
    expect(entries.single.size, 15);
    expect(entries.single.sizeKnown, isTrue);
  });

  test('empty or non-WebDAV 207 bodies cannot masquerade as an empty vault', () async {
    for (final body in ['', '<html/>', '<d:multistatus xmlns:d="DAV:"/>']) {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) async {
        await request.drain<void>();
        request.response.statusCode = 207;
        request.response.write(body);
        await request.response.close();
      });
      final client = WebDavClient(WebDavCredentials(
          baseUrl: Uri.parse('http://127.0.0.1:${server.port}/vault/'),
          username: 'test-user', password: 'test-secret'));
      await expectLater(client.listTree(), throwsA(isA<FormatException>()));
    }
  });
}
