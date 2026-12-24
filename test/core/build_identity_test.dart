import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/core/build_identity.dart';

void main(){
  test('public release identity shows exact tag and validated commit',(){
    final sha=List.filled(40,'a').join();
    final build=BuildIdentity(tag:'v0.15.0-preview',source:sha);
    expect(build.preview,isTrue);
    expect(build.safeText,contains('v0.15.0-preview'));
    expect(build.safeText,contains(sha));
  });
  test('malformed build values never leak into safe diagnostics',(){
    const build=BuildIdentity(tag:'https://SECRET_USER',source:'SECRET_PATH');
    expect(build.safeText,'Vellum · сборка разработки');
    expect(build.preview,isFalse);
  });
  test('release workflow definitions match the displayed public identity',(){
    const tag=String.fromEnvironment('VELLUM_RELEASE_TAG');
    const source=String.fromEnvironment('VELLUM_SOURCE_SHA');
    if(tag.isEmpty){
      expect(BuildIdentity.current.releaseTag,isNull);
      return;
    }
    expect(BuildIdentity.current.releaseTag,tag);
    expect(BuildIdentity.current.sourceSha,source);
    expect(BuildIdentity.current.safeText,contains(tag));
    expect(BuildIdentity.current.safeText,contains(source));
  });
}
