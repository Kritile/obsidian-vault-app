import 'attachment_policy.dart';
import 'webdav_profile.dart';

class ConnectionTemplate {
  const ConnectionTemplate({required this.baseUrl,required this.username,this.offlineMode});
  final Uri baseUrl;
  final String username;
  final AttachmentOfflineMode? offlineMode;
  factory ConnectionTemplate.fromProfile(WebDavProfile profile,{AttachmentOfflineMode? offlineMode})=>throw UnimplementedError();
  String encode()=>throw UnimplementedError();
  static ConnectionTemplate decode(String source)=>throw UnimplementedError();
}
