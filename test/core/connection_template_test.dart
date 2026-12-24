import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/core/sync/attachment_policy.dart';
import 'package:pavel_vault/src/core/sync/connection_template.dart';
import 'package:pavel_vault/src/core/sync/webdav_profile.dart';

void main() {
  test('portable template contains connection settings only, never password, PIN or profile identity', () {
    final profile=WebDavProfile(id:'private-id',name:'Private name',
      baseUrl:Uri.parse('https://cloud.example.test/My%20Vault/'),
      username:'user@example.test',password:'not-for-export',
      lastSyncAt:DateTime.utc(2026,12,24));
    final encoded=ConnectionTemplate.fromProfile(profile,offlineMode:AttachmentOfflineMode.hybrid).encode();
    final json=jsonDecode(encoded) as Map;
    expect(json.keys.toSet(),{'version','base_url','username','offline_mode'});
    expect(encoded,isNot(contains('not-for-export')));
    expect(encoded,isNot(contains('private-id')));
    expect(encoded,isNot(contains('Private name')));
    final result=ConnectionTemplate.decode(encoded);
    expect(result.baseUrl,profile.baseUrl);
    expect(result.username,'user@example.test');
    expect(result.offlineMode,AttachmentOfflineMode.hybrid);
  });
  test('portable template rejects extra secret fields, invalid URL and malformed values', () {
    const standard={'version':1,'base_url':'https://cloud.example.test/vault/','username':'user'};
    for(final invalid in [
      {...standard,'password':'dummy'},
      {...standard,'pin':'1234'},
      {...standard,'token':'dummy'},
      {...standard,'base_url':'https://user:dummy@cloud.example.test/vault/'},
      {...standard,'base_url':'https://cloud.example.test/vault/?token=dummy'},
      {...standard,'base_url':'http://cloud.example.test/vault/'},
      {...standard,'username':''},
      {...standard,'username':'user\nname'},
      {...standard,'offline_mode':'unknown'},
      {...standard,'version':2},
    ]) {
      expect(()=>ConnectionTemplate.decode(jsonEncode(invalid)),throwsA(isA<FormatException>()));
    }
    expect(()=>ConnectionTemplate.decode('not json'),throwsA(isA<FormatException>()));
    final valid=ConnectionTemplate.decode(jsonEncode(standard));
    expect(valid.offlineMode,isNull);
    expect(valid.baseUrl.toString(),'https://cloud.example.test/vault/');
  });
}
