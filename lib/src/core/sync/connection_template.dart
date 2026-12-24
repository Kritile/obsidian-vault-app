import 'dart:convert';

import 'attachment_policy.dart';
import 'webdav_client.dart';
import 'webdav_profile.dart';

/// Explicitly portable connection metadata; never contains any authentication
/// secret, PIN, local profile ID, timestamps or vault content.
class ConnectionTemplate {
  const ConnectionTemplate({
    required this.baseUrl,
    required this.username,
    this.offlineMode,
  });
  final Uri baseUrl;
  final String username;
  final AttachmentOfflineMode? offlineMode;

  factory ConnectionTemplate.fromProfile(
    WebDavProfile profile, {
    AttachmentOfflineMode? offlineMode,
  }) => _validated(profile.baseUrl.toString(), profile.username, offlineMode);

  static ConnectionTemplate _validated(String url, String username, AttachmentOfflineMode? mode) {
    final parsed = WebDavPathCodec.parseBaseUrl(url);
    final login = username.trim();
    if (parsed == null || url.length > 2048 || login.isEmpty || login.length > 512 ||
        username.contains(':') || username.codeUnits.any((unit) => unit < 32 || unit == 127)) {
      throw const FormatException('Некорректный адрес или логин шаблона');
    }
    return ConnectionTemplate(baseUrl: parsed, username: login, offlineMode: mode);
  }

  String encode() {
    final checked = _validated(baseUrl.toString(), username, offlineMode);
    final fields = <String,Object?>{
      'version': 1,
      'base_url': checked.baseUrl.toString(),
      'username': checked.username,
    };
    if (checked.offlineMode != null) fields['offline_mode'] = checked.offlineMode!.name;
    return jsonEncode(fields);
  }

  static ConnectionTemplate decode(String source) {
    // All errors are intentionally generic; a malformed clipboard string may
    // itself contain credentials and must never be embedded in the error.
    try {
      if (source.length > 8192) throw const FormatException();
      final value = jsonDecode(source);
      if (value is! Map<String,dynamic> ||
          !value.keys.every({'version','base_url','username','offline_mode'}.contains) ||
          value['version'] is! int || value['version'] != 1 ||
          value['base_url'] is! String || value['username'] is! String) {
        throw const FormatException();
      }
      final modeValue = value['offline_mode'];
      if (value.containsKey('offline_mode') && modeValue is! String) {
        throw const FormatException();
      }
      final mode = modeValue is String ? AttachmentOfflineMode.values.byName(modeValue) : null;
      return _validated(value['base_url'] as String, value['username'] as String, mode);
    } catch (_) {
      throw const FormatException('Некорректный шаблон подключения. Допустимы только адрес, логин и режим без пароля.');
    }
  }
}
