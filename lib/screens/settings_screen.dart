import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import '../core/services/app_lock_service.dart';
import '../core/services/app_update_service.dart';
import '../main.dart';
import '../widgets/pattern_lock_pad.dart';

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

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool _isAppLocked = false;
  bool _isPatternLocked = false;
  late final TextEditingController _nameController;

  @override
  void initState() {
    super.initState();
    _nameController =
        TextEditingController(text: AppThemeController.userName.value);
    _loadLockStates();
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _loadLockStates() async {
    try {
      final enabled = await AppLockService.isLockEnabled();
      final patternEnabled = await AppThemeController.isPatternEnabled();
      if (mounted) {
        setState(() {
          _isAppLocked = enabled;
          _isPatternLocked = patternEnabled;
        });
      }
    } catch (e, st) {
      globalCrashNotifier.value = 'LOAD LOCK STATES ERROR:\n$e\n\n$st';
    }
  }

  Future<void> _saveUserName() async {
    await AppThemeController.setUserName(_nameController.text);
    if (!mounted) return;
    FocusScope.of(context).unfocus();
    final saved = AppThemeController.userName.value;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          saved.isEmpty ? 'تم مسح الاسم بنجاح' : 'تم حفظ الاسم: $saved',
        ),
      ),
    );
    setState(() {});
  }

  Future<void> _openPortfolio() async {
    try {
      final uri = Uri.parse('https://alkawlani.com');
      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!ok) {
        globalCrashNotifier.value =
            'URL LAUNCH ERROR: Could not open ${uri.toString()}';
      }
    } catch (e, st) {
      globalCrashNotifier.value = 'OPEN URL EXCEPTION:\n$e\n\n$st';
    }
  }

  void _showSetPinDialog() {
    final controller = TextEditingController();
    final textColor = AppThemeController.effectiveText;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppThemeController.effectiveSurface,
        title:
            Text('Set 4-Digit App PIN', style: TextStyle(color: textColor)),
        content: TextField(
          controller: controller,
          keyboardType: TextInputType.number,
          maxLength: 4,
          obscureText: true,
          style: TextStyle(color: textColor, letterSpacing: 8, fontSize: 22),
          decoration: const InputDecoration(
            hintText: '••••',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
                backgroundColor:
                    AppThemeController.activeTheme.value.primaryColor),
            onPressed: () async {
              if (controller.text.length == 4) {
                await AppLockService.setPin(controller.text);
                if (!ctx.mounted) return;
                setState(() => _isAppLocked = true);
                Navigator.pop(ctx);
              }
            },
            child:
                const Text('Save PIN', style: TextStyle(color: Colors.black)),
          ),
        ],
      ),
    );
  }

  void _showPatternSetupDialog() {
    String? firstPattern;
    String instruction = 'ارسم النقش الجديد (4 نقاط على الأقل)';
    bool isError = false;

    showDialog(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            final accent = AppThemeController.activeTheme.value.primaryColor;
            final textColor = AppThemeController.effectiveText;
            final subTextColor = AppThemeController.effectiveSubText;
            return AlertDialog(
              backgroundColor: AppThemeController.effectiveSurface,
              title: Text(
                'تعيين قفل النقش',
                textAlign: TextAlign.center,
                style: TextStyle(color: textColor, fontSize: 16),
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    instruction,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: isError ? Colors.redAccent : subTextColor,
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(height: 16),
                  PatternLockPad(
                    accentColor: accent,
                    isError: isError,
                    onPatternCompleted: (dots) async {
                      if (dots.length < 4) {
                        setDialogState(() {
                          isError = true;
                          instruction = 'يجب توصيل 4 نقاط على الأقل';
                        });
                        return;
                      }
                      final seq = dots.join('-');
                      if (firstPattern == null) {
                        setDialogState(() {
                          firstPattern = seq;
                          isError = false;
                          instruction = 'أعد رسم النقش للتأكيد';
                        });
                      } else if (firstPattern != seq) {
                        setDialogState(() {
                          firstPattern = null;
                          isError = true;
                          instruction = 'النقش غير متطابق، ارسمه من جديد';
                        });
                      } else {
                        await AppThemeController.savePattern(seq);
                        if (!ctx.mounted) return;
                        setState(() => _isPatternLocked = true);
                        Navigator.pop(ctx);
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                              content: Text('تم حفظ قفل النقش بنجاح')),
                        );
                      }
                    },
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('إلغاء'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = AppThemeController.activeTheme.value;
    final accent = theme.primaryColor;
    final cardColor = AppThemeController.effectiveSurface;
    final textColor = AppThemeController.effectiveText;
    final subTextColor = AppThemeController.effectiveSubText;
    final isDark = AppThemeController.isDarkMode.value;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          'PERSONAL PROFILE & GREETING',
          style: TextStyle(
            color: accent,
            fontWeight: FontWeight.bold,
            fontSize: 12,
            letterSpacing: 1.1,
          ),
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: cardColor,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: accent.withValues(alpha: 0.15)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'اسمك الشخصي (يظهر في ترحيب وعبارات الرئيسية)',
                style: TextStyle(
                  color: textColor,
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _nameController,
                      textDirection: TextDirection.rtl,
                      style: TextStyle(color: textColor, fontSize: 15),
                      decoration: InputDecoration(
                        hintText: 'اكتب اسمك هنا (مثال: محمد)',
                        hintStyle:
                            TextStyle(color: subTextColor, fontSize: 13),
                        filled: true,
                        fillColor: isDark
                            ? Colors.black26
                            : Colors.grey.withValues(alpha: 0.12),
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 12),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide.none,
                        ),
                      ),
                      onSubmitted: (_) => _saveUserName(),
                    ),
                  ),
                  const SizedBox(width: 10),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: accent,
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 13),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: _saveUserName,
                    icon: const Icon(Icons.check_rounded, size: 18),
                    label: const Text(
                      'حفظ',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),
        Text(
          'THEME & COLORS',
          style: TextStyle(
            color: accent,
            fontWeight: FontWeight.bold,
            fontSize: 12,
            letterSpacing: 1.1,
          ),
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: cardColor,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: accent.withValues(alpha: 0.15)),
          ),
          child: Wrap(
            spacing: 10,
            runSpacing: 10,
            children: AppThemeController.presets.map((preset) {
              final selected = preset.id == theme.id;
              return ChoiceChip(
                selected: selected,
                selectedColor: preset.primaryColor.withValues(alpha: 0.25),
                backgroundColor: isDark
                    ? Colors.black26
                    : Colors.grey.withValues(alpha: 0.12),
                side: BorderSide(
                  color: selected
                      ? preset.primaryColor
                      : Colors.grey.withValues(alpha: 0.3),
                ),
                avatar: CircleAvatar(
                  backgroundColor: preset.primaryColor,
                  radius: 8,
                ),
                label: Text(
                  preset.name,
                  style: TextStyle(
                    color: selected ? textColor : subTextColor,
                    fontWeight: selected ? FontWeight.bold : FontWeight.normal,
                  ),
                ),
                onSelected: (_) async {
                  await AppThemeController.setTheme(preset);
                  if (mounted) setState(() {});
                },
              );
            }).toList(),
          ),
        ),
        const SizedBox(height: 24),
        Text(
          'SECURITY & PRIVACY',
          style: TextStyle(
            color: accent,
            fontWeight: FontWeight.bold,
            fontSize: 12,
            letterSpacing: 1.1,
          ),
        ),
        const SizedBox(height: 10),
        Container(
          decoration: BoxDecoration(
            color: cardColor,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: accent.withValues(alpha: 0.15)),
          ),
          child: Column(
            children: [
              SwitchListTile(
                activeThumbColor: accent,
                secondary: Icon(Icons.lock_outline_rounded, color: accent),
                title: Text('App PIN Lock',
                    style: TextStyle(
                        color: textColor, fontWeight: FontWeight.w600)),
                subtitle: Text(
                  'Protect KAWLANI Player with 4-digit PIN or Biometrics',
                  style: TextStyle(color: subTextColor, fontSize: 12),
                ),
                value: _isAppLocked,
                onChanged: (val) async {
                  if (val) {
                    _showSetPinDialog();
                  } else {
                    await AppLockService.disableLock();
                    if (mounted) setState(() => _isAppLocked = false);
                  }
                },
              ),
              if (_isAppLocked) ...[
                const Divider(height: 1),
                ListTile(
                  leading: Icon(Icons.password_rounded, color: accent),
                  title: Text('Change PIN', style: TextStyle(color: textColor)),
                  trailing:
                      Icon(Icons.chevron_right_rounded, color: subTextColor),
                  onTap: _showSetPinDialog,
                ),
              ],
              const Divider(height: 1),
              SwitchListTile(
                activeThumbColor: accent,
                secondary: Icon(Icons.pattern_rounded, color: accent),
                title: Text('Pattern Lock',
                    style: TextStyle(
                        color: textColor, fontWeight: FontWeight.w600)),
                subtitle: Text(
                  'Unlock app using a custom dot pattern',
                  style: TextStyle(color: subTextColor, fontSize: 12),
                ),
                value: _isPatternLocked,
                onChanged: (val) async {
                  if (val) {
                    _showPatternSetupDialog();
                  } else {
                    await AppThemeController.disablePattern();
                    if (mounted) setState(() => _isPatternLocked = false);
                  }
                },
              ),
              if (_isPatternLocked) ...[
                const Divider(height: 1),
                ListTile(
                  leading: Icon(Icons.gesture_rounded, color: accent),
                  title: Text('Change Pattern',
                      style: TextStyle(color: textColor)),
                  trailing:
                      Icon(Icons.chevron_right_rounded, color: subTextColor),
                  onTap: _showPatternSetupDialog,
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 24),
        Text(
          'PLAYBACK ENGINE',
          style: TextStyle(
            color: accent,
            fontWeight: FontWeight.bold,
            fontSize: 12,
            letterSpacing: 1.1,
          ),
        ),
        const SizedBox(height: 10),
        Container(
          decoration: BoxDecoration(
            color: cardColor,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: accent.withValues(alpha: 0.15)),
          ),
          child: ListTile(
            leading: Icon(Icons.memory_rounded, color: accent),
            title: Text('Hardware Acceleration (HW+) & +30% Boost',
                style:
                    TextStyle(color: textColor, fontWeight: FontWeight.w600)),
            subtitle: Text(
              'libmpv GPU decoding + up to +30% extra audio boost supported',
              style: TextStyle(color: subTextColor, fontSize: 12),
            ),
          ),
        ),
        const SizedBox(height: 24),
        Text(
          'ABOUT DEVELOPER & UPDATES',
          style: TextStyle(
            color: accent,
            fontWeight: FontWeight.bold,
            fontSize: 12,
            letterSpacing: 1.1,
          ),
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: cardColor,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: accent.withValues(alpha: 0.35)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(Icons.code_rounded, color: accent, size: 28),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'MOHAMMED ALKAWLANI',
                          style: TextStyle(
                            color: textColor,
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                            letterSpacing: 0.5,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Full-Stack Web & Flutter Developer',
                          style: TextStyle(color: subTextColor, fontSize: 13),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Text(
                'KAWLANI Player is crafted for ultra-fast local video and audio playback with hardware acceleration, gesture controls, background audio mode, pattern & PIN lock, and customizable themes.',
                style:
                    TextStyle(color: subTextColor, fontSize: 13, height: 1.5),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: accent,
                    foregroundColor: Colors.black,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: _openPortfolio,
                  icon: const Icon(Icons.language_rounded, size: 20),
                  label: const Text(
                    'Visit Official Website (alkawlani.com)',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: accent,
                    side: BorderSide(color: accent),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: () =>
                      AppUpdateService.checkForUpdates(context, manual: true),
                  icon: const Icon(Icons.system_update_rounded, size: 20),
                  label: const Text(
                    'التحقق من وجود تحديثات (v${AppUpdateService.currentAppVersion})',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}