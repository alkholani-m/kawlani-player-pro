import 'package:flutter/material.dart';
import '../core/services/app_lock_service.dart';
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
  final TextEditingController _pinController = TextEditingController();
  final GlobalKey<PatternLockPadState> _padKey =
      GlobalKey<PatternLockPadState>();

  bool _isChecking = true;
  bool _pinEnabled = false;
  bool _patternEnabled = false;
  String _savedPattern = '';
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
    final pinOn = await AppLockService.isLockEnabled();
    final patternOn = await AppThemeController.isPatternEnabled();
    final patternSeq = await AppThemeController.getSavedPattern() ?? '';

    if (!pinOn && (!patternOn || patternSeq.isEmpty)) {
      _unlockAndEnterApp();
      return;
    }

    if (mounted) {
      setState(() {
        _pinEnabled = pinOn;
        _patternEnabled = patternOn && patternSeq.isNotEmpty;
        _savedPattern = patternSeq;
        _isChecking = false;
      });
    }
  }

  Future<void> _authenticateBiometric() async {
    final ok = await AppLockService.authenticateBiometric();
    if (ok) {
      _unlockAndEnterApp();
    } else if (mounted) {
      setState(() => _errorMessage = 'تعذر التحقق بالبصمة');
    }
  }

  Future<void> _verifyPin(String entered) async {
    if (entered.length < 4) return;
    final ok = await AppLockService.verifyPin(entered);
    if (ok) {
      _unlockAndEnterApp();
    } else if (mounted) {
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
    if (encoded == _savedPattern) {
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
                  _patternEnabled
                      ? 'ارسم النقش لفك القفل'
                      : 'أدخل رمز PIN للمتابعة',
                  style: TextStyle(color: subTextColor, fontSize: 13),
                ),
                const SizedBox(height: 24),
                if (_patternEnabled) ...[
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
                if (_pinEnabled) ...[
                  if (_patternEnabled) const SizedBox(height: 24),
                  SizedBox(
                    width: 220,
                    child: TextField(
                      controller: _pinController,
                      keyboardType: TextInputType.number,
                      obscureText: true,
                      maxLength: 4,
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
                        if (val.length == 4) {
                          _verifyPin(val);
                        }
                      },
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: accent,
                          foregroundColor: Colors.black,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 24, vertical: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        onPressed: () => _verifyPin(_pinController.text),
                        icon: const Icon(Icons.lock_open_rounded, size: 20),
                        label: const Text(
                          'فتح بـ PIN',
                          style: TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 14),
                        ),
                      ),
                      const SizedBox(width: 10),
                      IconButton.filledTonal(
                        tooltip: 'فتح بالبصمة',
                        onPressed: _authenticateBiometric,
                        icon: Icon(Icons.fingerprint_rounded,
                            color: accent, size: 26),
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