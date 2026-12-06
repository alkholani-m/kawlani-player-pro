import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import '../core/services/app_lock_service.dart';
import '../main.dart';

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
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppThemeController.activeTheme.value.surfaceColor,
        title: const Text('Set 4-Digit App PIN',
            style: TextStyle(color: Colors.white)),
        content: TextField(
          controller: controller,
          keyboardType: TextInputType.number,
          maxLength: 4,
          obscureText: true,
          style: const TextStyle(
              color: Colors.white, letterSpacing: 8, fontSize: 22),
          decoration: const InputDecoration(
            hintText: '••••',
            hintStyle: TextStyle(color: Colors.white38),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child:
                const Text('Cancel', style: TextStyle(color: Colors.white60)),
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
    final selectedNodes = <int>[];
    String? errorMsg;

    showDialog(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            final accent = AppThemeController.activeTheme.value.primaryColor;
            return AlertDialog(
              backgroundColor: AppThemeController.activeTheme.value.surfaceColor,
              title: const Text(
                'Set Pattern Lock (4+ Dots)',
                style: TextStyle(color: Colors.white, fontSize: 16),
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    selectedNodes.isEmpty
                        ? 'Tap at least 4 dots in order'
                        : 'Pattern: ${selectedNodes.join(' → ')}',
                    style: const TextStyle(color: Colors.white70, fontSize: 12),
                  ),
                  if (errorMsg != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      errorMsg!,
                      style: const TextStyle(
                          color: Colors.redAccent, fontSize: 12),
                    ),
                  ],
                  const SizedBox(height: 16),
                  SizedBox(
                    width: 210,
                    height: 210,
                    child: GridView.builder(
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: 9,
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 3,
                        crossAxisSpacing: 16,
                        mainAxisSpacing: 16,
                      ),
                      itemBuilder: (_, idx) {
                        final nodeNumber = idx + 1;
                        final isPicked = selectedNodes.contains(nodeNumber);
                        return InkWell(
                          customBorder: const CircleBorder(),
                          onTap: () {
                            setDialogState(() {
                              errorMsg = null;
                              if (!isPicked) {
                                selectedNodes.add(nodeNumber);
                              }
                            });
                          },
                          child: Container(
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: isPicked
                                  ? accent.withValues(alpha: 0.25)
                                  : Colors.white10,
                              border: Border.all(
                                color: isPicked ? accent : Colors.white30,
                                width: isPicked ? 2.5 : 1.5,
                              ),
                            ),
                            child: Center(
                              child: Text(
                                '$nodeNumber',
                                style: TextStyle(
                                  color: isPicked ? accent : Colors.white70,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () =>
                      setDialogState(() => selectedNodes.clear()),
                  child: const Text('Clear',
                      style: TextStyle(color: Colors.white60)),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Cancel',
                      style: TextStyle(color: Colors.white60)),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: accent,
                    foregroundColor: Colors.black,
                  ),
                  onPressed: () async {
                    if (selectedNodes.length < 4) {
                      setDialogState(
                          () => errorMsg = 'Select at least 4 dots.');
                      return;
                    }
                    await AppThemeController.savePattern(
                        selectedNodes.join('-'));
                    if (!ctx.mounted) return;
                    setState(() => _isPatternLocked = true);
                    Navigator.pop(ctx);
                  },
                  child: const Text('Save Pattern'),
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
    final cardColor = theme.surfaceColor;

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
            border: Border.all(color: Colors.white10),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'اسمك الشخصي (يظهر في ترحيب وعبارات الرئيسية)',
                style: TextStyle(
                  color: Colors.white,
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
                      style: const TextStyle(color: Colors.white, fontSize: 15),
                      decoration: InputDecoration(
                        hintText: 'اكتب اسمك هنا (مثال: محمد)',
                        hintStyle: const TextStyle(
                            color: Colors.white38, fontSize: 13),
                        filled: true,
                        fillColor: Colors.black26,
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
            border: Border.all(color: Colors.white10),
          ),
          child: Wrap(
            spacing: 10,
            runSpacing: 10,
            children: AppThemeController.presets.map((preset) {
              final selected = preset.id == theme.id;
              return ChoiceChip(
                selected: selected,
                selectedColor: preset.primaryColor.withValues(alpha: 0.25),
                backgroundColor: Colors.black26,
                side: BorderSide(
                  color: selected ? preset.primaryColor : Colors.white24,
                ),
                avatar: CircleAvatar(
                  backgroundColor: preset.primaryColor,
                  radius: 8,
                ),
                label: Text(
                  preset.name,
                  style: TextStyle(
                    color: selected ? Colors.white : Colors.white70,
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
            border: Border.all(color: Colors.white10),
          ),
          child: Column(
            children: [
              SwitchListTile(
                activeThumbColor: accent,
                secondary: Icon(Icons.lock_outline_rounded, color: accent),
                title: const Text('App PIN Lock',
                    style: TextStyle(
                        color: Colors.white, fontWeight: FontWeight.w600)),
                subtitle: const Text(
                  'Protect KAWLANI Player with 4-digit PIN or Biometrics',
                  style: TextStyle(color: Colors.white60, fontSize: 12),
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
                const Divider(height: 1, color: Colors.white10),
                ListTile(
                  leading: Icon(Icons.password_rounded, color: accent),
                  title: const Text('Change PIN',
                      style: TextStyle(color: Colors.white)),
                  trailing: const Icon(Icons.chevron_right_rounded,
                      color: Colors.white38),
                  onTap: _showSetPinDialog,
                ),
              ],
              const Divider(height: 1, color: Colors.white10),
              SwitchListTile(
                activeThumbColor: accent,
                secondary: Icon(Icons.pattern_rounded, color: accent),
                title: const Text('Pattern Lock',
                    style: TextStyle(
                        color: Colors.white, fontWeight: FontWeight.w600)),
                subtitle: const Text(
                  'Unlock app using a custom dot pattern',
                  style: TextStyle(color: Colors.white60, fontSize: 12),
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
                const Divider(height: 1, color: Colors.white10),
                ListTile(
                  leading: Icon(Icons.gesture_rounded, color: accent),
                  title: const Text('Change Pattern',
                      style: TextStyle(color: Colors.white)),
                  trailing: const Icon(Icons.chevron_right_rounded,
                      color: Colors.white38),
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
            border: Border.all(color: Colors.white10),
          ),
          child: ListTile(
            leading: Icon(Icons.memory_rounded, color: accent),
            title: const Text('Hardware Acceleration (HW+) & +30% Boost',
                style: TextStyle(
                    color: Colors.white, fontWeight: FontWeight.w600)),
            subtitle: const Text(
              'libmpv GPU decoding + up to +30% extra audio boost supported',
              style: TextStyle(color: Colors.white60, fontSize: 12),
            ),
          ),
        ),
        const SizedBox(height: 24),
        Text(
          'ABOUT DEVELOPER',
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
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'MOHAMMED ALKAWLANI',
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                            letterSpacing: 0.5,
                          ),
                        ),
                        SizedBox(height: 4),
                        Text(
                          'Full-Stack Web & Flutter Developer',
                          style: TextStyle(color: Colors.white70, fontSize: 13),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              const Text(
                'KAWLANI Player is crafted for ultra-fast local video and audio playback with hardware acceleration, gesture controls, background audio mode, pattern & PIN lock, and customizable themes.',
                style: TextStyle(
                    color: Colors.white60, fontSize: 13, height: 1.5),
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
            ],
          ),
        ),
      ],
    );
  }
}