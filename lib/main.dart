import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:provider/provider.dart';
import 'core/services/app_lock_service.dart';
import 'providers/media_provider.dart';
import 'screens/home_screen.dart';
import 'screens/lock_screen.dart';
import 'screens/settings_screen.dart';

final ValueNotifier<String?> globalCrashNotifier = ValueNotifier<String?>(null);

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  FlutterError.onError = (FlutterErrorDetails details) {
    FlutterError.presentError(details);
    globalCrashNotifier.value =
        'UI ERROR:\n${details.exceptionAsString()}\n\n${details.stack}';
  };

  PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
    globalCrashNotifier.value = 'RUNTIME ERROR:\n$error\n\n$stack';
    return true;
  };

  try {
    MediaKit.ensureInitialized();
  } catch (e, st) {
    globalCrashNotifier.value = 'MEDIA_KIT INIT ERROR:\n$e\n\n$st';
  }

  await AppThemeController.loadSavedTheme();

  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
    systemNavigationBarColor: Colors.transparent,
    systemNavigationBarIconBrightness: Brightness.light,
  ));

  bool isLocked = false;
  try {
    isLocked = await AppLockService.isLockEnabled();
    if (!isLocked) {
      isLocked = await AppThemeController.isPatternEnabled();
    }
  } catch (e, st) {
    globalCrashNotifier.value = 'LOCK SERVICE ERROR:\n$e\n\n$st';
  }

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => MediaProvider()),
      ],
      child: KawlaniPlayerApp(initialLocked: isLocked),
    ),
  );
}

class KawlaniPlayerApp extends StatefulWidget {
  final bool initialLocked;
  const KawlaniPlayerApp({super.key, required this.initialLocked});

  @override
  State<KawlaniPlayerApp> createState() => _KawlaniPlayerAppState();
}

class _KawlaniPlayerAppState extends State<KawlaniPlayerApp>
    with WidgetsBindingObserver {
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  bool _wasInBackground = false;
  bool _isLockOverlayOpen = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      _wasInBackground = true;
    } else if (state == AppLifecycleState.resumed && _wasInBackground) {
      _wasInBackground = false;
      _checkAndShowLockOnResume();
    }
  }

  Future<void> _checkAndShowLockOnResume() async {
    if (_isLockOverlayOpen) return;
    try {
      bool locked = await AppLockService.isLockEnabled();
      if (!locked) {
        locked = await AppThemeController.isPatternEnabled();
      }
      if (locked && _navigatorKey.currentState != null) {
        _isLockOverlayOpen = true;
        await _navigatorKey.currentState!.push(
          MaterialPageRoute(
            fullscreenDialog: true,
            builder: (lockCtx) => PopScope(
              canPop: false,
              child: LockScreen(
                child: Builder(
                  builder: (_) {
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (Navigator.of(lockCtx).canPop()) {
                        Navigator.of(lockCtx).pop();
                      }
                    });
                    return const SizedBox.shrink();
                  },
                ),
              ),
            ),
          ),
        );
        _isLockOverlayOpen = false;
      }
    } catch (_) {
      _isLockOverlayOpen = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<AppThemePreset>(
      valueListenable: AppThemeController.activeTheme,
      builder: (context, activeTheme, _) {
        return ValueListenableBuilder<bool>(
          valueListenable: AppThemeController.isDarkMode,
          builder: (context, dark, _) {
            final bg = AppThemeController.effectiveBackground;
            final surface = AppThemeController.effectiveSurface;
            final textColor = AppThemeController.effectiveText;

            SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle(
              statusBarColor: Colors.transparent,
              statusBarIconBrightness:
                  dark ? Brightness.light : Brightness.dark,
              systemNavigationBarColor: Colors.transparent,
              systemNavigationBarIconBrightness:
                  dark ? Brightness.light : Brightness.dark,
            ));

            return MaterialApp(
              navigatorKey: _navigatorKey,
              title: 'KAWLANI Player',
              debugShowCheckedModeBanner: false,
              theme: ThemeData(
                brightness: dark ? Brightness.dark : Brightness.light,
                scaffoldBackgroundColor: bg,
                primaryColor: activeTheme.primaryColor,
                colorScheme: dark
                    ? ColorScheme.dark(
                        primary: activeTheme.primaryColor,
                        secondary: activeTheme.primaryColor,
                        surface: surface,
                      )
                    : ColorScheme.light(
                        primary: activeTheme.primaryColor,
                        secondary: activeTheme.primaryColor,
                        surface: surface,
                      ),
                appBarTheme: AppBarTheme(
                  backgroundColor: bg,
                  foregroundColor: textColor,
                  elevation: 0,
                  centerTitle: false,
                  titleTextStyle: TextStyle(
                    color: textColor,
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 0.5,
                  ),
                ),
                useMaterial3: true,
              ),
              builder: (context, child) {
                return ValueListenableBuilder<String?>(
                  valueListenable: globalCrashNotifier,
                  builder: (context, crashError, _) {
                    if (crashError != null) {
                      return Scaffold(
                        backgroundColor: const Color(0xFF1A0B0B),
                        appBar: AppBar(
                          backgroundColor: Colors.red.shade900,
                          title: const Text('Application Error Detected'),
                          actions: [
                            IconButton(
                              icon: const Icon(Icons.copy_rounded),
                              onPressed: () {
                                Clipboard.setData(
                                    ClipboardData(text: crashError));
                              },
                            ),
                            IconButton(
                              icon: const Icon(Icons.close_rounded),
                              onPressed: () =>
                                  globalCrashNotifier.value = null,
                            ),
                          ],
                        ),
                        body: SingleChildScrollView(
                          padding: const EdgeInsets.all(16),
                          child: SelectableText(
                            crashError,
                            style: const TextStyle(
                              color: Colors.white,
                              fontFamily: 'monospace',
                              fontSize: 12,
                            ),
                          ),
                        ),
                      );
                    }
                    return child ?? const SizedBox.shrink();
                  },
                );
              },
              home: KawlaniSplashScreen(initialLocked: widget.initialLocked),
            );
          },
        );
      },
    );
  }
}

class KawlaniSplashScreen extends StatefulWidget {
  final bool initialLocked;
  const KawlaniSplashScreen({super.key, required this.initialLocked});

  @override
  State<KawlaniSplashScreen> createState() => _KawlaniSplashScreenState();
}

class _KawlaniSplashScreenState extends State<KawlaniSplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _spinController;
  bool _navigated = false;

  @override
  void initState() {
    super.initState();
    _spinController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    )..repeat();

    _bootstrapAndEnter();
  }

  Future<void> _bootstrapAndEnter() async {
    final provider = context.read<MediaProvider>();
    await Future.any([
      Future.wait([
        provider.init(),
        Future<void>.delayed(const Duration(milliseconds: 1200)),
      ]),
      Future<void>.delayed(const Duration(milliseconds: 3500)),
    ]);

    if (!mounted || _navigated) return;
    _navigated = true;
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (_) =>
            widget.initialLocked ? const LockScreen() : const HomeScreen(),
      ),
    );
  }

  @override
  void dispose() {
    _spinController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = AppThemeController.activeTheme.value;
    final accent = theme.primaryColor;
    final bg = AppThemeController.effectiveBackground;
    final surface = AppThemeController.effectiveSurface;
    final textColor = AppThemeController.effectiveText;
    final statusText = context.watch<MediaProvider>().diagnosticLog;

    return Scaffold(
      backgroundColor: bg,
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 132,
              height: 132,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  AnimatedBuilder(
                    animation: _spinController,
                    builder: (_, __) {
                      return Transform.rotate(
                        angle: _spinController.value * 2 * math.pi,
                        child: Container(
                          width: 126,
                          height: 126,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: SweepGradient(
                              colors: [
                                accent,
                                const Color(0xFFEAB308),
                                accent.withValues(alpha: 0.1),
                                accent,
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                  Container(
                    width: 114,
                    height: 114,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: surface,
                    ),
                    child: ClipOval(
                      child: Padding(
                        padding: const EdgeInsets.all(18),
                        child: Image.asset(
                          'assets/icon.png',
                          fit: BoxFit.contain,
                          errorBuilder: (_, __, ___) => Icon(
                            Icons.play_arrow_rounded,
                            color: accent,
                            size: 54,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 22),
            Text(
              'KAWLANI PLAYER',
              style: TextStyle(
                color: textColor,
                fontSize: 22,
                fontWeight: FontWeight.w900,
                letterSpacing: 2.2,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              statusText,
              style: TextStyle(
                color: accent.withValues(alpha: 0.95),
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 24),
            SizedBox(
              width: 150,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  minHeight: 3,
                  backgroundColor: Colors.grey.withValues(alpha: 0.2),
                  valueColor: AlwaysStoppedAnimation<Color>(accent),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}