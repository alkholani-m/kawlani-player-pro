import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../main.dart';

class AppThemePreset {
  final String id;
  final String name;
  final Color primaryColor;
  final Color backgroundColor;
  final Color surfaceColor;

  const AppThemePreset({
    required this.id,
    required this.name,
    required this.primaryColor,
    required this.backgroundColor,
    required this.surfaceColor,
  });
}

class AppThemeController {
  static const String _themeKey = 'kawlani_selected_theme_id';
  static const String _patternKey = 'kawlani_lock_pattern_seq';
  static const String _patternEnabledKey = 'kawlani_pattern_lock_enabled';
  static const String _userNameKey = 'kawlani_user_display_name';
  static const String _darkModeKey = 'kawlani_is_dark_mode';

  static const List<AppThemePreset> presets = [
    AppThemePreset(
      id: 'emerald_dark',
      name: 'Emerald Dark',
      primaryColor: Color(0xFF10B981),
      backgroundColor: Color(0xFF0E1211),
      surfaceColor: Color(0xFF151B19),
    ),
    AppThemePreset(
      id: 'royal_gold',
      name: 'Royal Gold',
      primaryColor: Color(0xFFEAB308),
      backgroundColor: Color(0xFF12100B),
      surfaceColor: Color(0xFF1C1810),
    ),
    AppThemePreset(
      id: 'sapphire_night',
      name: 'Midnight Sapphire',
      primaryColor: Color(0xFF38BDF8),
      backgroundColor: Color(0xFF0B111A),
      surfaceColor: Color(0xFF121B29),
    ),
    AppThemePreset(
      id: 'crimson_velvet',
      name: 'Crimson Velvet',
      primaryColor: Color(0xFFF43F5E),
      backgroundColor: Color(0xFF140C0F),
      surfaceColor: Color(0xFF201217),
    ),
  ];

  static final ValueNotifier<AppThemePreset> activeTheme =
      ValueNotifier<AppThemePreset>(presets.first);

  static final ValueNotifier<String> userName = ValueNotifier<String>('');

  static final ValueNotifier<bool> isDarkMode = ValueNotifier<bool>(true);

  static Color get effectiveBackground => isDarkMode.value
      ? activeTheme.value.backgroundColor
      : const Color(0xFFF3F5F7);

  static Color get effectiveSurface =>
      isDarkMode.value ? activeTheme.value.surfaceColor : Colors.white;

  static Color get effectiveText =>
      isDarkMode.value ? Colors.white : const Color(0xFF111827);

  static Color get effectiveSubText =>
      isDarkMode.value ? Colors.white70 : const Color(0xFF4B5563);

  static Future<void> toggleDarkMode() async {
    isDarkMode.value = !isDarkMode.value;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_darkModeKey, isDarkMode.value);
    } catch (_) {}
  }

  static Future<void> loadSavedTheme() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedId = prefs.getString(_themeKey);
      if (savedId != null) {
        final match = presets.where((p) => p.id == savedId);
        if (match.isNotEmpty) {
          activeTheme.value = match.first;
        }
      }
      userName.value = (prefs.getString(_userNameKey) ?? '').trim();
      isDarkMode.value = prefs.getBool(_darkModeKey) ?? true;
    } catch (e, st) {
      globalCrashNotifier.value = 'LOAD SETTINGS ERROR:\n$e\n\n$st';
    }
  }

  static Future<void> setUserName(String name) async {
    try {
      final cleaned = name.trim();
      userName.value = cleaned;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_userNameKey, cleaned);
    } catch (e, st) {
      globalCrashNotifier.value = 'SAVE USER NAME ERROR:\n$e\n\n$st';
    }
  }

  static Future<void> setTheme(AppThemePreset preset) async {
    try {
      activeTheme.value = preset;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_themeKey, preset.id);
    } catch (e, st) {
      globalCrashNotifier.value = 'SAVE THEME ERROR:\n$e\n\n$st';
    }
  }

  static Future<bool> isPatternEnabled() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(_patternEnabledKey) ?? false;
    } catch (e, st) {
      globalCrashNotifier.value = 'READ PATTERN STATE ERROR:\n$e\n\n$st';
      return false;
    }
  }

  static Future<String?> getSavedPattern() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getString(_patternKey);
    } catch (e, st) {
      globalCrashNotifier.value = 'READ PATTERN ERROR:\n$e\n\n$st';
      return null;
    }
  }

  static Future<void> savePattern(String sequence) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_patternKey, sequence);
      await prefs.setBool(_patternEnabledKey, true);
    } catch (e, st) {
      globalCrashNotifier.value = 'SAVE PATTERN ERROR:\n$e\n\n$st';
    }
  }

  static Future<void> disablePattern() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_patternEnabledKey, false);
    } catch (e, st) {
      globalCrashNotifier.value = 'DISABLE PATTERN ERROR:\n$e\n\n$st';
    }
  }
}
