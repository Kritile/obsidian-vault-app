/// Public build metadata injected only by the validated release workflow.
/// Invalid values are deliberately not echoed into diagnostics or clipboard.
class BuildIdentity {
  const BuildIdentity({required this.tag,required this.source});
  final String tag,source;
  static const current=BuildIdentity(
    tag:String.fromEnvironment('VELLUM_RELEASE_TAG'),
    source:String.fromEnvironment('VELLUM_SOURCE_SHA'),
  );
  static const releasesUrl='https://github.com/Kritile/obsidian-vault-app/releases';

  String? get releaseTag=>RegExp(r'^v\d+\.\d+\.\d+(?:-preview)?$').hasMatch(tag)?tag:null;
  String? get sourceSha=>RegExp(r'^[0-9a-f]{40}$').hasMatch(source)?source:null;
  bool get preview=>releaseTag?.endsWith('-preview')==true;
  String get label=>releaseTag==null?'Vellum · сборка разработки':'Vellum ${releaseTag!}';
  String get safeText=>sourceSha==null?label:'$label · commit ${sourceSha!}';
}
