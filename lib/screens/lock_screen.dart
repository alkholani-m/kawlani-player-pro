import 'package:flutter/material.dart';
import '../core/services/app_lock_service.dart';
import '../main.dart';
import 'home_screen.dart';
import 'settings_screen.dart';

class LockScreen extends StatefulWidget {
  const LockScreen({super.key});

  @override
  State<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<LockScreen> {
  final TextEditingController _pinController = TextEditingController();
  final List<int> _drawnPattern = [];

  bool _pinEnabled = false;
  bool _patternEnabled = false;
  String? _savedPattern;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _initLockMethods();
  }

  Future<void> _initLockMethods() async {
    try {
      final pin = await AppLockService.isLockEnabled();
      final patEnabled = await AppThemeController.isPatternEnabled();
      final patSeq = await AppThemeController.getSavedPattern();
      if (!mounted) return;
      setState(() {
        _pinEnabled = pin;
        _patternEnabled = patEnabled && (patSeq != null && patSeq.isNotEmpty);
        _savedPattern = patSeq;
      });
    } catch (e, st) {
      globalCrashNotifier.value = 'LOCK SCREEN INIT ERROR:\n$e\n\n$st';
    }
  }

  void _unlockApp() {
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(builder: (_) => const HomeScreen()),
    );
  }

  Future<void> _verifyPin() async {
    try {
      final valid = await AppLockService.verifyPin(_pinController.text);
      if (valid) {
        if (mounted) _unlockApp();
      } else {
        if (mounted) {
          setState(() => _errorMessage = 'Incorrect PIN code.');
        }
      }
    } catch (e, st) {
      globalCrashNotifier.value = 'PIN VERIFY ERROR:\n$e\n\n$st';
    }
  }

  void _onPatternNodeTap(int node) {
    setState(() {
      _errorMessage = null;
      if (!_drawnPattern.contains(node)) {
        _drawnPattern.add(node);
      }
    });

    final currentSeq = _drawnPattern.join('-');
    if (_savedPattern != null && currentSeq == _savedPattern) {
      _unlockApp();
    } else if (_drawnPattern.length >= 9) {
      setState(() {
        _errorMessage = 'Incorrect pattern. Try again.';
        _drawnPattern.clear();
      });
    }
  }

  @override
  void dispose() {
    _pinController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accent = AppThemeController.activeTheme.value.primaryColor;
    final cardColor = AppThemeController.activeTheme.value.surfaceColor;

    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              const SizedBox(height: 24),
              Icon(Icons.lock_rounded, color: accent, size: 54),
              const SizedBox(height: 12),
              const Text(
                'KAWLANI Player Locked',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
              ),
              if (_errorMessage != null) ...[
                const SizedBox(height: 10),
                Text(
                  _errorMessage!,
                  style: const TextStyle(color: Colors.redAccent, fontSize: 13),
                ),
              ],
              if (_patternEnabled) ...[
                const SizedBox(height: 24),
                Text(
                  _drawnPattern.isEmpty
                      ? 'Draw your unlock pattern'
                      : 'Dots: ${_drawnPattern.join(' → ')}',
                  style: const TextStyle(color: Colors.white70, fontSize: 13),
                ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: cardColor,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: Colors.white12),
                  ),
                  child: SizedBox(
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
                        final node = idx + 1;
                        final active = _drawnPattern.contains(node);
                        return InkWell(
                          customBorder: const CircleBorder(),
                          onTap: () => _onPatternNodeTap(node),
                          child: Container(
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: active
                                  ? accent.withValues(alpha: 0.25)
                                  : Colors.white10,
                              border: Border.all(
                                color: active ? accent : Colors.white30,
                                width: active ? 2.5 : 1.5,
                              ),
                            ),
                            child: Center(
                              child: Icon(
                                Icons.circle,
                                size: active ? 16 : 10,
                                color: active ? accent : Colors.white54,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () => setState(() {
                    _drawnPattern.clear();
                    _errorMessage = null;
                  }),
                  child: const Text('Reset Pattern',
                      style: TextStyle(color: Colors.white60)),
                ),
              ],
              if (_pinEnabled) ...[
                const SizedBox(height: 24),
                TextField(
                  controller: _pinController,
                  keyboardType: TextInputType.number,
                  maxLength: 4,
                  obscureText: true,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      color: Colors.white, letterSpacing: 10, fontSize: 24),
                  decoration: const InputDecoration(
                    hintText: '••••',
                    hintStyle: TextStyle(color: Colors.white38),
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: accent,
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(vertical: 13),
                    ),
                    onPressed: _verifyPin,
                    child: const Text('Unlock with PIN',
                        style: TextStyle(fontWeight: FontWeight.bold)),
                  ),
                ),
              ],
              if (!_pinEnabled && !_patternEnabled) ...[
                const SizedBox(height: 24),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                      backgroundColor: accent, foregroundColor: Colors.black),
                  onPressed: _unlockApp,
                  child: const Text('Continue to Player'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}