import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';
import '../widgets/pattern_lock_pad.dart';
import 'home_screen.dart';
import 'settings_screen.dart';

class LockScreen extends StatefulWidget {
  final Widget? child;
  const LockScreen({super.key, this.child});

  @override
  State<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<LockScreen> {
  static const _storage = FlutterSecureStorage();
  static const _lockTypeKey = 'kawlani_lock_type';
  static const _pinValueKey = 'kawlani_pin_value';
  static const _patternValueKey = 'kawlani_pattern_value';

  final LocalAuthentication _localAuth = LocalAuthentication();
  final TextEditingController _pinController = TextEditingController();
  final GlobalKey<PatternLockPadState> _padKey =
      GlobalKey<PatternLockPadState>();

  bool _isChecking = true;
  String _lockType = 'none';
  String _savedSecret = '';
  List<int> _latestDrawnPattern = [];
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _loadLockState();
  }

  @override
  void dispose() {
    _pinController.dispose();
    super.dispose();
  }

  void _unlockAndEnterApp() {
    if (!mounted) return;
    if (widget.child != null) {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => widget.child!),
      );
    } else {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => const HomeScreen()),
      );
    }
  }

  Future<void> _loadLockState() async {
    final type = await _storage.read(key: _lockTypeKey) ?? 'none';
    if (type == 'none') {
      _unlockAndEnterApp();
      return;
    }

    String secret = '';
    if (type == 'pin') {
      secret = await _storage.read(key: _pinValueKey) ?? '';
    } else if (type == 'pattern') {
      secret = await _storage.read(key: _patternValueKey) ?? '';
    }

    if (mounted) {
      setState(() {
        _lockType = type;
        _savedSecret = secret;
        _isChecking = false;
      });
    }

    if (type == 'biometric') {
      _authenticateBiometric();
    }
  }

  Future<void> _authenticateBiometric() async {
    try {
      final didAuth = await _localAuth.authenticate(
        localizedReason: 'افتح قفل KAWLANI Player',
        options: const AuthenticationOptions(
          biometricOnly: true,
          stickyAuth: true,
        ),
      );
      if (didAuth) {
        _unlockAndEnterApp();
      }
    } catch (e) {
      if (mounted) {
        setState(() => _errorMessage = 'تعذر التحقق بالبصمة: $e');
      }
    }
  }

  void _verifyPin(String entered) {
    if (entered == _savedSecret) {
      _unlockAndEnterApp();
    } else {
      setState(() {
        _errorMessage = 'رمز PIN غير صحيح، حاول مرة أخرى';
        _pinController.clear();
      });
    }
  }

  void _verifyPattern(List<int> points) {
    if (points.isEmpty) {
      setState(() => _errorMessage = 'ارسم النقش أولاً');
      return;
    }
    final encoded = points.join('-');
    if (encoded == _savedSecret) {
      _unlockAndEnterApp();
    } else {
      setState(() {
        _errorMessage = 'النقش غير صحيح، أعد المحاولة';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isChecking) {
      return const Scaffold(
        backgroundColor: Color(0xFF0E1211),
        body: Center(child: CircularProgressIndicator()),
      );
    }

    final accent = AppThemeController.activeTheme.value.primaryColor;
    final bgColor = AppThemeController.effectiveBackground;
    final surfaceColor = AppThemeController.effectiveSurface;
    final textColor = AppThemeController.effectiveText;
    final subTextColor = AppThemeController.effectiveSubText;

    return Scaffold(
      backgroundColor: bgColor,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 20),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: accent.withValues(alpha: 0.14),
                    border: Border.all(
                      color: accent.withValues(alpha: 0.45),
                      width: 1.5,
                    ),
                  ),
                  child: Icon(
                    Icons.lock_rounded,
                    size: 40,
                    color: accent,
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  'KAWLANI Player',
                  style: TextStyle(
                    color: textColor,
                    fontSize: 21,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 0.8,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  _lockType == 'pattern'
                      ? 'ارسم النقش لفك القفل'
                      : _lockType == 'pin'
                          ? 'أدخل رمز PIN للمتابعة'
                          : 'تحقق بالبصمة لفتح المشغل',
                  style: TextStyle(color: subTextColor, fontSize: 13),
                ),
                const SizedBox(height: 24),
                if (_lockType == 'biometric')
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: accent,
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 28, vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onPressed: _authenticateBiometric,
                    icon: const Icon(Icons.fingerprint_rounded, size: 26),
                    label: const Text(
                      'فتح بالبصمة',
                      style:
                          TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                    ),
                  ),
                if (_lockType == 'pin') ...[
                  SizedBox(
                    width: 220,
                    child: TextField(
                      controller: _pinController,
                      keyboardType: TextInputType.number,
                      obscureText: true,
                      maxLength: 8,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: textColor,
                        fontSize: 24,
                        letterSpacing: 8,
                      ),
                      decoration: InputDecoration(
                        counterText: '',
                        hintText: '••••',
                        hintStyle: TextStyle(color: subTextColor),
                        filled: true,
                        fillColor: surfaceColor,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(16),
                          borderSide: BorderSide.none,
                        ),
                      ),
                      onChanged: (val) {
                        if (val.length == _savedSecret.length) {
                          _verifyPin(val);
                        }
                      },
                    ),
                  ),
                  const SizedBox(height: 16),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: accent,
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 30, vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onPressed: () => _verifyPin(_pinController.text),
                    icon: const Icon(Icons.lock_open_rounded, size: 20),
                    label: const Text(
                      'فتح القفل',
                      style:
                          TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                    ),
                  ),
                ],
                if (_lockType == 'pattern') ...[
                  PatternLockPad(
                    key: _padKey,
                    size: 270,
                    accentColor: accent,
                    hasError: _errorMessage != null,
                    onPatternChanged: (pts) {
                      _latestDrawnPattern = pts;
                      if (_errorMessage != null) {
                        setState(() => _errorMessage = null);
                      }
                    },
                    onPatternCompleted: _verifyPattern,
                  ),
                  const SizedBox(height: 20),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: subTextColor,
                          side: BorderSide(
                            color: subTextColor.withValues(alpha: 0.35),
                          ),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 18, vertical: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        onPressed: () {
                          _latestDrawnPattern = [];
                          _padKey.currentState?.clearPattern();
                          setState(() => _errorMessage = null);
                        },
                        icon: const Icon(Icons.refresh_rounded, size: 18),
                        label: const Text('مسح'),
                      ),
                      const SizedBox(width: 14),
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: accent,
                          foregroundColor: Colors.black,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 26, vertical: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        onPressed: () => _verifyPattern(_latestDrawnPattern),
                        icon: const Icon(Icons.lock_open_rounded, size: 20),
                        label: const Text(
                          'فتح القفل',
                          style: TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 15),
                        ),
                      ),
                    ],
                  ),
                ],
                if (_errorMessage != null) ...[
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 8),
                    decoration: BoxDecoration(
                      color: Colors.redAccent.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: Colors.redAccent.withValues(alpha: 0.45),
                      ),
                    ),
                    child: Text(
                      _errorMessage!,
                      style: const TextStyle(
                        color: Colors.redAccent,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}