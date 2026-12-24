import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/core/sync/webdav_client.dart';

String folder(String path)=>'<d:response><d:href>$path</d:href><d:propstat><d:prop><d:resourcetype><d:collection/></d:resourcetype></d:prop><d:status>HTTP/1.1 200 OK</d:status></d:propstat></d:response>';
String file(String path)=>'<d:response><d:href>$path</d:href><d:propstat><d:prop><d:resourcetype/><d:getcontentlength>5</d:getcontentlength><d:getetag>&quot;revision&quot;</d:getetag></d:prop><d:status>HTTP/1.1 200 OK</d:status></d:propstat></d:response>';

void main(){
  test('bodyless metadata is selected only on exact HTTPS Mail.ru DAV hosts',(){
    expect(WebDavClient.usesBodylessMetadata(Uri.parse('https://webdav.mail.ru/vault/')),isTrue);
    expect(WebDavClient.usesBodylessMetadata(Uri.parse('https://webdav.cloud.mail.ru/vault/')),isTrue);
    expect(WebDavClient.usesBodylessMetadata(Uri.parse('https://webdav.mail.ru.example/vault/')),isFalse);
    expect(WebDavClient.usesBodylessMetadata(Uri.parse('http://webdav.mail.ru/vault/')),isFalse);
  });
  test('Mail.ru-compatible metadata sends bodyless PROPFIND for probe, listing and exact entry',()async{
    final server=await HttpServer.bind(InternetAddress.loopbackIPv4,0);
    addTearDown(()=>server.close(force:true));
    final requests=<String>[];
    server.listen((request)async{
      final body=await request.expand((bytes)=>bytes).toList();
      final depth=request.headers.value('depth');
      requests.add('${request.method} ${request.uri.path} $depth body=${body.length}');
      if(body.isNotEmpty||request.method!='PROPFIND'||
        request.headers.value('accept')!='text/plain,application/xml'||
        request.headers.value('cache-control')!='no-cache'||
        request.headers.value('authorization')!='Basic dTpw'){
        request.response.statusCode=403;
      }else{
        request.response.statusCode=207;
        request.response.headers.contentType=ContentType('application','xml');
        final data=request.uri.path.endsWith('note.md')?file('/vault/note.md'):
          '${folder('/vault/')}${depth=='1'?file('/vault/note.md'):''}';
        request.response.write('<d:multistatus xmlns:d="DAV:">$data</d:multistatus>');
      }
      await request.response.close();
    });
    final client=WebDavClient(WebDavCredentials(
      baseUrl:Uri.parse('http://127.0.0.1:${server.port}/vault/'),username:'u',password:'p'),bodylessMetadata:true);
    addTearDown(client.close);
    await client.probeVaultAccess();
    final list=await client.listTree();
    expect(list.single.path,'note.md');
    final entry=await client.entry('note.md');
    expect(entry?.size,5);
    expect(entry?.etag,isNotNull);
    expect(requests,[
      'PROPFIND /vault/ 0 body=0','PROPFIND /vault/ 1 body=0',
      'PROPFIND /vault/ 1 body=0','PROPFIND /vault/note.md 0 body=0',
    ]);
  });
}
