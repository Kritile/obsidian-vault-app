import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/core/cache/storage_models.dart';
import 'package:pavel_vault/src/shared/app_appearance.dart';

double contrast(Color a,Color b){
 final l1=a.computeLuminance(),l2=b.computeLuminance();
 return (l1>l2?l1+.05:l2+.05)/(l1>l2?l2+.05:l1+.05);
}
void main(){
 test('Typewriter has readable local paper/ink colors in both modes',(){
   for(final brightness in Brightness.values){
     final c=appColorScheme(brightness,AppAccentPreference.typewriter);
     expect(contrast(c.surface,c.onSurface),greaterThan(7));
     expect(contrast(c.surfaceContainerHigh,c.onSurfaceVariant),greaterThan(4.5));
     final base=ThemeData(colorScheme:c).textTheme;
     final themed=appTextTheme(base,AppAccentPreference.typewriter);
     expect(themed.titleLarge?.fontFamily,'monospace');
     expect(themed.bodyMedium,base.bodyMedium);
     expect(appTextTheme(base,AppAccentPreference.original),same(base));
   }
 });
}
