import 'package:flutter/material.dart';
import '../core/cache/storage_models.dart';

ThemeMode appThemeMode(AppThemePreference value)=>switch(value){
  AppThemePreference.system=>ThemeMode.system,
  AppThemePreference.light=>ThemeMode.light,
  AppThemePreference.dark=>ThemeMode.dark,
};

String appThemeLabel(AppThemePreference value)=>switch(value){
  AppThemePreference.system=>'Системная',
  AppThemePreference.light=>'Светлая',
  AppThemePreference.dark=>'Тёмная',
};

Color appAccentColor(AppAccentPreference value)=>switch(value){
  AppAccentPreference.original=>const Color(0xff6d5dfc),
  AppAccentPreference.warm=>const Color(0xffa66a2c),
  AppAccentPreference.emerald=>const Color(0xff16845b),
  AppAccentPreference.blue=>const Color(0xff2869a8),
  AppAccentPreference.typewriter=>const Color(0xff826449),
};

String appAccentLabel(AppAccentPreference value)=>switch(value){
  AppAccentPreference.original=>'Vellum',
  AppAccentPreference.warm=>'Янтарь',
  AppAccentPreference.emerald=>'Изумруд',
  AppAccentPreference.blue=>'Сапфир',
  AppAccentPreference.typewriter=>'Typewriter',
};

ColorScheme appColorScheme(Brightness brightness,AppAccentPreference accent){
  final base=ColorScheme.fromSeed(seedColor:appAccentColor(accent),brightness:brightness);
  if(accent!=AppAccentPreference.typewriter)return base;
  final dark=brightness==Brightness.dark;
  return base.copyWith(
    surface:dark?const Color(0xff191715):const Color(0xfff8f2e7),
    onSurface:dark?const Color(0xffefe6d9):const Color(0xff28221b),
    onSurfaceVariant:dark?const Color(0xffc9bbab):const Color(0xff51483d),
    surfaceContainerLowest:dark?const Color(0xff12110f):const Color(0xfffffbf4),
    surfaceContainerLow:dark?const Color(0xff211e1a):const Color(0xfff1e9db),
    surfaceContainer:dark?const Color(0xff28231e):const Color(0xffeee4d5),
    surfaceContainerHigh:dark?const Color(0xff302a24):const Color(0xffe8ddcb),
    surfaceContainerHighest:dark?const Color(0xff3a322b):const Color(0xffdfd1bd),
    outlineVariant:dark?const Color(0xff655c51):const Color(0xffb7a792),
  );
}

/// Editorial paper-and-ink look using system fonts, never downloaded fonts.
/// Body type remains the original for long notes and accessibility.
TextTheme appTextTheme(TextTheme base,AppAccentPreference accent){
  if(accent!=AppAccentPreference.typewriter)return base;
  TextStyle? ink(TextStyle? style)=>style?.copyWith(
    fontFamily:'monospace',fontFamilyFallback:const ['Consolas','Courier New','monospace'],
    letterSpacing:.1,
  );
  return base.copyWith(
    headlineLarge:ink(base.headlineLarge),headlineMedium:ink(base.headlineMedium),
    headlineSmall:ink(base.headlineSmall),titleLarge:ink(base.titleLarge),
    titleMedium:ink(base.titleMedium),labelLarge:ink(base.labelLarge),
    labelMedium:ink(base.labelMedium),labelSmall:ink(base.labelSmall),
  );
}
