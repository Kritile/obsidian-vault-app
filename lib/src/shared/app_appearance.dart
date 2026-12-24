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
};

String appAccentLabel(AppAccentPreference value)=>switch(value){
  AppAccentPreference.original=>'Vellum',
  AppAccentPreference.warm=>'Янтарь',
  AppAccentPreference.emerald=>'Изумруд',
  AppAccentPreference.blue=>'Сапфир',
};
